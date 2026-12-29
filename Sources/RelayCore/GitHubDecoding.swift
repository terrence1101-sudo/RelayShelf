import Foundation
import CryptoKit

public enum GitHubFailure: Error, Sendable, Equatable, LocalizedError {
    case configuration, unavailableCLI, account, denied, missing, invalid, privateRepo, tooLarge, unavailable, timedOut, stateFile, conflict
    case limited(Date)

    public var errorDescription: String? {
        switch self {
        case .configuration: "请先设置 GitHub 公开仓库。"
        case .unavailableCLI: "未找到 GitHub CLI。请安装 gh 并在终端运行 gh auth login。"
        case .account: "请检查本机 GitHub CLI 登录状态和通知读取权限。"
        case .denied: "GitHub 拒绝访问，请检查仓库或 gh 的读取权限。"
        case .missing: "没有找到指定公开仓库或额外跟进的修改请求。"
        case .invalid: "GitHub 返回的数据不完整，保留上次记录。"
        case .privateRepo: "此版本只接入公开仓库，已停止读取。"
        case .tooLarge: "本次返回内容过大，保留上次记录。"
        case .unavailable: "暂时无法连接 GitHub，请检查网络。"
        case .timedOut: "连接 GitHub 超时，保留上次记录。"
        case .stateFile: "GitHub 本地记录无法读写，原文件已保留。"
        case .conflict: "另一个窗口更改了 GitHub 记录，请重新打开交接台。"
        case .limited(let at): "GitHub 暂时限流，可在 " + ClockText.stamp(at) + " 后重试。"
        }
    }
}

public enum GitHubDecoding {
    struct Person: Decodable { let login:String?; let id:String? }
    struct PageInfo: Decodable { let hasPreviousPage:Bool? }
    struct Page<T:Decodable>: Decodable {
        let nodes:[T?]
        let totalCount:Int?
        let pageInfo:PageInfo?
        var items:[T] { nodes.compactMap { $0 } }
        var truncated: Bool { pageInfo?.hasPreviousPage == true || (totalCount ?? 0) > nodes.count }
    }
    struct Revision: Decodable {
        struct CommitAuthor: Decodable { let user:Person? }
        let oid:String
        let url:String
        let committedDate:Date
        let messageHeadline:String
        let author:CommitAuthor?
    }
    struct CommitItem: Decodable { let commit:Revision }
    struct Branch: Decodable {
        struct Target: Decodable { let history:Page<Revision>? }
        let name:String
        let target:Target?
    }
    struct Item: Decodable {
        let __typename:String?
        let id:String
        let createdAt:Date
        let url:String?
        let author:Person?
        let actor:Person?
        let assignee:Person?
        let bodyText:String?
        let replies:Page<Item>?
    }
    struct ReviewThread:Decodable { let id:String?; let comments:Page<Item> }
    struct Subject: Decodable {
        let id:String
        let number:Int
        let title:String
        let url:String
        let createdAt:Date
        let updatedAt:Date
        let bodyText:String
        let state:String?
        let closed:Bool?
        let isDraft:Bool?
        let author:Person?
        let assignees:Page<Person>?
        let timelineItems:Page<Item>?
        let comments:Page<Item>?
        let reviewThreads:Page<ReviewThread>?
        let commits:Page<CommitItem>?
    }
    struct Repository: Decodable {
        let nameWithOwner:String
        let isPrivate:Bool
        let issues:Page<Subject>?
        let pullRequests:Page<Subject>?
        let discussions:Page<Subject>?
        let defaultBranchRef:Branch?
        let pullRequest:Subject?
    }
    struct Query: Decodable {
        let viewer:Person
        let repository:Repository?
        let linked:Repository?
    }
    struct Envelope: Decodable { let data:Query }

    private static func validated(_ data:Data, config:GitHubConfig) throws -> [String:Any] {
        guard let wrapper = try? JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw GitHubFailure.invalid }
        if let errors = wrapper["errors"] as? [[String:Any]], !errors.isEmpty {
            if errors.contains(where:{ $0["type"] as? String == "NOT_FOUND" }) { throw GitHubFailure.missing }
            if errors.contains(where:{ $0["type"] as? String == "FORBIDDEN" }) { throw GitHubFailure.denied }
            throw GitHubFailure.invalid
        }
        guard let result = wrapper["data"] as? [String:Any],
              let repo = result["repository"] as? [String:Any],
              let name = repo["nameWithOwner"] as? String, name.lowercased() == config.repository.lowercased(),
              let viewer = (result["viewer"] as? [String:Any])?["login"] as? String, !viewer.isEmpty
        else { throw GitHubFailure.missing }
        guard repo["isPrivate"] as? Bool == false else { throw GitHubFailure.privateRepo }
        if let link=config.link {
            guard let extra=result["linked"] as? [String:Any],
                  let name=extra["nameWithOwner"] as? String, name.lowercased()==link.repository.lowercased(),
                  extra["pullRequest"] is [String:Any] else { throw GitHubFailure.missing }
            guard extra["isPrivate"] as? Bool == false else { throw GitHubFailure.privateRepo }
        }
        return result
    }

    public static func fingerprint(_ data:Data, config:GitHubConfig) throws -> String {
        var result = try validated(data,config:config)
        result.removeValue(forKey:"rateLimit")
        let bytes = try JSONSerialization.data(withJSONObject:result,options:.sortedKeys)
        return SHA256.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
    }

    public static func snapshot(_ data:Data, config:GitHubConfig) throws -> GitHubSnapshot {
        guard config.validationError == nil else { throw GitHubFailure.configuration }
        _ = try validated(data,config:config)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let result = try? decoder.decode(Envelope.self,from:data).data,
              let viewer=result.viewer.login, let repo=result.repository, let issues=repo.issues,
              let pulls=repo.pullRequests, let discussions=repo.discussions
        else { throw GitHubFailure.invalid }
        var partial = issues.truncated || pulls.truncated || discussions.truncated
        var threads=[GitHubThread]()

        func cleaned(_ text:String) -> String { TextTools.clean(text).short(600) }
        func commit(_ value:Revision, in owner:String, fallback:String) -> GitHubEvent {
            let destination = config.destination(value.url)?.absoluteString ?? fallback
            return GitHubEvent(id:"commit:" + owner + "/" + value.oid,action:.committed,
                               actor:value.author?.user?.login ?? "",text:cleaned(value.messageHeadline),
                               url:destination,date:value.committedDate)
        }

        func append(_ source:Subject, kind:GitHubKind, in owner:String) throws {
            guard config.destination(source.url) != nil else { throw GitHubFailure.invalid }
            let opening:GitHubAction = kind == .issue ? .opened : (kind == .discussion ? .posted : .proposed)
            var events=[GitHubEvent(id:"opened:" + source.id,action:opening,actor:source.author?.login ?? "",
                                    text:cleaned(source.bodyText),url:source.url,date:source.createdAt,authorUserID:source.author?.id)]
            func add(_ item:Item, _ fallback:GitHubAction, reviewID:String? = nil) {
                let action: GitHubAction
                var text = cleaned(item.bodyText ?? "")
                switch item.__typename {
                case "AssignedEvent":
                    action = .assigned
                    text = item.assignee?.login.map { "负责人 @" + $0 } ?? "已指定负责人"
                case "UnassignedEvent":
                    action = .unassigned
                    text = item.assignee?.login.map { "移除 @" + $0 } ?? ""
                case "ClosedEvent": action = .closed
                case "ReopenedEvent": action = .reopened
                case "MergedEvent": action = .merged
                case "PullRequestReview": action = .review
                case "IssueComment" where kind == .issue: action = GitHubAction.commentType(text)
                default: action = fallback
                }
                let url = item.url.flatMap { config.destination($0) }?.absoluteString ?? source.url
                events.append(GitHubEvent(id:item.id,action:action,actor:item.actor?.login ?? item.author?.login ?? "",
                                          text:text,url:url,date:item.createdAt,authorUserID:item.author?.id,reviewThreadID:reviewID))
            }
            if kind == .discussion {
                guard let comments=source.comments else { throw GitHubFailure.invalid }
                partial = partial || comments.truncated
                for item in comments.items {
                    add(item,.comment)
                    if let replies=item.replies {
                        partial = partial || replies.truncated
                        for sub in replies.items { add(sub,.reply) }
                    }
                }
            } else {
                guard let timeline=source.timelineItems else { throw GitHubFailure.invalid }
                partial = partial || timeline.truncated
                for item in timeline.items { add(item,.comment) }
            }
            if let reviews=source.reviewThreads {
                partial = partial || reviews.truncated
                for review in reviews.items {
                    partial = partial || review.comments.truncated
                    for item in review.comments.items { add(item,.reviewComment,reviewID:review.id) }
                }
            }
            if let commits=source.commits {
                partial = partial || commits.truncated
                events += commits.items.map { commit($0.commit,in:owner,fallback:source.url) }
            }
            let status: String
            if source.state == "MERGED" { status = "已合并" }
            else if source.state == "CLOSED" || source.closed == true { status = "已关闭" }
            else if source.isDraft == true { status = "草稿" }
            else if kind == .pull { status = "待合并" }
            else if kind == .discussion { status = "讨论中" }
            else { status = "开放" }
            var unique=Set<String>()
            let distinct = events.filter { unique.insert($0.id).inserted }
            threads.append(GitHubThread(id:source.id,kind:kind,repository:owner,number:source.number,
                                         title:cleaned(source.title),url:source.url,status:status,
                                         assignees:source.assignees?.items.compactMap(\.login) ?? [],
                                         events:distinct,modified:max(source.updatedAt,distinct.map(\.date).max() ?? source.updatedAt)))
        }

        for item in issues.items { try append(item,kind:.issue,in:repo.nameWithOwner) }
        for item in pulls.items { try append(item,kind:.pull,in:repo.nameWithOwner) }
        for item in discussions.items { try append(item,kind:.discussion,in:repo.nameWithOwner) }
        if let branch=repo.defaultBranchRef, let history=branch.target?.history, !history.items.isEmpty {
            let url="https://github.com/" + repo.nameWithOwner + "/commits"
            let events=history.items.map { commit($0,in:repo.nameWithOwner,fallback:url) }
            threads.append(GitHubThread(id:"branch:"+repo.nameWithOwner,kind:.branch,repository:repo.nameWithOwner,
                                         number:0,title:cleaned(branch.name) + " · 最近提交",url:url,status:"保留最近 20 条",
                                         assignees:[],events:events,modified:events.first?.date ?? .distantPast))
        }
        if let link=config.link {
            guard let linked=result.linked?.pullRequest, linked.number == link.number else {throw GitHubFailure.invalid}
            try append(linked,kind:.pull,in:link.repository)
        }
        guard Set(threads.map(\.id)).count == threads.count else { throw GitHubFailure.invalid }
        return GitHubSnapshot(viewer:viewer,threads:threads,partial:partial)
    }
}
