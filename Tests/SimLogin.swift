import ServiceManagement
import Foundation

@MainActor
final class SimLogin: LoginManaging {
    var status: SMAppService.Status = .notRegistered
    var afterRegister: SMAppService.Status = .enabled
    var fail = false
    var registrations = 0
    var removals = 0
    var settingsVisits = 0

    func register() throws {
        registrations += 1
        if fail { throw CocoaError(.fileWriteNoPermission) }
        status = afterRegister
    }
    func unregister() throws {
        removals += 1
        if fail { throw CocoaError(.fileWriteNoPermission) }
        status = .notRegistered
    }
    func openSettings() { settingsVisits += 1 }
}
