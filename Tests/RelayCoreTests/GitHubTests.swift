import Foundation
import Testing
@testable import RelayCore

private let repo=GitHubConfig(repository:"example/Notebook",enabled:true)
private let link="https://github.com/example/Notebook/issues/42"
private let start=Date(timeIntervalSince1970:1748000000)

private func message(_ id:String,by actor:String="sam",_ offset:Double=15,_ action:GitHubAction = .comment) -> GitHubEvent {
    GitHubEvent(id:id,action:action,actor:actor,text:"Hello \(id)",url:link,date:start.addingTimeInterval(offset))
}
private func subject(_ events:[GitHubEvent],id:String="thread")->GitHubThread {
    GitHubThread(id:id,kind:.issue,repository:repo.repository,number:42,title:"Readme",url:link,status:"开放",
                 assignees:["pat"],events:events,modified:events.map(\.date).max() ?? start)
}
private func page(_ events:[GitHubEvent],_ user:String="owner")->GitHubSnapshot {
    GitHubSnapshot(viewer:user,threads:[subject(events)])
}

@Test func githubReadOnlyTargetsAndTypedVariables() throws {
    let cfg=GitHubConfig(repository:" https://github.com/example/Notebook/ ",
                         linkedPull:"https://github.com/other/Docs/pull/17",enabled:true).normalized
    #expect(cfg==GitHubConfig(repository:repo.repository,linkedPull:cfg.linkedPull,enabled:true))
    #expect(cfg.isUsable)
    #expect(cfg.destination(link+"#issuecomment-8") != nil)
    #expect(cfg.destination(cfg.linkedPull+"#pullrequestreview-5") != nil)
    for bad in ["https://github.com/other/Docs/pull/18", "https://github.com/other/Docs",link+"?skip=true",
                "http://github.com/example/Notebook","https://github.com.evil.invalid/example/Notebook",
                "file:///tmp/test","https://github.com/example/Notebook/../../other","javascript:alert(4)",
                "https://github.com/example/Notebook/issues/%32","https://github.com/example/Notebook/settings"] {
        #expect(cfg.destination(bad)==nil)
    }
    for slug in ["../repo","owner/a/b","owner/..","-f/key","owner/repo\n--help","a/z?query","example/项目"] {
        #expect(!GitHubConfig.validRepository(slug))
    }
    for query in [GitHubQueries.stamp,GitHubQueries.details] {
        let data=try GitHubQueries.request(query,config:cfg)
        let json=try #require(JSONSerialization.jsonObject(with:data) as? [String:Any])
        let variables=try #require(json["variables"] as? [String:Any])
        #expect(variables["number"] as? Int==17)
        #expect(variables["owner"] as? String=="example")
        #expect(!query.contains("mutation"))
        #expect(!query.contains(repo.repository))
    }
}

@Test func githubFirstImportOfflineCatchupIdentityAndReadState() {
    var box=GitHubInbox(config:repo)
    let past=message("one",by:"sam",-400)
    #expect(box.merge(page([past]),at:start).isEmpty)
    #expect(box.unread.isEmpty)
    let later=[past,message("two"),message("three",by:"OWNER"),message("four"),message("prior",by:"sam",-1000)]
    let notices=box.merge(page(later),at:start.addingTimeInterval(86400))
    #expect(Set(notices.map(\.event.id))==["two","four"])
    #expect(box.unreadCount(subject(later))==2)
    #expect(box.merge(page(later.reversed()),at:.now).isEmpty)
    box.markRead(subject([message("two")]))
    #expect(box.unread==["four"])
    box.markAllRead()
    #expect(box.merge(page(later),at:.now).isEmpty)
    #expect(box.unread.isEmpty)
    #expect(box.merge(page(later+[message("different")],"someone"),at:.now).isEmpty)
    #expect(box.unread.isEmpty)
    #expect(box.viewer=="someone")
    #expect(subject(later).matches("pat #42 Hello"))
}

@Test func githubCrossPostedCommitIsOneNotificationAndOldAuthorDateIsOK() {
    var box=GitHubInbox(config:repo)
    box.merge(page([]),at:start)
    let commit=message("abc",by:"author",-7200,.committed)
    let notices=box.merge(GitHubSnapshot(viewer:"owner",threads:[subject([commit]),subject([commit],id:"other")]),at:.now)
    #expect(notices.count==1)
    #expect(box.unread==["abc"])
    #expect(box.merge(page([commit]),at:.now).isEmpty)
    box.merge(page([]),at:.now)
    #expect(box.merge(page([commit]),at:.now).isEmpty)
}

@Test func githubServerIntervalRetryAndBackoff() throws {
    let hint=try GitHubResponse(output:Data("HTTP/2 304 Not Modified\r\nX-Poll-Interval: 149\r\n\r\n".utf8))
    #expect(hint.interval==149)
    try hint.validate()
    let limited=try GitHubResponse(output:Data("HTTP/2.0 429 Too Many Requests\nretry-after: 500\nx-poll-interval: 20\n\n{}".utf8))
    #expect(limited.interval==60)
    let retry=start.addingTimeInterval(501)
    #expect(throws:GitHubFailure.limited(retry)) {try limited.validate(now:start)}
    var timing=GitHubTiming()
    timing.serverInterval=hint.interval
    timing.schedule(at:start,problem:nil)
    #expect(timing.nextCheck==start.addingTimeInterval(149))
    timing.schedule(at:start,problem:.limited(retry))
    #expect(timing.nextCheck==retry)
    for _ in 0..<10 {timing.schedule(at:start,problem:.unavailable)}
    #expect(timing.nextCheck==start.addingTimeInterval(900))
    #expect(timing.lastSuccess==start)
    timing.schedule(at:retry,problem:nil)
    #expect(timing.failures==0)
    #expect(timing.lastSuccess==retry)
    #expect(throws:GitHubFailure.unavailable) {try GitHubResponse(output:Data())}
}

@Test func githubPersistenceConflictAndRestartAreIsolated() throws {
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent("RelayInbox-"+UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:dir)}
    let file=GitHubFile(directory:dir)
    #expect(try file.load().original==nil)
    var box=GitHubInbox(config:repo)
    var schedule=GitHubTiming()
    schedule.schedule(at:start,problem:nil)
    box.merge(page([]),at:start)
    let data=try file.save(box,timing:schedule,expecting:nil)
    box.merge(page([message("one")]),at:.now)
    let updated=try file.save(box,timing:schedule,expecting:data)
    #expect(throws:GitHubFailure.conflict) {try file.save(box,timing:schedule,expecting:data)}
    var loaded=try file.load()
    #expect(loaded.inbox==box && loaded.original==updated)
    #expect(loaded.timing==schedule)
    #expect(loaded.inbox.merge(page([message("one")]),at:.now).isEmpty)
    #expect(loaded.inbox.unread==["one"])
    for url in [file.url,file.clockURL] {
        let mode=try FileManager.default.attributesOfItem(atPath:url.path)[.posixPermissions] as? NSNumber
        #expect(mode?.intValue==0o600)
    }
    #expect(!FileManager.default.fileExists(atPath:dir.appendingPathComponent("workspace.json").path))
    try Data("corrupt".utf8).write(to:file.url)
    #expect(throws:GitHubFailure.stateFile) {try file.load()}
    #expect(try String(contentsOf:file.url,encoding:.utf8)=="corrupt")
}

@Test func githubAssignmentAndVolunteerAreDifferentFromGeneralComments() {
    for value in ["我来做这一项","我想认领这个","/claim","I'd like to work on this","I can take this one"] {
        #expect(GitHubAction.commentType(value) == .volunteer)
    }
    for value in ["这条有人认领了？","Thanks","我不认领","someone said I'll take this"] {
        #expect(GitHubAction.commentType(value) == .comment)
    }
}

private let response = #"""
{
 "data": {
  "viewer":{"login":"owner"},"rateLimit":{"remaining":4000},
  "repository":{"nameWithOwner":"example/Notebook","isPrivate":false,
   "issues":{"totalCount":1,"nodes":[{
    "id":"i","number":42,"title":"Task","state":"OPEN","url":"https://github.com/example/Notebook/issues/42",
    "createdAt":"2026-02-10T13:20:01Z","updatedAt":"2026-02-10T13:29:00Z","author":{"login":"owner"},"bodyText":"Intro",
    "assignees":{"nodes":[{"login":"lee"}]},"timelineItems":{"pageInfo":{"hasPreviousPage":true},"nodes":[
      {"id":"v","__typename":"IssueComment","createdAt":"2026-02-10T13:21:01Z","author":{"login":"lee"},"bodyText":"我来做这个","url":"https://github.com/example/Notebook/issues/42#issuecomment-1"},
      {"id":"a","__typename":"AssignedEvent","createdAt":"2026-02-10T13:22:01Z","actor":{"login":"alex"},"assignee":{"login":"lee"}},
      {"id":"c","__typename":"IssueComment","createdAt":"2026-02-10T13:23:01Z","author":{"login":"lee"},"bodyText":"好了","url":"https://example.org/link"}
    ]}
   }]},
   "pullRequests":{"totalCount":1,"nodes":[{
    "id":"p","number":43,"title":"Fix","state":"MERGED","url":"https://github.com/example/Notebook/pull/43",
    "createdAt":"2026-02-10T13:30:01Z","updatedAt":"2026-02-10T13:40:00Z","author":{"login":"lee"},"bodyText":"Fixed",
    "timelineItems":{"nodes":[
        {"id":"r","__typename":"PullRequestReview","createdAt":"2026-02-10T13:31:01Z","author":{"login":"alex"},"bodyText":"Approved"},
        {"id":"m","__typename":"MergedEvent","createdAt":"2026-02-10T13:39:01Z","actor":{"login":"alex"}}
    ]},
    "reviewThreads":{"nodes":[{"comments":{"nodes":[{"id":"l","createdAt":"2026-02-10T13:35:01Z","author":{"login":"alex"},"bodyText":"Line 2"}]}}]},
    "commits":{"nodes":[{"commit":{"oid":"1234567890123456789012345678901234567890","url":"https://github.com/example/Notebook/commit/1234567890123456789012345678901234567890","committedDate":"2026-02-10T13:33:01Z","messageHeadline":"Revised","author":{"user":{"login":"lee"}}}}]}
   }]},
   "discussions":{"nodes":[{
     "id":"d","number":44,"title":"Ideas","closed":false,"url":"https://github.com/example/Notebook/discussions/44",
     "createdAt":"2026-02-10T13:41:01Z","updatedAt":"2026-02-10T13:45:00Z","author":{"login":"alex"},"bodyText":"Ideas?",
     "comments":{"nodes":[{"id":"dis","createdAt":"2026-02-10T13:42:01Z","bodyText":"Good","author":{"login":"lee"},
      "replies":{"nodes":[{"id":"reply","createdAt":"2026-02-10T13:43:01Z","bodyText":"Thanks","author":{"login":"alex"}}]}}]}
   }]}
  }
 }
}
"""#

@Test func githubIssuePullAndDiscussionGraphQLDecoding() throws {
    let snapshot=try GitHubDecoding.snapshot(Data(response.utf8),config:repo)
    #expect(snapshot.partial)
    #expect(snapshot.threads.count==3)
    let task=try #require(snapshot.threads.first)
    #expect(task.assignees==["lee"])
    #expect(task.events.map(\.action)==[.comment,.assigned,.volunteer,.opened])
    #expect(task.events[0].url==link)
    #expect(task.events[1].text.contains("@lee"))
    #expect(task.events[2].url==link+"#issuecomment-1")
    #expect(snapshot.threads[1].events.map(\.action)==[.merged,.reviewComment,.committed,.review,.proposed])
    #expect(snapshot.threads[2].events.map(\.action)==[.reply,.comment,.posted])
    var box=GitHubInbox(config:repo)
    box.merge(GitHubSnapshot(viewer:snapshot.viewer,threads:[]),at:start)
    #expect(box.merge(snapshot,at:.now).count==11)
    #expect(box.merge(snapshot,at:.now).isEmpty)
}

@Test func githubPrivateOrIncompleteResponseCannotReplaceTheInbox() throws {
    let source=Data(response.utf8)
    let a=try GitHubDecoding.fingerprint(source,config:repo)
    let b=try GitHubDecoding.fingerprint(Data(response.replacingOccurrences(of:"4000",with:"3999").utf8),config:repo)
    #expect(a==b)
    let hidden=Data(response.replacingOccurrences(of:"\"isPrivate\":false",with:"\"isPrivate\":true").utf8)
    #expect(throws:GitHubFailure.privateRepo) {try GitHubDecoding.snapshot(hidden,config:repo)}
    #expect(throws:GitHubFailure.invalid) {try GitHubDecoding.snapshot(Data("null".utf8),config:repo)}
    let different=GitHubConfig(repository:"other/Notebook",enabled:true)
    #expect(throws:GitHubFailure.missing) {try GitHubDecoding.snapshot(source,config:different)}
}
