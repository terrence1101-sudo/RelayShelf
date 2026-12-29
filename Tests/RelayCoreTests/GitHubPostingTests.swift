import Foundation
import Testing
@testable import RelayCore

private let config=GitHubConfig(repository:"sample/tools",linkedPull:"https://github.com/demo/catalog/pull/92",enabled:true)
private let postID=UUID(uuidString:"EDFE2673-7380-49CD-A471-A6FBB1C448A2")!
private let root="https://github.com/sample/tools"
private let instant=Date(timeIntervalSince1970:1750000000)

private actor Session:GitHubGraphQL {
    private(set) var calls=[Data]()
    let returns:[Data]
    init(_ returns:[Data]) {self.returns=returns}
    func send(_ input:Data) async throws -> Data {
        calls.append(input)
        guard calls.count<=returns.count else {throw GitHubFailure.unavailable}
        return returns[calls.count-1]
    }
}

private func json(_ input:Any) throws -> Data {try JSONSerialization.data(withJSONObject:input)}
private func request(_ kind:GitHubKind = .issue,_ action:GitHubAction? = .volunteer,
                     op:GitHubSubmission.Operation = .reply("可以，请提交一个 PR。"),
                     linked:Bool=false, userID:String?="user-8",source:GitHubThread?=nil)->GitHubSubmission {
    let name=linked ? "demo/catalog":"sample/tools"
    let path=kind == .issue ? "issues" : kind == .discussion ? "discussions":"pull"
    let url=linked ? config.linkedPull : root+"/\(path)/7"
    let event=action.map { value in
        GitHubEvent(id:"c1",action:value,actor:"river",text:"我来做",url:url+"#issuecomment-77",date:instant,
                    authorUserID:userID,reviewThreadID:value == .reviewComment ? "thread-1":nil)
    }
    let target=GitHubThread(id:kind.rawValue,kind:kind,repository:name,number:linked ? 92:7,title:"Feature",url:url,
                            status:"开放",assignees:["sam"],events:event.map{[$0]} ?? [],modified:instant)
    return GitHubSubmission(config:config,viewer:"editor",thread:target,source:source,event:source?.events.first ?? event,
                            operation:op,id:postID)
}

private func check(_ draft:GitHubSubmission,viewer:String="editor",permitted:Bool=true,
                   privateRepo:Bool=false,pending:Int=0,already:Bool=false,
                   wrongSource:Bool=false,candidate:String="user-8",locked:Bool=false,closed:Bool=false) throws -> Data {
    let thread=draft.thread
    let tag=thread.kind == .issue ? "Issue" : thread.kind == .discussion ? "Discussion" : "PullRequest"
    let repo:[String:Any]=["nameWithOwner":thread.repository,"isPrivate":privateRepo]
    let person=["id":candidate,"login":"river"]
    var people=[["id":"user-6","login":"sam"]]
    if already {people.append(person)}
    let line:[String:Any]=["id":"thread-1","viewerCanReply":permitted,"comments":["nodes":[["id":"c1"]]]]
    let dest:[String:Any]=["__typename":tag,"id":thread.id,"number":thread.number,"title":thread.title,"url":thread.url,
                           "locked":locked,"viewerCanAssign":permitted,"state":closed ? "CLOSED":"OPEN",
                           "repository":repo,"assignees":["nodes":people],
                           "reviews":["totalCount":pending],"reviewThreads":["nodes":[line]]]
    var data:[String:Any]=["viewer":["login":viewer],"target":dest,"person":person]
    if let item=draft.event {
        var origin:[String:Any]=["id":item.id,"author":["login":item.actor,"id":"user-8"]]
        let source=wrongSource ? "different":draft.source.id
        if draft.source.kind == .discussion {
            origin["__typename"]="DiscussionComment"
            origin["discussion"]=["id":source,"repository":repo]
            if item.action == .reply {origin["replyTo"]=["id":"root-id"]}
        } else if item.action == .reviewComment || item.action == .review {
            origin["__typename"]=item.action == .reviewComment ? "PullRequestReviewComment":"PullRequestReview"
            origin["pullRequest"]=["id":source]
        } else {
            origin["__typename"]="IssueComment"
            origin[thread.kind == .pull ? "linkedPull":"issue"]=["id":source]
        }
        data["original"]=origin
    }
    return try json(["data":data])
}

private func receipt(_ draft:GitHubSubmission,match:Bool=true,pending:Bool=false) throws -> Data {
    let thread=draft.thread
    var payload:[String:Any]=["clientMutationId":postID.uuidString]
    if draft.assignee != nil {
        var users=[["login":"sam","id":"user-6"]]
        if match {users.append(["login":"river","id":"user-8"])}
        payload["assignable"]=["id":thread.id,"url":thread.url,"assignees":["nodes":users]]
    } else {
        var event:[String:Any]=["id":"created","body":draft.body,"bodyText":"回执",
                                "url":thread.url+"#issuecomment-123","createdAt":"2026-01-01T00:00:00Z",
                                "author":["login":match ? "editor":"other","id":"editor-1"]]
        if thread.kind == .discussion {
            event["discussion"]=["id":thread.id]
            if let parent=draft.event {event["replyTo"]=["id":parent.action == .reply ? "root-id":parent.id]}
            payload["comment"]=event
        } else if draft.event?.action == .reviewComment {
            event["pullRequest"]=["id":thread.id]
            event["state"]=pending ? "PENDING":"SUBMITTED"
            payload["comment"]=event
        } else {
            payload["subject"]=["id":thread.id]
            payload["commentEdge"]=["node":event]
        }
    }
    return try json(["data":["result":payload]])
}

private func verified(_ draft:GitHubSubmission, name:String) async throws -> (GitHubReceipt,[String:Any]) {
    let session=Session(try [check(draft),receipt(draft)])
    let result=try await GitHubWriter(session:session).perform(draft)
    let calls=await session.calls
    try #require(calls.count==2)
    #expect(!String(decoding:calls[0],as:UTF8.self).contains("可以，请提交一个 PR。"))
    let outbound=try #require(JSONSerialization.jsonObject(with:calls[1]) as? [String:Any])
    #expect((outbound["query"] as? String)?.contains(name)==true)
    let variables=try #require(outbound["variables"] as? [String:Any])
    let params=try #require(variables["input"] as? [String:Any])
    #expect(params["clientMutationId"] as? String == postID.uuidString)
    return (result,params)
}

@Test func postOnlyApprovedBodyToIssueOrPullIncludingLinkedPR() async throws {
    let cases:[(GitHubKind,GitHubAction?,Bool)]=[
        (.issue,.volunteer,false),(.issue,nil,false),(.pull,.comment,true),(.pull,.review,false)]
    for (kind,action,linked) in cases {
        let draft=request(kind,action,op:.reply("原样保留 $HOME\n\n\"quote\" \\ test\n下一行"),linked:linked)
        let (result,input)=try await verified(draft,name:"addComment")
        #expect(input["subjectId"] as? String == draft.thread.id)
        #expect(input["body"] as? String == draft.body)
        #expect(draft.body.contains("$HOME"))
        #expect(draft.body.contains("@river") == (action != nil))
        #expect(result.event?.actor=="editor" && result.event?.id=="created")
        #expect(result.url==draft.thread.url+"#issuecomment-123")
    }
}
@Test func discussionRootNestedAndTopLevelRemainInCorrectConversation() async throws {
    for action:GitHubAction? in [nil,.comment,.reply] {
        let draft=request(.discussion,action)
        let (result,input)=try await verified(draft,name:"addDiscussionComment")
        #expect(input["discussionId"] as? String == "discussion")
        #expect(input["replyToId"] as? String == (action == .reply ? "root-id":draft.event?.id))
        #expect(result.event?.action == (action == nil ? .comment:.reply))
    }
}
@Test func inlineReviewTargetsExactThreadAndAvoidsUnsubmittedReviews() async throws {
    let draft=request(.pull,.reviewComment)
    let (result,input)=try await verified(draft,name:"addPullRequestReviewThreadReply")
    #expect(input["pullRequestReviewThreadId"] as? String=="thread-1")
    #expect(result.event?.reviewThreadID=="thread-1")
    let session=Session([try check(draft,pending:1)])
    await #expect(throws:GitHubWriteError.pendingReview) {try await GitHubWriter(session:session).perform(draft)}
    #expect(await session.calls.count==1)
    let unexpected=Session(try [check(draft),receipt(draft,pending:true)])
    await #expect(throws:GitHubWriteError.uncertain) {try await GitHubWriter(session:unexpected).perform(draft)}
}
@Test func assignOnlyAddsOneVerifiedUserAndPreservesExistingPeople() async throws {
    let claim=request(op:.assign("@river"))
    let discussion=request(.discussion,.reply)
    for draft in [claim,request(.issue,nil,op:.assign("river")),request(.issue,nil,op:.assign("river"),source:discussion.thread)] {
        let (result,input)=try await verified(draft,name:"addAssigneesToAssignable")
        #expect(input["assigneeIds"] as? [String] == ["user-8"])
        #expect(input["assignableId"] as? String == "issue")
        #expect(input["body"]==nil)
        #expect(result.assignees==["sam","river"])
        #expect(!result.alreadyAssigned)
    }
    let skipped=Session([try check(claim,already:true)])
    let result=try await GitHubWriter(session:skipped).perform(claim)
    #expect(result.alreadyAssigned)
    #expect(await skipped.calls.count==1)
    let ignored=Session(try [check(claim),receipt(claim,match:false)])
    await #expect(throws:GitHubWriteError.notAssigned) {try await GitHubWriter(session:ignored).perform(claim)}
}
@Test func noWriteIfAccountSourcePersonOrPermissionsDrift() async throws {
    let draft=request(op:.assign("river"))
    let cases:[(Data,GitHubWriteError)]=try [
        (check(draft,viewer:"other"),.account),(check(draft,permitted:false),.permission),
        (check(draft,privateRepo:true),.changed),(check(draft,wrongSource:true),.changed),
        (check(draft,candidate:"renamed-user"),.changed),(check(draft,closed:true),.locked)
    ]
    for (read,expected) in cases {
        let client=Session([read])
        await #expect(throws:expected) {try await GitHubWriter(session:client).perform(draft)}
        #expect(await client.calls.count==1)
    }
    let comment=request()
    let locked=Session([try check(comment,locked:true)])
    await #expect(throws:GitHubWriteError.locked) {try await GitHubWriter(session:locked).perform(comment)}
}
@Test func invalidInputDoesNotEvenContactGitHub() async throws {
    let client=Session([])
    for draft in [request(op:.reply("\n  ")),request(op:.reply(String(repeating:"x",count:65537))),
                  request(.branch,nil),request(.pull,.comment,op:.assign("river"),linked:true),
                  request(op:.assign("someone-else")),request(op:.assign("river"),userID:nil),
                  request(.issue,nil,op:.assign("a/b")),request(.issue,.committed)] {
        await #expect(throws:GitHubWriteError.self) {try await GitHubWriter(session:client).perform(draft)}
    }
    #expect(await client.calls.isEmpty)
}
@Test func ambiguousOrDeniedPostsNeverRetryAutomatically() async throws {
    let draft=request()
    let read=try check(draft)
    let missing=Session([])
    await #expect(throws:GitHubWriteError.failedRead) {try await GitHubWriter(session:missing).perform(draft)}
    for responses in [[read],[read,try receipt(draft,match:false)],[read,Data("oops".utf8)]] {
        let client=Session(responses)
        await #expect(throws:GitHubWriteError.uncertain) {try await GitHubWriter(session:client).perform(draft)}
        #expect(await client.calls.count==2)
    }
    let denied=Session([read,Data(#"{"errors":[{"type":"FORBIDDEN"}]}"#.utf8)])
    await #expect(throws:GitHubWriteError.permission) {try await GitHubWriter(session:denied).perform(draft)}
    #expect(await denied.calls.count==2)
}
@Test func ackAppearsImmediatelyWithoutChangingOtherUnreadMarkers() async throws {
    let draft=request()
    var box=GitHubInbox(config:config)
    box.merge(GitHubSnapshot(viewer:draft.viewer,threads:[]),at:instant.addingTimeInterval(-30))
    box.merge(GitHubSnapshot(viewer:draft.viewer,threads:[draft.thread]),at:instant)
    let (response,_)=try await verified(draft,name:"addComment")
    box.record(response)
    box.record(response)
    #expect(box.unread==["c1"])
    #expect(box.threads.first?.events.count==2)
    #expect(box.threads.first?.candidates.map(\.actor)==["river","editor"])
    #expect(box.merge(GitHubSnapshot(viewer:draft.viewer,threads:box.threads),at:.now).isEmpty)
    #expect(box.unread==["c1"])
}

@Test func oldInboxPreservesReadStateAndCannotGuessAnIdentity() throws {
    let draft=request()
    var inbox=GitHubInbox(config:config)
    inbox.merge(GitHubSnapshot(viewer:draft.viewer,threads:[]),at:instant.addingTimeInterval(-30))
    inbox.merge(GitHubSnapshot(viewer:draft.viewer,threads:[draft.thread]),at:instant)
    let old=try JSONEncoder().encode(inbox)
    var object=try #require(JSONSerialization.jsonObject(with:old) as? [String:Any])
    var threads=try #require(object["threads"] as? [[String:Any]])
    var events=try #require(threads[0]["events"] as? [[String:Any]])
    events[0].removeValue(forKey:"authorUserID")
    threads[0]["events"]=events
    object["threads"]=threads
    var restored=try JSONDecoder().decode(GitHubInbox.self,from:json(object))
    #expect(restored.unread==["c1"])
    #expect(restored.threads[0].candidates.isEmpty)
    #expect(restored.merge(GitHubSnapshot(viewer:draft.viewer,threads:[draft.thread]),at:.now).isEmpty)
    #expect(restored.threads[0].candidates.map(\.actor)==["river"])
    #expect(restored.unread==["c1"])
}
