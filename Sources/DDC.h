#ifndef KUYCON_DDC_H
#define KUYCON_DDC_H

#ifdef __cplusplus
extern "C" {
#endif

// Use one serial background queue. No service is retained across calls.
// kc_connected returns 1 only if exactly one matching P27D can be identified.
int kc_connected(void);

// Read and write return 0 on success, negative values on failure.
// Writes include settling time. Read back the value to confirm acceptance.
enum {
    KC_NO_DEVICE = -1,   // absent, ambiguous or unavailable interface
    KC_INVALID = -2,     // invalid pointer, unsupported code or unsafe value
    KC_IO = -3,          // transport error
    KC_BAD_REPLY = -4,   // damaged, stale or out-of-range data
    KC_UNSUPPORTED = -5  // device explicitly rejected the query
};
int kc_read(int code, int *value, int *maximum);
int kc_write(int code, int value);

#ifdef __cplusplus
}
#endif

#endif
