#include "DDC.h"
#include <IOKit/IOKitLib.h>
#include <stdint.h>
#include <stdbool.h>
#include <string.h>
#include <unistd.h>

// Apple Silicon IOKit exports. A future OS may drop these private symbols.
extern CFTypeRef IOAVServiceCreateWithService(CFAllocatorRef, io_service_t) __attribute__((weak_import));
extern IOReturn IOAVServiceCopyEDID(CFTypeRef, CFDataRef *) __attribute__((weak_import));
extern IOReturn IOAVServiceWriteI2C(CFTypeRef, uint32_t, uint32_t, void *, uint32_t) __attribute__((weak_import));
extern IOReturn IOAVServiceReadI2C(CFTypeRef, uint32_t, uint32_t, void *, uint32_t) __attribute__((weak_import));

static uint8_t xor_bytes(uint8_t seed, const uint8_t *bytes, size_t length) {
    for (size_t i = 0; i < length; ++i) seed ^= bytes[i];
    return seed;
}

// Match this unit's vendor and product plus its actual EDID name descriptor.
// The P27D reports a zero serial number. Do not pick an arbitrary duplicate.
static bool matches(CFDataRef data) {
    static const uint8_t prefix[] = {
        0, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0, 0x1d, 0x74, 0x24, 0x27
    };
    if (!data || CFGetTypeID(data) != CFDataGetTypeID() || CFDataGetLength(data) < 128) return false;
    const uint8_t *bytes = CFDataGetBytePtr(data);
    if (memcmp(bytes, prefix, sizeof(prefix)) != 0) return false;
    uint8_t sum = 0;
    for (int i = 0; i < 128; ++i) sum += bytes[i];
    if (sum != 0) return false;
    for (int i = 54; i <= 108; i += 18) {
        const uint8_t *d = bytes + i;
        if (memcmp(d, "\0\0\0\xfc\0Kuycon P27D", 16) == 0 &&
            (d[16] == '\n' || d[16] == ' ' || d[16] == 0)) return true;
    }
    return false;
}

// Query the EDID through the very same service that will carry DDC messages.
static CFTypeRef copy_target(void) {
    if (!IOAVServiceCreateWithService || !IOAVServiceCopyEDID ||
        !IOAVServiceWriteI2C || !IOAVServiceReadI2C) return NULL;
    io_iterator_t iterator = IO_OBJECT_NULL;
    if (IOServiceGetMatchingServices(kIOMainPortDefault,
          IOServiceMatching("DCPAVServiceProxy"), &iterator) != KERN_SUCCESS) return NULL;

    CFTypeRef target = NULL;
    io_service_t device;
    while ((device = IOIteratorNext(iterator)) != IO_OBJECT_NULL) {
        CFTypeRef location = IORegistryEntryCreateCFProperty(device, CFSTR("Location"), NULL, 0);
        bool external = location && CFEqual(location, CFSTR("External"));
        if (location) CFRelease(location);
        CFTypeRef service = external ? IOAVServiceCreateWithService(NULL, device) : NULL;
        IOObjectRelease(device);
        if (!service) continue;

        CFDataRef data = NULL;
        bool match = IOAVServiceCopyEDID(service, &data) == KERN_SUCCESS && matches(data);
        if (data) CFRelease(data);
        if (!match) {
            CFRelease(service);
        } else if (!target) {
            target = service;
        } else {
            CFRelease(service);
            CFRelease(target);
            target = NULL;
            break;
        }
    }
    if (!IOIteratorIsValid(iterator) && target) {
        CFRelease(target);
        target = NULL;
    }
    IOObjectRelease(iterator);
    return target;
}

int kc_connected(void) {
    CFTypeRef target = copy_target();
    if (!target) return 0;
    CFRelease(target);
    return 1;
}

static int control_max(int code) {
    switch (code) {
        case 0x10: case 0x12: case 0x16: case 0x18: case 0x1a: return 100;
        case 0x60: return 0x12; // discrete digital input selector, not a range
        case 0x87: return 4;
        case 0x14: return 11;
        default: return -1;
    }
}

static bool legal_value(int code, int value) {
    if (code == 0x60) return value == 0x0f || value == 0x10 || value == 0x11 || value == 0x12;
    if (value < 0 || value > control_max(code)) return false;
    if (code != 0x14) return true;
    // Values from the P27D's capabilities string, not a continuous range.
    return value == 1 || value == 2 || value == 4 || value == 5 ||
           value == 6 || value == 8 || value == 11;
}

int kc_read(int code, int *value, int *maximum) {
    if (!value || !maximum || control_max(code) < 0) return KC_INVALID;
    CFTypeRef target = copy_target();
    if (!target) return KC_NO_DEVICE;

    uint8_t get[] = {0x82, 0x01, (uint8_t)code, 0};
    get[3] = xor_bytes(0x6e ^ 0x51, get, 3);
    uint8_t reply[11] = {0};
    IOReturn result = IOAVServiceWriteI2C(target, 0x37, 0x51, get, sizeof(get));
    if (result == KERN_SUCCESS) {
        usleep(70000);
        result = IOAVServiceReadI2C(target, 0x37, 0, reply, sizeof(reply));
    }
    CFRelease(target);
    usleep(30000);
    if (result != KERN_SUCCESS) return KC_IO;
    if (xor_bytes(0x50, reply, sizeof(reply)) != 0 || reply[0] != 0x6e ||
        reply[1] != 0x88 || reply[2] != 0x02 || reply[4] != code) return KC_BAD_REPLY;
    if (reply[3] != 0) return KC_UNSUPPORTED;
    int current = reply[8] * 256 + reply[9];
    int limit = reply[6] * 256 + reply[7];
    // Input max is a count on the P27D, not an upper bound on identifiers.
    if ((code != 0x60 && limit != control_max(code)) || !legal_value(code, current)) return KC_BAD_REPLY;
    *value = current;
    *maximum = limit;
    return 0;
}

int kc_write(int code, int value) {
    if (!legal_value(code, value)) return KC_INVALID;
    CFTypeRef target = copy_target();
    if (!target) return KC_NO_DEVICE;

    uint8_t set[] = {0x84, 0x03, (uint8_t)code, 0, (uint8_t)value, 0};
    set[5] = xor_bytes(0x6e ^ 0x51, set, 5);
    IOReturn result = IOAVServiceWriteI2C(target, 0x37, 0x51, set, sizeof(set));
    CFRelease(target);
    usleep(200000);
    return result == KERN_SUCCESS ? 0 : KC_IO;
}
