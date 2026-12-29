import Foundation

public struct GitHubConfig: Equatable, Codable, Sendable {
    public var repository: String
    public var linkedPull: String
    public var enabled: Bool
    public var alerts: Bool

    public init(repository: String = "", linkedPull: String = "", enabled: Bool = false, alerts: Bool = true) {
        self.repository = repository
        self.linkedPull = linkedPull
        self.enabled = enabled
        self.alerts = alerts
    }

    public var normalized: Self {
        var value = self
        let prefix = "https://github.com/"
        let raw = repository.trim
        value.repository = (raw.hasPrefix(prefix) ? String(raw.dropFirst(prefix.count)) : raw)
            .trimmingCharacters(in: CharacterSet(charactersIn:"/"))
        value.linkedPull = linkedPull.trim.trimmingCharacters(in: CharacterSet(charactersIn:"/"))
        return value
    }

    public static func validRepository(_ slug: String) -> Bool {
        let pattern = #"^[a-zA-Z0-9][a-zA-Z0-9-]{0,38}/[a-zA-Z0-9_.-]{1,100}$"#
        return slug.range(of:pattern,options:.regularExpression) != nil &&
            !slug.hasSuffix("/.") && !slug.hasSuffix("/..") && !slug.contains(where:\.isWhitespace)
    }

    public var link: (repository:String, number:Int)? {
        let prefix = "https://github.com/"
        guard linkedPull.hasPrefix(prefix) else { return nil }
        let parts = linkedPull.dropFirst(prefix.count).components(separatedBy:"/")
        guard parts.count == 4, parts[2] == "pull",
              let n = Int(parts[3]), n > 0, n <= Int(Int32.max), parts[3] == String(n) else { return nil }
        let name = parts[0] + "/" + parts[1]
        guard Self.validRepository(name) else { return nil }
        return (name,n)
    }
    public var validationError: String? {
        if !Self.validRepository(repository) { return "请填写公开仓库的「所有者/仓库名」。" }
        if !linkedPull.isEmpty {
            guard let link else { return "额外跟进项需为完整的 https://github.com/所有者/仓库/pull/编号 链接。" }
            if link.repository.lowercased() == repository.lowercased() { return "本仓库的修改请求已经包含在内。" }
        }
        return nil
    }
    public var isUsable: Bool { enabled && validationError == nil }
    public var key: String { repository.lowercased() + "|" + linkedPull.lowercased() }

    /// Only GitHub pages matching the configured project or the single linked PR can be opened.
    public func destination(_ text: String) -> URL? {
        guard validationError == nil, text.hasPrefix("https://github.com/"),
              let components = URLComponents(string:text), components.scheme == "https",
              components.host == "github.com", components.port == nil, components.password == nil,
              components.user == nil, components.query == nil,
              !components.percentEncodedPath.contains("%"), !text.contains("\\") else { return nil }
        let path = String(components.path.dropFirst())
        let lower = path.lowercased()
        if lower == repository.lowercased() { return components.url }
        if let link, lower == link.repository.lowercased() + "/pull/\(link.number)" { return components.url }
        let prefix = repository.lowercased() + "/"
        guard lower.hasPrefix(prefix) else { return nil }
        let route = String(lower.dropFirst(prefix.count))
        let allowed = #"^((issues|pull|discussions)/[1-9][0-9]*|commit/[a-f0-9]{40}|commits|pulls|issues|discussions)$"#
        guard route.range(of:allowed,options:.regularExpression) != nil else { return nil }
        return components.url
    }
}

public enum GitHubKind: String, Codable, Sendable, CaseIterable {
    case issue, pull, discussion, branch
    public var label: String {
        switch self {
        case .issue: "任务"
        case .pull: "修改请求"
        case .discussion: "讨论"
        case .branch: "主分支"
        }
    }
}

public enum GitHubAction: String, Codable, Sendable {
    case opened, proposed, posted, assigned, unassigned, volunteer, comment, reply, review, reviewComment
    case committed, merged, closed, reopened
    public var label: String {
        switch self {
        case .opened: "新任务"
        case .proposed: "提交修改"
        case .posted: "新讨论"
        case .assigned: "已指派"
        case .unassigned: "解除指派"
        case .volunteer: "认领意向"
        case .comment: "留言"
        case .reply: "回复"
        case .review: "代码审查"
        case .reviewComment: "行内评论"
        case .committed: "代码提交"
        case .merged: "已合并"
        case .closed: "已关闭"
        case .reopened: "重新开启"
        }
    }
    public static func commentType(_ body:String) -> Self {
        let text = body.trim.lowercased()
        let starters = ["我来做","我来试试","我来负责","我想认领","我认领","我来认领","我来接手","我来修","我来解决","我想做这个","我来试一下","我可以认领","我想试试",
                        "i'll take this","i’ll take this","i can take this","i'd like to work on","i would like to work on",
                        "i can work on this","i'll work on this","please assign this to me","can i work on this",
                        "i’d like to work on","i would like to take this","i'd like to take this","can i take this","i can do this"]
        if starters.contains(where:text.hasPrefix) || text=="/assign me" || text=="/claim" { return .volunteer }
        return .comment
    }
}

public struct GitHubEvent: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let action: GitHubAction
    public let actor: String
    public let text: String
    public let url: String
    public let date: Date
    // Optional for existing 0.2.0 caches. Only a confirmed User node is an assignment shortcut.
    public let authorUserID: String?
    public let reviewThreadID: String?
    public init(id:String, action:GitHubAction, actor:String, text:String, url:String, date:Date,
                authorUserID:String? = nil, reviewThreadID:String? = nil) {
        self.id=id
        self.action=action
        self.actor=actor
        self.text=text
        self.url=url
        self.date=date
        self.authorUserID=authorUserID
        self.reviewThreadID=reviewThreadID
    }
    public var summary: String {
        let name = actor.isEmpty ? "GitHub" : actor
        return name + " · " + action.label + (text.isEmpty ? "" : "　" + text)
    }
}

public struct GitHubThread: Codable, Identifiable, Sendable, Equatable {
    public let id: String
    public let kind: GitHubKind
    public let repository: String
    public let number: Int
    public let title: String
    public let url: String
    public let status: String
    public let assignees: [String]
    public let events: [GitHubEvent]
    public let modified: Date

    public init(id:String, kind:GitHubKind, repository:String, number:Int, title:String, url:String,
                status:String, assignees:[String], events:[GitHubEvent], modified:Date) {
        self.id=id
        self.kind=kind
        self.repository=repository
        self.number=number
        self.title=title
        self.url=url
        self.status=status
        self.assignees=assignees
        self.events=events.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
        self.modified=modified
    }
    public var tag: String { kind.label + (number > 0 ? " #\(number)" : "") }
    public func matches(_ query:String) -> Bool {
        guard !query.trim.isEmpty else { return true }
        let text = ([tag, repository, title, status] + assignees + events.map(\.summary)).joined(separator:" ")
        return query.split(whereSeparator:\.isWhitespace).allSatisfy { text.localizedStandardContains(String($0)) }
    }
}

public struct GitHubSnapshot: Sendable {
    public let viewer: String
    public let threads: [GitHubThread]
    public let partial: Bool
    public init(viewer:String, threads:[GitHubThread], partial:Bool = false) {
        self.viewer=viewer
        self.threads=threads
        self.partial=partial
    }
}

public struct GitHubNotice: Sendable, Equatable {
    public let threadID: String
    public let threadName: String
    public let event: GitHubEvent
    public var title: String { event.action.label + " · " + threadName.short(64) }
    public var body: String { event.summary.short(145) }
}

public struct GitHubInbox: Codable, Equatable, Sendable {
    public let schema: Int
    public var config: GitHubConfig
    public private(set) var threads: [GitHubThread] = []
    public private(set) var unread = Set<String>()
    public private(set) var viewer = ""
    public private(set) var baseline: Date?
    public private(set) var partial = false
    public private(set) var known: [String] = []

    public init(config: GitHubConfig = GitHubConfig()) {
        schema = 1
        self.config = config
    }
    public func unreadCount(_ thread: GitHubThread) -> Int {
        thread.events.filter { unread.contains($0.id) }.count
    }
    public mutating func markRead(_ thread:GitHubThread) { unread.subtract(thread.events.map(\.id)) }
    public mutating func markAllRead() { unread.removeAll() }

    /// Apply just the verified object. The next normal sync can still detect other people's changes.
    public mutating func record(_ receipt:GitHubReceipt) {
        guard let index=threads.firstIndex(where:{$0.id==receipt.threadID}) else {return}
        let old=threads[index]
        var events=old.events
        if let event=receipt.event, !events.contains(where:{$0.id==event.id}) {
            events.append(event)
            if !known.contains(event.id) {known.append(event.id)}
        }
        threads[index]=GitHubThread(id:old.id,kind:old.kind,repository:old.repository,number:old.number,
            title:old.title,url:old.url,status:old.status,assignees:receipt.assignees ?? old.assignees,
            events:events,modified:max(old.modified,receipt.event?.date ?? old.modified))
    }

    /// Baseline imports and account switches are silent. Store stable event IDs before delivering alerts.
    @discardableResult public mutating func merge(_ page: GitHubSnapshot, at date:Date) -> [GitHubNotice] {
        if viewer.lowercased() != page.viewer.lowercased() { self = GitHubInbox(config:config) }
        viewer = page.viewer
        let last = Set(known)
        var incoming = Set<String>()
        var fresh = [GitHubNotice]()
        let existingTopics = Set(threads.map(\.id))
        // Work out whether a commit was pushed before deduplicating across PRs and the default branch.
        let pushes = Set(page.threads.filter { existingTopics.contains($0.id) || $0.kind == .branch }
            .flatMap { $0.events.filter { $0.action == .committed }.map(\.id) })
        let ordered = page.threads.sorted { a,b in
            a.modified == b.modified ? a.id < b.id : a.modified > b.modified
        }
        for thread in ordered {
            for event in thread.events {
                guard incoming.insert(event.id).inserted, let baseline, !last.contains(event.id),
                      event.actor.lowercased() != viewer.lowercased() else { continue }
                // A newly pushed commit may have been authored days ago.
                let pushed = event.action == .committed && pushes.contains(event.id)
                guard pushed || event.date >= baseline.addingTimeInterval(-2) else { continue }
                fresh.append(GitHubNotice(threadID:thread.id,threadName:thread.tag + " " + thread.title,event:event))
                unread.insert(event.id)
            }
        }
        if baseline == nil { baseline = date }
        let retained = known.filter { !incoming.contains($0) }.suffix(6000)
        known = Array(retained) + incoming.sorted()
        unread.formIntersection(incoming)
        threads = ordered
        partial = page.partial
        return fresh.sorted { $0.event.date < $1.event.date }
    }
}
