import Foundation
import Darwin

public enum WorkspaceError: LocalizedError {
    case changed, invalid, locked
    public var errorDescription: String? {
        switch self {
        case .changed: "工作区已被其他进程更改，未覆盖文件。请重新载入。"
        case .invalid: "工作区格式不兼容或已损坏。已保留原文件。"
        case .locked: "工作区正由另一窗口保存，请稍后重试。"
        }
    }
}

public struct WorkspaceFile: Sendable {
    public let url: URL
    public init(url: URL) { self.url = url }
    public static var standard: WorkspaceFile {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return WorkspaceFile(url: base.appendingPathComponent("RelayShelf/workspace.json"))
    }
    public var backup: URL { url.appendingPathExtension("bak") }

    private func validate(_ data: Data) throws -> Workspace {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let ws = try? decoder.decode(Workspace.self, from: data),
              ws.schema == 1, Set(ws.projects.map(\.id)).count == ws.projects.count,
              ws.projects.allSatisfy({ $0.validationError == nil }) else { throw WorkspaceError.invalid }
        let projects = Dictionary(uniqueKeysWithValues:ws.projects.map { ($0.id.uuidString,$0) })
        for (key, trail) in ws.trails {
            guard let project = projects[key], trail.records.count <= 12,
                  Set(trail.records.map(\.id)).count == trail.records.count else { throw WorkspaceError.invalid }
            let allowed = Set(project.sources.map(\.id))
            for record in trail.records + [trail.seen].compactMap({ $0 }) {
                let ids = record.readings.map(\.id)
                guard ids.count == Set(ids).count, Set(ids).isSubset(of:allowed) else { throw WorkspaceError.invalid }
            }
        }
        return ws
    }

    public func load() throws -> (workspace: Workspace, data: Data?) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            if fm.fileExists(atPath: backup.path) { throw WorkspaceError.changed }
            return (Workspace(),nil)
        }
        let data = try Data(contentsOf: url)
        return (try validate(data),data)
    }

    /// Compare-and-swap with a sibling lock. Never silently reset an unreadable workspace.
    @discardableResult public func save(_ workspace: Workspace, expecting previous: Data?) throws -> Data {
        let fm = FileManager.default
        let dir = url.deletingLastPathComponent()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(url.appendingPathExtension("lock").path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw WorkspaceError.locked }
        defer { close(fd) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw WorkspaceError.locked }
        let actual = try load()
        guard actual.data == previous else { throw WorkspaceError.changed }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys,.prettyPrinted,.withoutEscapingSlashes]
        let data = try encoder.encode(workspace)
        _ = try validate(data)
        if data == previous { return data }
        if let previous {
            try previous.write(to: backup, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
        }
        try data.write(to: url, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        return data
    }
}
