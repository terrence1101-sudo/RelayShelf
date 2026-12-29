import SwiftUI
import AppKit
import RelayCore
import CryptoKit

enum GitHubScope:String, CaseIterable {
    case all="全部", unread="未读", tasks="任务", code="修改", discussions="讨论"
}

@MainActor final class GitHubCenter: ObservableObject {
    @Published private(set) var inbox=GitHubInbox()
    @Published private(set) var timing=GitHubTiming()
    @Published private(set) var busy=false
    @Published private(set) var failure:GitHubFailure?
    @Published private(set) var access:AlertAccess = .unknown
    @Published private(set) var banner=""
    @Published private(set) var warning=""
    @Published var showing=false
    @Published var selected:String?
    @Published var query=""
    @Published var scope:GitHubScope = .all
    @Published var focus=false

    @Published private(set) var submitting=false
    private let writer:any GitHubPosting
    private var publication:Task<GitHubReceipt,Error>?
    private var recentReplies=[SHA256.Digest:Date]()
    private var target:String?
    private let file:GitHubFile?
    private let reader:any GitHubReading
    private let notifications:any GitHubAlerting
    private var saved:Data?
    private var cycle:Task<Void,Never>?
    private var dismissal:Task<Void,Never>?
    private var running=false
    private var generation=0

    init(file:GitHubFile? = .standard, reader:any GitHubReading = GitHubClient(),
         notifications:any GitHubAlerting = GitHubAlerts(), writer:any GitHubPosting = GitHubWriter()) {
        self.writer=writer
        self.file=file
        self.reader=reader
        self.notifications=notifications
        notifications.onOpen = { [weak self] id in self?.show(id) }
        guard let file else {return}
        do {
            let initial=try file.load()
            inbox=initial.inbox
            timing=initial.timing
            saved=initial.original
        } catch {failure = .stateFile}
    }

    convenience init(preview:GitHubInbox) {
        self.init(file:nil)
        inbox=preview
        access = .granted
        timing.lastSuccess=preview.threads.map(\.modified).max()
        showing=true
    }
    var previewing:Bool { file == nil && config.isUsable }
    var config:GitHubConfig {inbox.config}
    var readOnly:Bool { failure == .stateFile || failure == .conflict }
    var active:Bool {config.isUsable && !readOnly}
    var canPost:Bool { active && !submitting && !inbox.viewer.isEmpty && (running || previewing) }
    var automatic:Bool { active && running && cycle != nil }
    var items:[GitHubThread] {
        inbox.threads.filter { thread in
            guard thread.matches(query) else {return false}
            switch scope {
            case .all: return true
            case .unread: return inbox.unreadCount(thread) > 0
            case .tasks: return thread.kind == .issue
            case .code: return thread.kind == .pull || thread.kind == .branch
            case .discussions: return thread.kind == .discussion
            }
        }.sorted {
            let a=inbox.unreadCount($0)>0, b=inbox.unreadCount($1)>0
            if a != b {return a}
            if $0.modified != $1.modified {return $0.modified > $1.modified}
            return $0.id < $1.id
        }
    }
    var current:GitHubThread? {
        let visible=items
        return visible.first(where:{$0.id==selected}) ?? visible.first
    }

    func show(_ id:String? = nil) {
        scope = .all
        query=""
        selected=id
        showing=true
    }
    func move(_ step:Int) {
        let list=items
        guard !list.isEmpty else {return}
        let pos=list.firstIndex { $0.id == current?.id } ?? 0
        selected=list[min(max(0,pos+step),list.count-1)].id
    }

    func appear() {
        guard !running,file != nil else {return}
        running=true
        if active && (inbox.baseline==nil || timing.stamp.isEmpty || !inbox.unread.isEmpty) { show() }
        notifications.count(inbox.unread.count)
        begin()
    }
    func disappear() {
        running=false
        publication?.cancel()
        cancelCycle()
        dismissal?.cancel()
        banner=""
    }
    func checkPermission(request:Bool = false) {
        guard running, config.alerts, config.enabled else {return}
        Task { [weak self] in
            guard let self else {return}
            let result=await notifications.prepare(request:request)
            if running { access=result }
        }
    }
    private func cancelCycle() {
        generation += 1
        cycle?.cancel()
        cycle=nil
        busy=false
    }
    private func begin(force:Bool = false) {
        cancelCycle()
        guard active,running,!submitting else {return}
        let key=generation
        if config.alerts && access == .unknown { checkPermission(request:true) }
        cycle=Task { [weak self] in
            var manual=force
            while !Task.isCancelled {
                if let next=self?.timing.nextCheck,next > Date() {
                    let delay=min(next.timeIntervalSinceNow,86400)
                    if delay>0 {try? await Task.sleep(for:.seconds(delay))}
                    continue
                }
                guard !Task.isCancelled, let self, self.running, self.active, self.generation==key else {return}
                // Reserve the next allowed time before launching gh. A quick close/reopen or
                // pause/resume while a request is in flight must not start an early second request.
                let prior=self.timing
                var held=prior
                held.nextCheck=Date().addingTimeInterval(TimeInterval(max(60,prior.serverInterval)))
                guard self.commit(self.inbox,held) else {return}
                self.busy=true
                let result=await self.reader.check(config:self.config,previous:prior,force:manual || self.inbox.baseline == nil)
                guard !Task.isCancelled, self.running, self.generation==key else {return}
                self.busy=false
                await self.accept(result,manual:manual)
                manual=false
                if self.readOnly {return}
                if self.failure == .privateRepo || self.failure == .configuration ||
                   self.failure == .missing || self.failure == .unavailableCLI {
                    self.cycle=nil
                    return
                }
            }
        }
    }
    func refresh() {
        guard active, !busy else {return}
        if let next=timing.nextCheck, next>Date() {
            toast("遵守 GitHub 请求间隔，下次核对 " + ClockText.stamp(next,"HH:mm:ss"))
            if cycle == nil { begin() }
            return
        }
        begin(force:true)
    }

    @discardableResult private func commit(_ value:GitHubInbox,_ next:GitHubTiming) -> Bool {
        guard let file,!readOnly else {return false}
        do {
            saved=try file.save(value,timing:next,expecting:saved)
            timing=next
            if inbox != value { inbox=value }
            notifications.count(value.unread.count)
            return true
        } catch {
            failure=(error as? GitHubFailure) ?? .stateFile
            cancelCycle()
            return false
        }
    }
    func configure(_ raw:GitHubConfig) -> Bool {
        let cfg=raw.normalized
        guard cfg.validationError==nil, !readOnly, !submitting else {return false}
        let changed=cfg.key != config.key
        var value=changed ? GitHubInbox(config:cfg) : inbox
        value.config=cfg
        var next=changed ? GitHubTiming() : timing
        if changed {
            next.nextCheck=timing.nextCheck
            next.serverInterval=timing.serverInterval
        }
        cancelCycle()
        guard commit(value,next) else {return false}
        failure=nil
        warning=""
        if changed {show()}
        if !cfg.enabled || !cfg.alerts {access = .unknown; banner=""}
        begin()
        return true
    }
    /// No background task calls this path. Only a frozen, explicitly confirmed draft can reach it.
    func submit(_ draft:GitHubSubmission) async throws -> GitHubReceipt {
        guard !submitting else {throw GitHubWriteError.busy}
        guard running,canPost,!previewing,config.key==draft.config.key else {throw GitHubWriteError.unavailable}
        guard inbox.viewer==draft.viewer else {throw GitHubWriteError.account}
        try draft.validate()
        guard let destination=inbox.threads.first(where:{$0.id==draft.thread.id}),
              destination.url==draft.thread.url, destination.title==draft.thread.title,
              let source=inbox.threads.first(where:{$0.id==draft.source.id}),
              draft.event.map({source.events.contains($0)}) ?? true else {throw GitHubWriteError.changed}
        if draft.assignee != nil && !destination.openIssue {throw GitHubWriteError.locked}
        if case .limited(let until)=failure,until>Date() {throw GitHubWriteError.rateLimited(until)}
        let key=SHA256.hash(data:Data([draft.viewer,draft.thread.id,draft.event?.id ?? "",draft.body.trimmingCharacters(in:.whitespacesAndNewlines)]
            .joined(separator:"\u{0}").utf8))
        recentReplies=recentReplies.filter { $0.value > Date() }
        if draft.assignee==nil && recentReplies[key] != nil {throw GitHubWriteError.duplicate}
        // Prevent an in-flight background snapshot from undoing the confirmed change.
        cancelCycle()
        submitting=true
        defer {
            submitting=false
            publication=nil
            if running && active {begin()}
        }
        let task=Task { [writer] in try await writer.perform(draft) }
        publication=task
        let receipt:GitHubReceipt
        do {receipt=try await task.value}
        catch let issue as GitHubWriteError {
            if issue == .uncertain && draft.assignee==nil {recentReplies[key]=Date().addingTimeInterval(120)}
            if case .rateLimited(let until)=issue {
                var deferred=timing
                deferred.schedule(at:Date(),problem:.limited(until))
                if commit(inbox,deferred) {failure = .limited(until)}
            }
            throw issue
        } catch {throw GitHubWriteError.uncertain}
        guard receipt.threadID==draft.thread.id,config.destination(receipt.url) != nil else {throw GitHubWriteError.uncertain}
        if draft.assignee==nil {recentReplies[key]=Date().addingTimeInterval(60)}
        var value=inbox
        value.record(receipt)
        if commit(value,timing) {
            selected=receipt.threadID
            if !items.contains(where:{$0.id==receipt.threadID}) {show(receipt.threadID)}
        }
        // Even if the local file changed externally the GitHub receipt is still authoritative.
        return receipt
    }

    func togglePause() {
        var value=config
        value.enabled.toggle()
        if configure(value) {toast(value.enabled ? "已恢复核对" : "已暂停。保留现有记录。")}
    }
    func markRead(_ thread:GitHubThread? = nil) {
        var value=inbox
        if let thread {value.markRead(thread)} else {value.markAllRead()}
        if commit(value,timing) {
            if scope == .unread {selected=items.first?.id}
            toast("已在交接台标记，不改变 GitHub 未读状态")
        }
    }

    private func accept(_ result:GitHubFetch,manual:Bool) async {
        let first=inbox.baseline==nil
        var value=inbox
        var fresh=[GitHubNotice]()
        if let page=result.page, result.failure==nil {fresh=value.merge(page,at:Date())}
        var next=result.timing
        let floor=Date().addingTimeInterval(TimeInterval(max(60,next.serverInterval)))
        if let due=next.nextCheck {next.nextCheck=max(floor,due)} else {next.nextCheck=floor}
        guard commit(value,next) else { return }
        failure=result.failure
        guard result.failure==nil else {return}
        if access == .granted {warning=""}
        if first && showing {toast("已载入现有记录，历史消息不会弹窗")}
        if !fresh.isEmpty && config.alerts {
            await deliver(fresh)
        } else if manual && !first {
            toast(fresh.isEmpty ? "已核对，没有新动态" : "已收到 \(fresh.count) 条新动态")
        }
    }
    private func deliver(_ messages:[GitHubNotice]) async {
        guard let last=messages.last else {return}
        let destination=messages.count==1 ? last.threadID : nil
        let title=messages.count==1 ? last.title : "GitHub 收到 \(messages.count) 条新动态"
        toast(title+"　"+last.body,target:destination ?? "",seconds:9)
        let groups=messages.count>4 ? [last] : messages
        for notice in groups {
            guard !Task.isCancelled,running,config.alerts else {return}
            let grouped=messages.count>4
            let sent=await notifications.deliver(title:grouped ? title : notice.title,body:notice.body,
                 target:grouped ? "" : notice.threadID,identifier:notice.event.id)
            if !sent {warning="系统提醒未送出，新动态已保存在收件箱。"}
        }
    }
    func testAlert() {
        guard active,config.alerts else {return}
        Task {
            access=await notifications.prepare(request:true)
            guard running,active,config.alerts else {return}
            let sent=await notifications.deliver(title:"交接台 · GitHub 提醒测试",body:"这是一条本机测试，不会发布到 GitHub。",
                                                  target:"",identifier:"test")
            warning=sent ? "" : "请在系统设置中允许交接台通知。"
            toast(sent ? "测试提醒已交给 macOS" : "应用内测试正常，系统提醒未启用",seconds:6)
        }
    }
    func open(_ address:String) {
        guard let url=config.destination(address),NSWorkspace.shared.open(url) else {
            toast("未能打开该 GitHub 链接")
            return
        }
    }
    func toast(_ text:String,target:String? = nil,seconds:Int = 3) {
        dismissal?.cancel()
        banner=text
        self.target=target
        dismissal=Task { [weak self] in
            try? await Task.sleep(for:.seconds(seconds))
            if !Task.isCancelled {self?.banner=""}
        }
    }
    func visitBanner() {
        if let target {show(target)}
        banner=""
    }
}
