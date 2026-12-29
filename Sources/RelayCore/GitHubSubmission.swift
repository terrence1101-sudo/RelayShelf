import Foundation

public enum GitHubWriteError: Error, Equatable, Sendable, LocalizedError {
    case unavailable, changed, account, empty, tooLong, login, permission, locked, gone, full, pendingReview
    case failedRead, rejected, notAssigned, uncertain, busy, duplicate
    case rateLimited(Date)

    public var errorDescription:String? {
        switch self {
        case .unavailable: "请先恢复 GitHub 连接，再操作。"
        case .changed: "仓库、原帖或留言已变化。请返回收件箱核对。"
        case .account: "本机 GitHub 登录与收件箱账号不同。请先确认账号。"
        case .empty: "请写下回复内容。"
        case .tooLong: "回复过长，请缩短后再发送。"
        case .login: "请使用有效的 GitHub 个人用户名。"
        case .permission: "当前账号没有此操作的权限，请检查仓库权限或 gh 登录授权。"
        case .locked: "这项任务已经关闭，或此对话已锁定。"
        case .gone: "找不到原帖、留言或用户。请核对 GitHub 原文。"
        case .full: "此任务已有 10 位负责人，无法继续添加。"
        case .pendingReview: "当前账号有待提交的代码审查。请先在 GitHub 处理，避免回复进入待提交审查。"
        case .failedRead: "未能核对 GitHub 最新状态，尚未提交。请检查连接后重试。"
        case .rejected: "GitHub 没有接受这次操作。请核对权限、对象和内容。"
        case .notAssigned: "GitHub 返回的负责人名单里没有此人。可请对方先在这项任务下留言，再核对指派资格。"
        case .uncertain: "未收到完整回执，操作可能已生效。请先打开原帖核对，避免重复提交。"
        case .busy: "上一项操作正在提交，请稍候。"
        case .duplicate: "相同内容刚刚提交过，请先到原帖核对。"
        case .rateLimited(let date): "GitHub 暂时限流，请在 " + ClockText.stamp(date,"MM/dd HH:mm:ss") + " 后重试。"
        }
    }
}

public struct GitHubReceipt: Equatable, Sendable {
    public let threadID:String
    public let url:String
    public let event:GitHubEvent?
    public let assignees:[String]?
    public let alreadyAssigned:Bool

    public init(threadID:String,url:String,event:GitHubEvent? = nil,assignees:[String]? = nil,alreadyAssigned:Bool = false) {
        self.threadID=threadID
        self.url=url
        self.event=event
        self.assignees=assignees
        self.alreadyAssigned=alreadyAssigned
    }
}

public protocol GitHubPosting:Sendable {
    func perform(_ request:GitHubSubmission) async throws -> GitHubReceipt
}

public extension GitHubEvent {
    var acceptsReply:Bool {
        switch action {
        case .comment,.reply,.volunteer,.review: true
        case .reviewComment: reviewThreadID != nil
        default:false
        }
    }
    var canNominate:Bool {
        [.volunteer,.comment,.reply].contains(action) && authorUserID?.isEmpty == false &&
            GitHubSubmission.validLogin(actor)
    }
}

public extension GitHubThread {
    var openIssue:Bool {kind == .issue && status == "开放"}
    var candidates:[GitHubEvent] {
        let authors=Set(assignees.map{$0.lowercased()})
        var seen=Set<String>()
        let ranked=events.filter{$0.action == .volunteer}+events.filter{$0.action != .volunteer}
        return ranked.filter {
            $0.canNominate && !authors.contains($0.actor.lowercased()) && seen.insert($0.actor.lowercased()).inserted
        }
    }
    func containsLogin(_ login:String) -> Bool {
        assignees.contains { $0.caseInsensitiveCompare(login) == .orderedSame }
    }
}

/// Everything visible on the confirmation screen is frozen before the first network request.
public struct GitHubSubmission:Equatable,Sendable {
    public enum Operation:Equatable,Sendable {
        case reply(String)
        case assign(String)
    }
    public let id:UUID
    public let config:GitHubConfig
    public let viewer:String
    public let thread:GitHubThread
    public let source:GitHubThread
    public let event:GitHubEvent?
    public let operation:Operation

    public init(config:GitHubConfig,viewer:String,thread:GitHubThread,source:GitHubThread? = nil,
                event:GitHubEvent? = nil,operation:Operation,id:UUID = UUID()) {
        self.id=id
        self.config=config
        self.viewer=viewer
        self.thread=thread
        self.source=source ?? thread
        self.event=event
        self.operation=operation
    }
    public static func handle(_ raw:String)->String {
        let value=raw.trim
        return value.hasPrefix("@") ? String(value.dropFirst()) : value
    }
    public static func validLogin(_ value:String)->Bool {
        value.range(of:#"^[A-Za-z0-9](?:[A-Za-z0-9-]{0,37}[A-Za-z0-9])?$"#,options:.regularExpression) != nil &&
            !value.contains("--") && value==value.trim
    }
    public var assignee:String? {
        if case .assign(let user)=operation {return Self.handle(user)}
        return nil
    }

    /// Never quote remote Markdown. Generate only verified GitHub comment links and plain handles.
    public var body:String {
        guard case .reply(let text)=operation else {return ""}
        let value=text.replacingOccurrences(of:"\r\n",with:"\n").replacingOccurrences(of:"\r",with:"\n")
            .trimmingCharacters(in:.newlines)
        guard let event else {return value}
        var prefix=[String]()
        if event.authorUserID != nil, Self.validLogin(event.actor), event.actor.lowercased() != viewer.lowercased() {
            prefix.append("@"+event.actor)
        }
        if (thread.kind == .issue || thread.kind == .pull) && event.action != .reviewComment,
           event.url.hasPrefix(thread.url+"#"),
           let anchor=URLComponents(string:event.url)?.fragment,
           anchor.range(of:#"^(issuecomment-|pullrequestreview-)[0-9]+$"#,options:.regularExpression) != nil {
            prefix.append("[原留言]("+thread.url+"#"+anchor+")")
        }
        return prefix.isEmpty ? value : prefix.joined(separator:" ")+"\n\n"+value
    }

    private func inScope(_ value:GitHubThread)->Bool {
        let path:String
        switch value.kind {
        case .issue:path="issues"
        case .discussion:path="discussions"
        case .pull:path="pull"
        case .branch:return false
        }
        let address="https://github.com/\(value.repository)/\(path)/\(value.number)"
        return !value.id.isEmpty && value.number>0 && config.destination(value.url) != nil &&
            value.url.lowercased()==address.lowercased()
    }

    public func validate() throws {
        guard config.isUsable, !viewer.isEmpty else {throw GitHubWriteError.unavailable}
        guard inScope(thread), inScope(source) else {throw GitHubWriteError.changed}
        if let event {
            guard source.events.contains(event),config.destination(event.url) != nil else {throw GitHubWriteError.changed}
        }
        switch operation {
        case .reply(let text):
            guard thread.id==source.id, event?.acceptsReply != false else {throw GitHubWriteError.changed}
            guard !text.trim.isEmpty else {throw GitHubWriteError.empty}
            guard body.utf16.count<=65536 else {throw GitHubWriteError.tooLong}
        case .assign:
            guard thread.openIssue,thread.repository.lowercased()==config.repository.lowercased(),
                  source.repository.lowercased()==config.repository.lowercased() else {throw GitHubWriteError.locked}
            guard let assignee, Self.validLogin(assignee) else {throw GitHubWriteError.login}
            if let event {
                guard event.canNominate, event.actor.lowercased()==assignee.lowercased(),
                      source.id==thread.id || source.kind == .discussion else {throw GitHubWriteError.changed}
            } else if source.id != thread.id {throw GitHubWriteError.changed}
        }
    }
}
