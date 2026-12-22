import Foundation

struct Preset: Identifiable, Codable, Equatable {
    var id = UUID()
    let name: String
    let values: Values
}

struct Library: Codable {
    var initial: Values?
    var presets: [Preset] = []
    static var fileURL: URL {
        URL.applicationSupportDirectory.appending(path: "Kuycon Control/P27D.json")
    }
    static func load(_ file: URL) throws -> Library {
        guard FileManager.default.fileExists(atPath: file.path) else { return Library() }
        let library = try JSONDecoder().decode(Library.self, from: Data(contentsOf: file))
        guard library.initial?.complete != false,
              library.presets.allSatisfy({ $0.values.complete }) else { throw CocoaError(.fileReadCorruptFile) }
        return library
    }
    func store(_ file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: file, options: .atomic)
    }
}
