import AppKit

@MainActor final class SimVideo: VideoBackend {
    static let base = DesktopSize(width: 1920, height: 1080, pixels: 3840, rows: 2160)
    static let wide = DesktopSize(width: 2560, height: 1440, pixels: 5120, rows: 2880)
    var id: CGDirectDisplayID = 2
    var current = VideoSetting(mode: VideoMode(SimVideo.base, 120000), hdr: false)
    var modes = [base, wide].flatMap { s in [60000, 120000, 144000].map { VideoMode(s, $0) } }
    var offline = false
    var accept = true
    var allowPermanent = true
    var commitCount = 0
    var storedMode: VideoMode?
    var changeHDROnCommit = false
    var changes = 0
    var allowHDR = true
    func status() -> VideoStatus? {
        offline ? nil : VideoStatus(id: id, current: current, modes: modes)
    }
    func setMode(_ mode: VideoMode, id: CGDirectDisplayID, commit: Bool) -> Bool {
        guard accept, self.id == id, modes.contains(mode), (!commit || allowPermanent) else { return false }
        current.mode = mode
        if commit {
            commitCount += 1
            storedMode = mode
            if changeHDROnCommit { current.hdr = true }
        }
        changes += 1
        return true
    }
    func setHDR(_ hdr: Bool, id: CGDirectDisplayID) -> Bool {
        guard accept && allowHDR && self.id == id else { return false }
        current.hdr = hdr
        changes += 1
        return true
    }
}
