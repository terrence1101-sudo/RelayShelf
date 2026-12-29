import Foundation
import Darwin

/// An opt-in inbox and a small timing file, isolated from the private project workspace.
public struct GitHubFile: Sendable {
    public let url: URL
    public var clockURL:URL { url.deletingLastPathComponent().appendingPathComponent("github-refresh.json") }
    public static var standard:Self { Self(directory:WorkspaceFile.standard.url.deletingLastPathComponent()) }

    public init(directory:URL) { url=directory.appendingPathComponent("github.json") }

    private struct ClockFile: Codable { let scope:String; let timing:GitHubTiming }

    private func contents(_ path:URL) throws -> Data? {
        let fd=open(path.path,O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0 && errno == ENOENT { return nil }
        guard fd >= 0 else { throw GitHubFailure.stateFile }
        let handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer { try? handle.close() }
        var info=stat()
        guard fstat(fd,&info)==0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size>0, info.st_size<24*1024*1024,
              let data=try handle.read(upToCount:Int(info.st_size)+1), data.count==info.st_size else { throw GitHubFailure.stateFile }
        return data
    }

    private func valid(_ value:GitHubInbox) -> Bool {
        let config=value.config
        guard value.schema==1,config.validationError==nil,Set(value.threads.map(\.id)).count==value.threads.count,
              value.threads.allSatisfy({ thread in
                  config.destination(thread.url) != nil &&
                  Set(thread.events.map(\.id)).count==thread.events.count &&
                  thread.events.allSatisfy { config.destination($0.url) != nil }
              }) else { return false }
        let represented=Set(value.threads.flatMap { $0.events.map(\.id) })
        return value.unread.isSubset(of:represented) && represented.isSubset(of:Set(value.known))
    }

    public func load() throws -> (inbox:GitHubInbox, timing:GitHubTiming, original:Data?) {
        guard let data=try contents(url) else {return (GitHubInbox(),GitHubTiming(),nil)}
        guard let value=try? JSONDecoder().decode(GitHubInbox.self,from:data), valid(value) else {throw GitHubFailure.stateFile}
        var timing=GitHubTiming()
        if let clock=try contents(clockURL),let parsed=try? JSONDecoder().decode(ClockFile.self,from:clock),
           parsed.scope==value.config.key, (60...86400).contains(parsed.timing.serverInterval),
           (0...5).contains(parsed.timing.failures) {
            timing=parsed.timing
        }
        return (value,timing,data)
    }

    /// Commit new event IDs first. The caller notifies only after a successful save.
    @discardableResult public func save(_ inbox:GitHubInbox, timing:GitHubTiming, expecting:Data?) throws -> Data {
        let manager=FileManager.default
        let dir=url.deletingLastPathComponent()
        try manager.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let lock=open(url.appendingPathExtension("lock").path,O_CREAT | O_CLOEXEC | O_RDWR | O_NOFOLLOW,0o600)
        guard lock>=0 else {throw GitHubFailure.stateFile}
        defer {close(lock)}
        guard flock(lock,LOCK_EX|LOCK_NB)==0,try contents(url)==expecting else {throw GitHubFailure.conflict}
        guard valid(inbox) else {throw GitHubFailure.stateFile}
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        let data=try encoder.encode(inbox)
        guard data.count < 24*1024*1024 else {throw GitHubFailure.tooLarge}
        func write(_ bytes:Data,_ file:URL) throws {
            try bytes.write(to:file,options:.atomic)
            try manager.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
        }
        if data != expecting {try write(data,url)}
        try write(encoder.encode(ClockFile(scope:inbox.config.key,timing:timing)),clockURL)
        return data
    }
}
