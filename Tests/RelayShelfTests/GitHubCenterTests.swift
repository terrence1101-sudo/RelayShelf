import Foundation
import Testing
import RelayCore
@testable import RelayShelf

private let address="https://github.com/example/Notebook/issues/2"
private let connection=GitHubConfig(repository:"example/Notebook",enabled:true)

private func response(_ count:Int) -> GitHubSnapshot {
    let rows=(0..<count).map { i in
        GitHubEvent(id:"msg-\(i)",action:i==0 ? .opened : .comment,actor:"river",text:"Test \(i)",url:address,
                    date:Date(timeIntervalSince1970:1710000000+Double(i)))
    }
    let thread=GitHubThread(id:"task",kind:.issue,repository:connection.repository,number:2,title:"Example",
                       url:address,status:"开放",assignees:[],events:rows,modified:rows.last?.date ?? .distantPast)
    return GitHubSnapshot(viewer:"editor",threads:[thread])
}

private actor StubReader:GitHubReading {
    private(set) var requests=0
    private(set) var cancelled=false
    let snapshot:GitHubSnapshot?
    let delay:Bool
    init(_ snapshot:GitHubSnapshot?, delay:Bool=false) {self.snapshot=snapshot;self.delay=delay}
    func check(config:GitHubConfig, previous:GitHubTiming, force:Bool) async -> GitHubFetch {
        requests += 1
        if delay {
            do {try await Task.sleep(for:.seconds(30))} catch {cancelled=true}
        }
        var next=previous
        next.serverInterval=93
        let error:GitHubFailure?=snapshot == nil ? .unavailable : nil
        next.schedule(at:.now,problem:error)
        return GitHubFetch(page:snapshot,timing:next,failure:error)
    }
}

@MainActor private final class StubAlerts:GitHubAlerting {
    var onOpen:((String)->Void)?
    var sent=[String]()
    var permissionRequests=0
    var badge=0
    var allow=true
    func prepare(request:Bool) async -> AlertAccess {
        if request {permissionRequests+=1}
        return allow ? .granted : .blocked
    }
    func count(_ unread:Int) {badge=unread}
    func deliver(title:String, body:String, target:String, identifier:String) async -> Bool {
        if allow {sent.append(identifier)}
        return allow
    }
}

private struct SandboxInbox {
    let dir:URL
    let file:GitHubFile
    init(seed:Bool=true,alerts:Bool=true) throws {
        dir=FileManager.default.temporaryDirectory.appendingPathComponent("RelayController-"+UUID().uuidString)
        file=GitHubFile(directory:dir)
        var cfg=connection
        cfg.alerts=alerts
        var box=GitHubInbox(config:cfg)
        if seed {box.merge(response(1),at:Date(timeIntervalSince1970:1710000000))}
        try file.save(box,timing:GitHubTiming(),expecting:nil)
    }
    func clean() {try? FileManager.default.removeItem(at:dir)}
}

@MainActor private func waitFor(_ predicate:() async -> Bool) async throws {
    let end=ContinuousClock.now.advanced(by:.seconds(4))
    while !(await predicate()) {
        if ContinuousClock.now>end {throw GitHubFailure.timedOut}
        try await Task.sleep(for:.milliseconds(10))
    }
}

@MainActor @Test func githubOptInAndSilentFirstImport() async throws {
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent("RelayOptIn-"+UUID().uuidString)
    defer {try? FileManager.default.removeItem(at:dir)}
    let reader=StubReader(response(5))
    let alerts=StubAlerts()
    let hub=GitHubCenter(file:GitHubFile(directory:dir),reader:reader,notifications:alerts)
    hub.appear()
    defer {hub.disappear()}
    #expect(!hub.automatic && !hub.active)
    #expect(alerts.permissionRequests==0)
    #expect(await reader.requests==0)
    #expect(hub.configure(connection))
    try await waitFor {hub.timing.lastSuccess != nil}
    #expect(hub.inbox.threads.first?.events.count==5)
    #expect(hub.inbox.unread.isEmpty && alerts.sent.isEmpty)
    #expect(hub.timing.serverInterval==93)
    #expect((hub.timing.nextCheck?.timeIntervalSinceNow ?? 0)>90)
    hub.refresh()
    hub.togglePause()
    #expect(!hub.active && !hub.automatic)
    hub.togglePause()
    #expect(hub.active && hub.automatic)
    hub.refresh()
    #expect(await reader.requests==1)
}

@MainActor @Test func githubClosedWindowCancelsAndRespectsIntervalAcrossReopen() async throws {
    let storage=try SandboxInbox()
    defer {storage.clean()}
    let reader=StubReader(response(2),delay:true)
    let alerts=StubAlerts()
    let hub=GitHubCenter(file:storage.file,reader:reader,notifications:alerts)
    hub.appear()
    try await waitFor {await reader.requests==1}
    hub.disappear()
    try await waitFor {await reader.cancelled}
    #expect(!hub.automatic && !hub.busy)
    #expect(alerts.sent.isEmpty && hub.inbox.unread.isEmpty)
    let reopened=GitHubCenter(file:storage.file,reader:reader,notifications:alerts)
    reopened.appear()
    defer {reopened.disappear()}
    #expect((reopened.timing.nextCheck?.timeIntervalSinceNow ?? 0)>55)
    reopened.refresh()
    #expect(await reader.requests==1)
    #expect(reopened.inbox.threads.first?.events.count==1)
}

@MainActor @Test func githubTwoRepliesClickAndLocalMarkReadSurviveRestart() async throws {
    let storage=try SandboxInbox()
    defer {storage.clean()}
    let reader=StubReader(response(3))
    let alerts=StubAlerts()
    let hub=GitHubCenter(file:storage.file,reader:reader,notifications:alerts)
    hub.appear()
    defer {hub.disappear()}
    try await waitFor {alerts.sent.count==2}
    #expect(alerts.sent==["msg-1","msg-2"])
    #expect(hub.inbox.unread.count==2 && alerts.badge==2)
    hub.scope = .code
    #expect(hub.items.isEmpty)
    alerts.onOpen?("task")
    #expect(hub.showing && hub.current?.id=="task")
    hub.scope = .unread
    let row=try #require(hub.current)
    hub.markRead(row)
    #expect(alerts.badge==0 && hub.items.isEmpty)
    #expect(try storage.file.load().inbox.unread.isEmpty)
    hub.disappear()
    let copy=GitHubCenter(file:storage.file,reader:reader,notifications:alerts)
    copy.appear()
    defer {copy.disappear()}
    #expect(copy.inbox.unread.isEmpty)
    #expect(alerts.sent.count==2)
    #expect(await reader.requests==1)
}

@MainActor @Test func githubBurstGroupsAlertsButRetainsEveryUnreadEvent() async throws {
    let storage=try SandboxInbox()
    defer {storage.clean()}
    let alerts=StubAlerts()
    let hub=GitHubCenter(file:storage.file,reader:StubReader(response(8)),notifications:alerts)
    hub.appear()
    defer {hub.disappear()}
    try await waitFor {!alerts.sent.isEmpty}
    #expect(alerts.sent.count==1)
    #expect(alerts.badge==7 && hub.inbox.unread.count==7)
    #expect(hub.banner.contains("7 条"))
    hub.visitBanner()
    #expect(hub.showing && hub.items.count==1)
}

@MainActor @Test func githubMutedAndDeniedStillRecordUnread() async throws {
    for enabled in [false,true] {
        let storage=try SandboxInbox(alerts:enabled)
        defer {storage.clean()}
        let alerts=StubAlerts()
        alerts.allow=false
        let hub=GitHubCenter(file:storage.file,reader:StubReader(response(3)),notifications:alerts)
        hub.appear()
        defer {hub.disappear()}
        try await waitFor {hub.inbox.unread.count==2 && (!enabled || !hub.warning.isEmpty)}
        #expect(alerts.sent.isEmpty)
        #expect(alerts.badge==2)
        if !enabled {#expect(alerts.permissionRequests==0 && hub.banner.isEmpty)}
        #expect(try storage.file.load().inbox.unread.count==2)
    }
}

@MainActor @Test func githubOfflineDoesNotEraseOrRenotify() async throws {
    let storage=try SandboxInbox()
    defer {storage.clean()}
    let alerts=StubAlerts()
    let hub=GitHubCenter(file:storage.file,reader:StubReader(nil),notifications:alerts)
    let old=hub.inbox
    hub.appear()
    defer {hub.disappear()}
    try await waitFor {hub.failure == .unavailable}
    #expect(hub.timing.failures==1)
    #expect((hub.timing.nextCheck?.timeIntervalSinceNow ?? 0)>115)
    #expect(hub.inbox==old && alerts.sent.isEmpty)
    #expect(try storage.file.load().inbox==old)
}

private actor StubWriter:GitHubPosting {
    private(set) var calls=0
    let failure:GitHubWriteError?
    init(_ failure:GitHubWriteError?=nil) {self.failure=failure}
    func perform(_ draft:GitHubSubmission) async throws -> GitHubReceipt {
        calls+=1
        try await Task.sleep(for:.milliseconds(65))
        if let failure {throw failure}
        if let user=draft.assignee {
            return GitHubReceipt(threadID:draft.thread.id,url:draft.thread.url,assignees:[user])
        }
        let event=GitHubEvent(id:"outgoing",action:.comment,actor:draft.viewer,text:draft.body,url:draft.thread.url,date:.now)
        return GitHubReceipt(threadID:draft.thread.id,url:draft.thread.url,event:event)
    }
}

@MainActor private func makeHub(_ file:GitHubFile,_ writer:StubWriter) throws -> GitHubCenter {
    let old=try file.load()
    var timing=old.timing
    timing.schedule(at:.now,problem:nil)
    try file.save(old.inbox,timing:timing,expecting:old.original)
    let hub=GitHubCenter(file:file,reader:StubReader(response(1)),notifications:StubAlerts(),writer:writer)
    hub.appear()
    return hub
}

@MainActor @Test func simultaneousConfirmationAndRapidRepeatAreBlocked() async throws {
    let storage=try SandboxInbox()
    defer {storage.clean()}
    let writer=StubWriter()
    let hub=try makeHub(storage.file,writer)
    defer {hub.disappear()}
    let thread=try #require(hub.current)
    let plan=GitHubSubmission(config:hub.config,viewer:hub.inbox.viewer,thread:thread,operation:.reply("Accepted"))
    let next=hub.timing.nextCheck
    let sending=Task {try await hub.submit(plan)}
    try await waitFor {hub.submitting}
    #expect(!hub.configure(GitHubConfig(repository:"demo/test",enabled:true)))
    do {_ = try await hub.submit(plan); Issue.record("Second write should be blocked")}
    catch {#expect(error as? GitHubWriteError == .busy)}
    _=try await sending.value
    #expect(hub.automatic && !hub.submitting && hub.timing.nextCheck==next)
    #expect(try storage.file.load().inbox.threads.first?.events.first?.id=="outgoing")
    #expect(hub.inbox.unread.isEmpty)
    do {_ = try await hub.submit(plan); Issue.record("Duplicate should be blocked")}
    catch {#expect(error as? GitHubWriteError == .duplicate)}
    #expect(await writer.calls==1)
}

@MainActor @Test func assignmentUpdatesOnlyAssigneesAndDoesNotPostAMessage() async throws {
    let storage=try SandboxInbox()
    defer {storage.clean()}
    let writer=StubWriter()
    let hub=try makeHub(storage.file,writer)
    defer {hub.disappear()}
    let thread=try #require(hub.current)
    let plan=GitHubSubmission(config:hub.config,viewer:hub.inbox.viewer,thread:thread,operation:.assign("river"))
    _=try await hub.submit(plan)
    #expect(hub.current?.events==thread.events)
    #expect(hub.current?.assignees==["river"])
    #expect(try storage.file.load().inbox.threads.first?.assignees==["river"])
    #expect(await writer.calls==1)
}

@MainActor @Test func uncertainRepliesAreNeverResentAndCacheRemainsIntact() async throws {
    let storage=try SandboxInbox()
    defer {storage.clean()}
    let writer=StubWriter(.uncertain)
    let hub=try makeHub(storage.file,writer)
    defer {hub.disappear()}
    let before=hub.inbox
    let thread=try #require(hub.current)
    for expected:GitHubWriteError in [.uncertain,.duplicate] {
        let plan=GitHubSubmission(config:hub.config,viewer:hub.inbox.viewer,thread:thread,operation:.reply("First"))
        do {_ = try await hub.submit(plan); Issue.record("Ambiguous response")}
        catch {#expect(error as? GitHubWriteError == expected)}
    }
    #expect(hub.automatic && hub.inbox==before)
    #expect(await writer.calls==1)
}

@MainActor @Test func postingIsUnavailableWhilePausedOrClosed() async throws {
    let storage=try SandboxInbox()
    defer {storage.clean()}
    let writer=StubWriter()
    let hub=try makeHub(storage.file,writer)
    let plan=GitHubSubmission(config:hub.config,viewer:hub.inbox.viewer,thread:try #require(hub.current),operation:.reply("Test"))
    hub.togglePause()
    do {_ = try await hub.submit(plan); Issue.record("Cannot post while paused")}
    catch {#expect(error as? GitHubWriteError == .unavailable)}
    hub.togglePause()
    hub.disappear()
    do {_ = try await hub.submit(plan); Issue.record("Cannot post after close")}
    catch {#expect(error as? GitHubWriteError == .unavailable)}
    #expect(await writer.calls==0)
}
