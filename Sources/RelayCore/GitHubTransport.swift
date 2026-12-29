import Foundation
import CryptoKit

public struct GitHubTiming: Codable, Equatable, Sendable {
    public var nextCheck: Date?
    public var lastSuccess: Date?
    public var serverInterval = 60
    public var failures = 0
    public var stamp = ""
    public var lastModified: String?
    public var notificationStamp = ""
    public init() {}

    public mutating func schedule(at now:Date, problem:GitHubFailure?) {
        failures = problem == nil ? 0 : min(5,failures+1)
        let interval = max(max(60,serverInterval),min(900,60 * (1 << failures)))
        nextCheck = now.addingTimeInterval(TimeInterval(interval))
        if case .limited(let reset) = problem { nextCheck = max(nextCheck ?? now,reset) }
        if problem == nil { lastSuccess = now }
    }
}

public struct GitHubFetch: Sendable {
    public let page:GitHubSnapshot?
    public let timing:GitHubTiming
    public let failure:GitHubFailure?
    public init(page:GitHubSnapshot?, timing:GitHubTiming, failure:GitHubFailure? = nil) {
        self.page=page
        self.timing=timing
        self.failure=failure
    }
}

public protocol GitHubReading: Sendable {
    func check(config:GitHubConfig, previous:GitHubTiming, force:Bool) async -> GitHubFetch
}

struct GitHubResponse: Sendable {
    let code:Int
    let headers:[String:String]
    let data:Data

    init(output:Data) throws {
        guard let split=output.range(of:Data("\r\n\r\n".utf8)) ?? output.range(of:Data("\n\n".utf8)),
              let header=String(data:output[..<split.lowerBound],encoding:.utf8) else { throw GitHubFailure.unavailable }
        let lines=header.split(whereSeparator:\.isNewline)
        guard let first=lines.first,first.hasPrefix("HTTP/"),
              let status=first.split(separator:" ").dropFirst().first,let result=Int(status) else { throw GitHubFailure.invalid }
        var values=[String:String]()
        for line in lines.dropFirst() {
            let pair=line.split(separator:":",maxSplits:1)
            if pair.count==2 { values[pair[0].lowercased()] = String(pair[1]).trim }
        }
        code=result
        headers=values
        data=Data(output[split.upperBound...])
    }
    var interval:Int { max(60,Int(headers["x-poll-interval"] ?? "") ?? 60) }

    func validate(now:Date = Date()) throws {
        if let seconds=TimeInterval(headers["retry-after"] ?? ""),seconds.isFinite,seconds>0 {
            throw GitHubFailure.limited(now.addingTimeInterval(seconds + 1))
        }
        if headers["x-ratelimit-remaining"] == "0",
           let epoch=TimeInterval(headers["x-ratelimit-reset"] ?? ""),epoch.isFinite {
            throw GitHubFailure.limited(Date(timeIntervalSince1970:epoch+2))
        }
        switch code {
        case 200,304: return
        case 401: throw GitHubFailure.account
        case 403:
            if String(decoding:data.prefix(500),as:UTF8.self).lowercased().contains("rate limit") {
                throw GitHubFailure.limited(now.addingTimeInterval(300))
            }
            throw GitHubFailure.denied
        case 404: throw GitHubFailure.missing
        case 429: throw GitHubFailure.limited(now.addingTimeInterval(300))
        default: throw GitHubFailure.unavailable
        }
    }
}

/// Only the event loop and timeout handler share this small, locked cancellation handle.
private final class RunningRequest: @unchecked Sendable {
    private let lock=NSLock()
    private var process: Process?
    private var stopped = false
    func attach(_ value:Process) throws {
        lock.lock()
        defer { lock.unlock() }
        if stopped { throw CancellationError() }
        try value.run()
        process=value
    }
    func cancel() {
        lock.lock()
        stopped=true
        if let process,process.isRunning { process.terminate() }
        lock.unlock()
    }
    func finish() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        process=nil
        return stopped
    }
}

/// Only a standard local GitHub CLI is started. No shell, arbitrary command or token extraction.
enum GitHubCLI {
    static func executable() throws -> URL {
        let home=FileManager.default.homeDirectoryForCurrentUser
        for file in ["/opt/homebrew/bin/gh","/usr/local/bin/gh",home.appendingPathComponent(".local/bin/gh").path] {
            if FileManager.default.isExecutableFile(atPath:file) { return URL(fileURLWithPath:file) }
        }
        throw GitHubFailure.unavailableCLI
    }
    static func request(_ args:[String], input:Data? = nil) async throws -> GitHubResponse {
        try Task.checkCancellation()
        let handle=RunningRequest()
        return try await withTaskCancellationHandler(operation:{
            try await Task.detached(priority:.utility) {
                let process=Process()
                process.executableURL=try executable()
                let home=FileManager.default.homeDirectoryForCurrentUser
                process.currentDirectoryURL=home
                process.arguments=["api","--hostname","github.com","--include"] + args
                process.environment=["HOME":home.path,"PATH":"/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
                                     "GH_PROMPT_DISABLED":"1","GH_NO_UPDATE_NOTIFIER":"1","GH_NO_EXTENSION_UPDATE_NOTIFIER":"1",
                                     "GH_HOST":"github.com","NO_COLOR":"1","GH_PAGER":"cat","LC_ALL":"en_US.UTF-8"]
                let output=Pipe()
                process.standardOutput=output
                process.standardError=FileHandle.nullDevice
                let pipe=Pipe()
                process.standardInput = input == nil ? FileHandle.nullDevice : pipe.fileHandleForReading
                try handle.attach(process)
                let timeout=DispatchWorkItem { handle.cancel() }
                DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+25,execute:timeout)
                defer {
                    timeout.cancel()
                    if process.isRunning { handle.cancel() }
                    _ = handle.finish()
                    try? output.fileHandleForReading.close()
                }
                if let input {
                    try? pipe.fileHandleForReading.close()
                    defer { try? pipe.fileHandleForWriting.close() }
                    try pipe.fileHandleForWriting.write(contentsOf:input)
                }
                var buffer=Data()
                while let bytes=try output.fileHandleForReading.read(upToCount:64*1024), !bytes.isEmpty {
                    guard buffer.count + bytes.count < 12*1024*1024 else { throw GitHubFailure.tooLarge }
                    buffer.append(bytes)
                }
                process.waitUntilExit()
                if handle.finish() { throw GitHubFailure.timedOut }
                guard !buffer.isEmpty else { throw GitHubFailure.unavailable }
                let response=try GitHubResponse(output:buffer)
                if process.terminationStatus != 0 && response.code==200 {
                    // gh also returns a nonzero exit code for a valid GraphQL error envelope.
                    let json=try? JSONSerialization.jsonObject(with:response.data) as? [String:Any]
                    if (json?["errors"] as? [Any])?.isEmpty != false {throw GitHubFailure.invalid}
                }
                return response
            }.value
        },onCancel:{ handle.cancel() })
    }
}

public struct GitHubClient: GitHubReading {
    public init() {}
    public func check(config:GitHubConfig, previous:GitHubTiming, force:Bool) async -> GitHubFetch {
        var timing=previous
        do {
            guard config.isUsable else { throw GitHubFailure.configuration }
            var args=["/repos/" + config.repository + "/notifications?all=true&per_page=1"]
            if let stamp=previous.lastModified, stamp.utf8.count<80,
               stamp.range(of:#"^[0-9a-zA-Z, :\-]+$"#,options:.regularExpression) != nil {
                args += ["--header","If-Modified-Since: " + stamp]
            }
            let hint=try await GitHubCLI.request(args)
            timing.serverInterval=hint.interval
            try hint.validate()
            let notification = hint.code==304 ? previous.notificationStamp :
                SHA256.hash(data:hint.data).map {String(format:"%02x",$0)}.joined()
            let query = try GitHubQueries.request(GitHubQueries.stamp,config:config)
            let head = try await GitHubCLI.request(["graphql","--input","-"],input:query)
            try head.validate()
            let digest = "v3-" + (try GitHubDecoding.fingerprint(head.data,config:config))
            let fetch = force || digest != previous.stamp || notification != previous.notificationStamp
            var page:GitHubSnapshot?
            if fetch {
                let details=try GitHubQueries.request(GitHubQueries.details,config:config)
                let response=try await GitHubCLI.request(["graphql","--input","-"],input:details)
                try response.validate()
                page=try GitHubDecoding.snapshot(response.data,config:config)
            }
            timing.lastModified=hint.headers["last-modified"] ?? (hint.code==304 ? previous.lastModified : nil)
            timing.notificationStamp=notification
            timing.stamp=digest
            timing.schedule(at:.now,problem:nil)
            return GitHubFetch(page:page,timing:timing)
        } catch {
            let problem=(error as? GitHubFailure) ?? .unavailable
            timing.schedule(at:.now,problem:problem)
            return GitHubFetch(page:nil,timing:timing,failure:problem)
        }
    }
}
