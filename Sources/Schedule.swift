import Foundation

struct LightPeriod: Codable, Equatable, Sendable {
    var minute: Int
    var brightness: Int
    var valid: Bool { (0..<1440).contains(minute) && Control.brightness.accepts(brightness) }
    var label: String { String(format: "%02d:%02d", minute / 60, minute % 60) }
}

struct LightSchedule: Codable, Equatable, Sendable {
    var enabled = false
    var day = LightPeriod(minute: 8 * 60, brightness: 25)
    var night = LightPeriod(minute: 20 * 60, brightness: 10)
    var warmNight = false
    var valid: Bool { day.valid && night.valid && day.minute != night.minute }

    struct Phase {
        let night: Bool
        let start: Date
        let next: Date
    }

    func phase(at now: Date, calendar: Calendar = .autoupdatingCurrent) -> Phase {
        func boundary(_ rule: LightPeriod, _ direction: Calendar.SearchDirection) -> Date {
            let pattern = DateComponents(hour: rule.minute / 60, minute: rule.minute % 60, second: 0)
            // Include the instant of the transition itself even at zero seconds.
            let anchor = direction == .backward ? Date(timeIntervalSince1970: floor(now.timeIntervalSince1970) + 0.5) : now
            return calendar.nextDate(after: anchor, matching: pattern, matchingPolicy: .nextTime,
                                     repeatedTimePolicy: .first, direction: direction) ?? now
        }
        let morning = boundary(day, .backward)
        let evening = boundary(night, .backward)
        return Phase(night: evening > morning, start: max(morning, evening),
                     next: min(boundary(day, .forward), boundary(night, .forward)))
    }
}

/// Store this separately so a change of schedule never rewrites the user's presets.
struct ScheduleRecord: Codable, Equatable {
    var settings = LightSchedule()
    // Captured just before the monitor is switched to warm, including any
    // custom gains. Keep it until the colour is restored, even across restarts.
    var beforeWarm: Values?
    var appliedAt: Date?

    static func load(_ url: URL) throws -> ScheduleRecord {
        guard FileManager.default.fileExists(atPath: url.path) else { return ScheduleRecord() }
        let record = try JSONDecoder().decode(ScheduleRecord.self, from: Data(contentsOf: url))
        guard record.settings.valid, record.beforeWarm?.complete != false else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return record
    }
    func save(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

extension Display {
    func applyPeriod(from state: Reading, brightness: Int?, warming: Bool, beforeWarm: Values?) -> Reading {
        guard state.values.complete, state.warning == nil else { return state }
        var target = state.values
        if let brightness { target[.brightness] = brightness }
        if warming {
            target[.mode] = Temperature.warm.rawValue
        } else if let saved = beforeWarm, state.values[.mode] == Temperature.warm.rawValue {
            // Respect a manual colour change made after the night transition.
            target[.mode] = saved[.mode]
            if saved.customColor {
                for key in Control.colors { target[key] = saved[key] }
            }
        }
        if target[.mode] != state.values[.mode] {
            // A colour mode change may reset other controls. Recheck them and
            // restore only the values changed by the firmware.
            return apply(target)
        }
        guard let brightness, brightness != state.values[.brightness] else { return state }
        return adjust(.brightness, to: brightness, previous: state.values)
    }
}
