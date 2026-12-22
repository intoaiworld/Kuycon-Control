import Foundation

/// These are the display's four digital identifiers. The USB-C connector
/// also carries a DisplayPort signal; its physical mapping varies by firmware.
enum InputSource: Int, CaseIterable, Sendable {
    case dp1 = 0x0f, dp2 = 0x10, hdmi1 = 0x11, hdmi2 = 0x12
    var title: String {
        switch self {
        case .dp1: "DP 1"
        case .dp2: "DP 2"
        case .hdmi1: "HDMI 1"
        case .hdmi2: "HDMI 2"
        }
    }
}
extension Transport {
    func input() -> InputSource? { nil }
    func selectInput(_ source: InputSource) -> Bool { false }
}
extension Hardware {
    func input() -> InputSource? {
        var value: Int32 = 0, maxValue: Int32 = 0
        guard kc_read(0x60, &value, &maxValue) == 0 else { return nil }
        return InputSource(rawValue: Int(value))
    }
    func selectInput(_ source: InputSource) -> Bool {
        kc_write(0x60, Int32(source.rawValue)) == 0
    }
}

enum SwitchResult {
    case accepted, unconfirmed, cancelled
}
