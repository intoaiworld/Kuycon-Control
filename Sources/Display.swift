import Foundation

enum Control: Int, CaseIterable, Codable, Sendable {
    case brightness = 0x10, contrast = 0x12, sharpness = 0x87
    case mode = 0x14, red = 0x16, green = 0x18, blue = 0x1a

    static let picture: [Control] = [.brightness, .contrast, .sharpness]
    static let colors: [Control] = [.red, .green, .blue]
    var isGain: Bool { Self.colors.contains(self) }
    var title: String {
        switch self {
        case .brightness: "亮度"
        case .contrast: "对比度"
        case .sharpness: "锐度"
        case .mode: "色温"
        case .red: "红色"
        case .green: "绿色"
        case .blue: "蓝色"
        }
    }
    var limit: Int { self == .sharpness ? 4 : (self == .mode ? 11 : 100) }
    func accepts(_ value: Int) -> Bool {
        self == .mode ? Temperature(rawValue: value) != nil : (0...limit).contains(value)
    }
}

enum Temperature: Int, CaseIterable, Sendable {
    case srgb = 1, native = 2, warm = 4, standard = 5, cool = 6, cold = 8, custom = 11
    var title: String {
        switch self {
        case .srgb: "sRGB"
        case .native: "原生"
        case .warm: "暖色"
        case .standard: "标准"
        case .cool: "偏冷"
        case .cold: "冷色"
        case .custom: "自定义"
        }
    }
}

typealias Values = [Control: Int]
extension Dictionary where Key == Control, Value == Int {
    var complete: Bool {
        Control.allCases.allSatisfy { key in self[key].map { key.accepts($0) } == true }
    }
    var customColor: Bool { self[.mode] == Temperature.custom.rawValue }
    var restorableKeys: [Control] {
        [.mode] + (customColor ? Control.colors : []) + Control.picture
    }
    func matches(_ desired: [Control: Int]) -> Bool {
        desired.complete && desired.restorableKeys.allSatisfy { self[$0] == desired[$0] }
    }
    var summary: String {
        guard let b = self[.brightness], let c = self[.contrast], let s = self[.sharpness],
              let t = self[.mode].flatMap(Temperature.init(rawValue:)) else { return "参数不完整" }
        return "亮度 \(b)  ·  对比度 \(c)  ·  锐度 \(s)  ·  \(t.title)"
    }
}

protocol Transport: Sendable {
    func connected() -> Bool
    func input() -> InputSource?
    func selectInput(_ source: InputSource) -> Bool
    func read(_ key: Control) -> Int?
    func write(_ key: Control, _ v: Int) -> Bool
}

struct Hardware: Transport {
    func connected() -> Bool { kc_connected() == 1 }
    func read(_ key: Control) -> Int? {
        var v: Int32 = 0, maxValue: Int32 = 0
        guard kc_read(Int32(key.rawValue), &v, &maxValue) == 0,
              key == .mode || maxValue == key.limit, key.accepts(Int(v)) else { return nil }
        return Int(v)
    }
    func write(_ key: Control, _ v: Int) -> Bool {
        key.accepts(v) && kc_write(Int32(key.rawValue), Int32(v)) == 0
    }
}

struct Reading: Sendable {
    var values: Values
    var warning: String?
    var input: InputSource? = nil
}

// Keep every hardware transaction serial and off the UI thread.
actor Display {
    private let port: any Transport
    init(port: any Transport = Hardware()) { self.port = port }

    private func read(_ key: Control) -> Int? {
        port.read(key) ?? port.read(key)
    }
    func snapshot(warning: String? = nil) -> Reading {
        guard port.connected() else { return Reading(values: [:], warning: "未连接显示器") }
        var values = Values()
        for key in Control.allCases {
            values[key] = read(key)
            if values[key] == nil && !port.connected() { return Reading(values: [:], warning: "连接已断开") }
        }
        return Reading(values: values, warning: warning ?? (values.complete ? nil : "部分参数暂时无法读取，请刷新"), input: port.input())
    }

    func switchInput(from original: InputSource, to target: InputSource) -> SwitchResult {
        guard original != target, port.connected(), port.input() == original,
              port.selectInput(target) else { return .cancelled }
        // Do not retry a switch: a successful change can also sever the DDC link.
        return port.input() == target ? .accepted : .unconfirmed
    }

    private func writeVerified(_ key: Control, _ v: Int) -> Bool {
        guard key.accepts(v), port.write(key, v) else { return false }
        if read(key) == v { return true }
        return read(key) == v
    }

    func adjust(_ key: Control, to v: Int, previous: Values) -> Reading {
        guard previous[key] != nil, key.accepts(v) else { return snapshot(warning: "参数超出范围") }
        if key.isGain && read(.mode) != Temperature.custom.rawValue {
            return snapshot(warning: "请先切换到自定义色温")
        }
        guard writeVerified(key, v) else {
            return snapshot(warning: "显示器未确认\(key.title)，已重读")
        }
        // Changing a colour preset may reset other controls.
        if key == .mode { return snapshot() }
        var current = previous
        current[key] = v
        if key.isGain && read(.mode) != Temperature.custom.rawValue {
            return snapshot(warning: "色温状态已变，请重新确认")
        }
        return Reading(values: current, warning: nil)
    }

    func apply(_ desired: Values) -> Reading {
        guard desired.complete else { return snapshot(warning: "预设不完整，未应用") }
        let before = snapshot()
        guard before.values.complete else { return before }
        for key in desired.restorableKeys {
            guard let value = desired[key], let actual = read(key) else {
                return snapshot(warning: "读取失败，已停止应用")
            }
            if value == actual { continue }
            if key.isGain && read(.mode) != Temperature.custom.rawValue {
                return snapshot(warning: "自定义色温不可用，已停止应用")
            }
            guard writeVerified(key, value) else {
                return snapshot(warning: "\(key.title)未确认，已停止应用")
            }
        }
        var result = snapshot()
        if !result.values.matches(desired) { result.warning = "部分参数未生效，请核对" }
        return result
    }
}
