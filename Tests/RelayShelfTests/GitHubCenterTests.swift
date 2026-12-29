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
