import Foundation

/// Transport is injected so tests can run every write path without connecting to GitHub.
protocol GitHubGraphQL:Sendable {
    func send(_ envelope:Data) async throws -> Data
}

private struct LocalGitHubSession:GitHubGraphQL {
    func send(_ envelope:Data) async throws -> Data {
        let response=try await GitHubCLI.request(["graphql","--input","-"],input:envelope)
        if response.code != 200 {try response.validate()}
        return response.data
    }
}

private struct NodeID:Decodable { let id:String }
private struct Rows<T:Decodable>:Decodable { let nodes:[T] }
private struct Person:Decodable { let id:String?; let login:String }
private struct Repository:Decodable { let nameWithOwner:String; let isPrivate:Bool }
private struct Group:Decodable { let id:String; let repository:Repository? }
private struct ReviewThread:Decodable { let id:String; let viewerCanReply:Bool; let comments:Rows<NodeID> }
private struct Pending:Decodable { let totalCount:Int }
private struct Subject:Decodable {
    let __typename:String
    let id:String
    let url:String
    let number:Int
    let title:String
    let repository:Repository
    let locked:Bool
    let state:String?
    let viewerCanAssign:Bool?
    let assignees:Rows<Person>?
    let reviews:Pending?
    let reviewThreads:Rows<ReviewThread>?
}
private struct Original:Decodable {
    let __typename:String
    let id:String
    let author:Person?
    let issue:NodeID?
    let linkedPull:NodeID?
    let pullRequest:NodeID?
    let discussion:Group?
    let replyTo:NodeID?
}
private struct CheckResponse:Decodable {
    let viewer:Person
    let target:Subject?
    let original:Original?
    let person:Person?
}
private struct Comment:Decodable {
    let id:String
    let url:String
    let body:String
    let bodyText:String
    let createdAt:Date
    let author:Person
    let discussion:NodeID?
    let replyTo:NodeID?
    let pullRequest:NodeID?
    let state:String?
}
private struct PostResult:Decodable {
    struct Edge:Decodable { let node:Comment }
    struct Assigned:Decodable { let id:String; let url:String; let assignees:Rows<Person> }
    let clientMutationId:String
    let commentEdge:Edge?
    let comment:Comment?
    let assignable:Assigned?
    let subject:NodeID?
}
private struct PostResponse:Decodable { let result:PostResult? }
private struct Envelope<T:Decodable>:Decodable {
    struct Problem:Decodable { let type:String? }
    let data:T?
    let errors:[Problem]?
}

struct GitHubPostCheck {
    var userID:String?
    var parentID:String?
    var reviewID:String?
    var existing:[String]=[]
    var alreadyAssigned=false

    fileprivate init(_ response:CheckResponse, _ draft:GitHubSubmission) throws {
        guard response.viewer.login.lowercased()==draft.viewer.lowercased() else {throw GitHubWriteError.account}
        guard let node=response.target else {throw GitHubWriteError.gone}
        let destination=draft.thread
        let expected:[GitHubKind:String]=[.issue:"Issue",.pull:"PullRequest",.discussion:"Discussion"]
        guard node.__typename==expected[destination.kind],node.id==destination.id,node.number==destination.number,
              !node.repository.isPrivate,node.repository.nameWithOwner.lowercased()==destination.repository.lowercased(),
              node.url.lowercased()==destination.url.lowercased(),TextTools.clean(node.title).short(600)==destination.title
        else {throw GitHubWriteError.changed}
        if let event=draft.event {
            guard let original=response.original,original.id==event.id,
                  (original.author?.login ?? "").lowercased()==event.actor.lowercased(),
                  event.authorUserID == nil || original.author?.id==event.authorUserID else {throw GitHubWriteError.changed}
            switch (draft.source.kind,event.action) {
            case (.discussion,.comment),(.discussion,.reply):
                guard original.__typename=="DiscussionComment",original.discussion?.id==draft.source.id,
                      original.discussion?.repository?.isPrivate == false,
                      original.discussion?.repository?.nameWithOwner.lowercased()==draft.source.repository.lowercased()
                else {throw GitHubWriteError.changed}
                // GitHub Discussions have only one reply level. Mention the selected author in the body.
                parentID=original.replyTo?.id ?? original.id
            case (.pull,.reviewComment):
                guard original.__typename=="PullRequestReviewComment",original.pullRequest?.id==destination.id,
                      let thread=node.reviewThreads?.nodes.first(where:{$0.id==event.reviewThreadID}),
                      thread.comments.nodes.contains(where:{$0.id==event.id}) else {throw GitHubWriteError.changed}
                guard thread.viewerCanReply else {throw GitHubWriteError.permission}
                guard node.reviews?.totalCount==0 else {throw GitHubWriteError.pendingReview}
                reviewID=thread.id
            case (.pull,.review):
                guard original.__typename=="PullRequestReview",original.pullRequest?.id==destination.id else {throw GitHubWriteError.changed}
            case (.issue,.comment),(.issue,.volunteer),(.pull,.comment):
                guard original.__typename=="IssueComment",
                      (original.linkedPull?.id ?? original.issue?.id)==draft.source.id else {throw GitHubWriteError.changed}
            default:throw GitHubWriteError.changed
            }
        }
        if let login=draft.assignee {
            guard node.state=="OPEN" else {throw GitHubWriteError.locked}
            guard node.viewerCanAssign == true,let users=node.assignees?.nodes else {throw GitHubWriteError.permission}
            guard let person=response.person,let id=person.id,!id.isEmpty,
                  person.login.lowercased()==login.lowercased() else {throw GitHubWriteError.login}
            if let event=draft.event, event.authorUserID != id {throw GitHubWriteError.changed}
            existing=users.map(\.login)
            userID=id
            alreadyAssigned=users.contains(where:{$0.id==id})
            if !alreadyAssigned && users.count>=10 {throw GitHubWriteError.full}
        } else if node.locked {throw GitHubWriteError.locked}
    }
}

/// Exactly one write follows a successful read. No automatic retries, even on a lost response.
public struct GitHubWriter:GitHubPosting {
    private let session:any GitHubGraphQL
    public init() {session=LocalGitHubSession()}
    init(session:any GitHubGraphQL) {self.session=session}

    private func execute<T:Decodable>(_ input:Data, as:T.Type, write:Bool) async throws -> T {
        let fallback:GitHubWriteError=write ? .uncertain : .failedRead
        let data:Data
        do {data=try await session.send(input)}
        catch GitHubFailure.denied {throw GitHubWriteError.permission}
        catch GitHubFailure.account {throw GitHubWriteError.account}
        catch GitHubFailure.limited(let date) {throw GitHubWriteError.rateLimited(date)}
        catch GitHubFailure.missing {throw GitHubWriteError.gone}
        catch {throw fallback}
        let decoder=JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let page=try? decoder.decode(Envelope<T>.self,from:data) else {throw fallback}
        if let problem=page.errors?.first {
            switch problem.type {
            case "FORBIDDEN","UNAUTHORIZED":throw GitHubWriteError.permission
            case "NOT_FOUND":throw GitHubWriteError.gone
            case "UNPROCESSABLE","VALIDATION_FAILED","BAD_USER_INPUT":throw GitHubWriteError.rejected
            default:throw fallback
            }
        }
        guard let value=page.data else {throw fallback}
        return value
    }

    func preflight(_ draft:GitHubSubmission) async throws -> GitHubPostCheck {
        let page=try await execute(GitHubPostQueries.checkRequest(draft),as:CheckResponse.self,write:false)
        return try GitHubPostCheck(page,draft)
    }

    public func perform(_ draft:GitHubSubmission) async throws -> GitHubReceipt {
        try Task.checkCancellation()
        let verified=try await preflight(draft)
        let thread=draft.thread
        if verified.alreadyAssigned {
            return GitHubReceipt(threadID:thread.id,url:thread.url,assignees:verified.existing,alreadyAssigned:true)
        }
        let envelope=try GitHubPostQueries.mutation(draft,checked:verified)
        try Task.checkCancellation()
        let response=try await execute(envelope,as:PostResponse.self,write:true)
        guard let result=response.result,result.clientMutationId==draft.id.uuidString else {throw GitHubWriteError.uncertain}
        if let username=draft.assignee {
            guard let issue=result.assignable,issue.id==thread.id,issue.url.lowercased()==thread.url.lowercased() else {
                throw GitHubWriteError.uncertain
            }
            guard issue.assignees.nodes.contains(where:{$0.id==verified.userID && $0.login.lowercased()==username.lowercased()}) else {
                throw GitHubWriteError.notAssigned
            }
            return GitHubReceipt(threadID:thread.id,url:issue.url,assignees:issue.assignees.nodes.map(\.login))
        }
        let comment:Comment
        let action:GitHubAction
        if verified.reviewID != nil {
            guard let returned=result.comment, returned.pullRequest?.id==thread.id,returned.state=="SUBMITTED" else {
                throw GitHubWriteError.uncertain
            }
            comment=returned
            action = .reviewComment
        } else if thread.kind == .discussion {
            guard let returned=result.comment,returned.discussion?.id==thread.id,returned.replyTo?.id==verified.parentID else {
                throw GitHubWriteError.uncertain
            }
            comment=returned
            action=verified.parentID == nil ? .comment : .reply
        } else {
            guard let returned=result.commentEdge?.node, result.subject?.id==thread.id else {throw GitHubWriteError.uncertain}
            comment=returned
            action = .comment
        }
        guard comment.author.login.lowercased()==draft.viewer.lowercased(),!comment.id.isEmpty,
              comment.body.replacingOccurrences(of:"\r\n",with:"\n").trim==draft.body.trim else {throw GitHubWriteError.uncertain}
        let url=draft.config.destination(comment.url) != nil &&
            comment.url.lowercased().hasPrefix(thread.url.lowercased()+"#") ? comment.url : thread.url
        let event=GitHubEvent(id:comment.id,action:action,actor:comment.author.login,
            text:TextTools.clean(comment.bodyText).short(600),url:url,date:comment.createdAt,
            authorUserID:comment.author.id,reviewThreadID:verified.reviewID)
        return GitHubReceipt(threadID:thread.id,url:url,event:event)
    }
}
