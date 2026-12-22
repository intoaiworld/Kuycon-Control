import ServiceManagement
import Observation

@MainActor
protocol LoginManaging: AnyObject {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
    func openSettings()
}

extension SMAppService: LoginManaging {
    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

/// The user's macOS login items are the sole source of truth. A saved brightness
/// plan and changes made in System Settings must never re-register this app.
@Observable @MainActor
final class LoginItem {
    private let service: any LoginManaging
    private(set) var status: SMAppService.Status
    private(set) var failure: String?

    init(service: any LoginManaging = SMAppService.mainApp) {
        self.service = service
        status = service.status
    }

    var enabled: Bool { status == .enabled }
    var needsApproval: Bool { status == .requiresApproval }

    func refresh() {
        let current = service.status
        if current != status { failure = nil }
        status = current
    }

    func setEnabled(_ value: Bool) {
        refresh()
        failure = nil
        if value && needsApproval {
            openSettings()
            return
        }
        guard value != enabled else { return }
        do {
            if value { try service.register() }
            else { try service.unregister() }
        } catch {
            // Consent or registration may have changed since the last read.
            // Report the effective system setting even if the request failed.
            refresh()
            if enabled != value && !needsApproval { failure = error.localizedDescription }
            return
        }
        refresh()
        if enabled != value && !needsApproval {
            failure = "系统未确认此项更改，请检查登录项。"
        }
    }

    func openSettings() { service.openSettings() }
}
