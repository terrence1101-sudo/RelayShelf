import SwiftUI
import AppKit
import RelayCore

@main struct Launcher {
    @MainActor static func main() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first == "--artifacts" && args.count == 2 {
            _ = NSApplication.shared
            try Artwork.generate(at:URL(fileURLWithPath:args[1]))
        } else if args.first == "--check" && args.count == 2 {
            let file = WorkspaceFile(url:URL(fileURLWithPath:args[1]))
            let data = try file.load()
            guard data.data != nil else { throw WorkspaceError.invalid }
            let reader = SourceReader()
            var errors = 0
            for project in data.workspace.projects where !project.archived {
                let snapshot = reader.scan(project)
                let issues = snapshot.readings.compactMap(\.issue)
                print("\(project.name): \(snapshot.readings.count) sources, \(issues.count) issues")
                issues.forEach { print($0) }
                errors += issues.count
            }
            if errors > 0 { exit(2) }
        } else {
            RelayApp.main()
        }
    }
}

final class RelayDelegate:NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
}

struct RelayApp: App {
    @NSApplicationDelegateAdaptor(RelayDelegate.self) private var delegate
    @StateObject private var hub = GitHubCenter()
    private var inGitHub:Bool {hub.showing && !store.demo}
    @StateObject private var store = Store()
    var body: some Scene {
        Window("交接台", id:"main") {
            Desk(store:store,hub:hub)
                .onAppear { hub.appear() }
                .onDisappear { hub.disappear() }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in hub.disappear() }
                .environment(\.locale, Locale(identifier:"zh_CN"))
        }
        .defaultSize(width:1260,height:800)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("新建项目…") { hub.showing=false; store.add() }.keyboardShortcut("n")
                    .disabled(store.panel != nil || store.readOnly || store.demo)
            }
            CommandMenu("项目") {
                Button(inGitHub ? "核对 GitHub" : "刷新资料") {
                    if inGitHub {hub.refresh()} else {store.refresh(manual:true)}
                }.keyboardShortcut("r")
                    .disabled(store.panel != nil || (inGitHub ? (hub.busy || !hub.active) : (store.demo || store.busy || store.readOnly)))
                Button("搜索") { if inGitHub { hub.focus.toggle() } else { store.searchFocus.toggle() } }.keyboardShortcut("f")
                    .disabled(store.panel != nil)
                Divider()
                Button(inGitHub ? "上一条动态" : "上一个项目") { if inGitHub {hub.move(-1)} else {store.move(-1)} }.keyboardShortcut(.upArrow,modifiers:.command)
                    .disabled(store.panel != nil)
                Button(inGitHub ? "下一条动态" : "下一个项目") { if inGitHub {hub.move(1)} else {store.move(1)} }.keyboardShortcut(.downArrow,modifiers:.command)
                    .disabled(store.panel != nil)
                Button("编辑项目…") {
                    if let e = store.current { store.panel = .project(e.project) }
                }.keyboardShortcut("e").disabled(inGitHub || store.panel != nil || store.current == nil || store.readOnly || store.demo)
                Button("预览交接单…") {
                    if let e = store.current { store.panel = .share(e) }
                }.keyboardShortcut("c",modifiers:[.shift,.command]).disabled(inGitHub || store.panel != nil || store.current == nil)
                Divider()
                Button("汇总当前列表…") {
                    store.panel = .brief(store.visible,store.refreshed)
                }.keyboardShortcut("b", modifiers:[.command,.shift])
                    .disabled(inGitHub || store.panel != nil || store.visible.isEmpty)
                Button("显示本地工作区文件") { store.showData() }.disabled(store.demo)
                Button("重新载入本机记录") { store.load() }.disabled(store.panel != nil || store.busy)
            }
            CommandMenu("GitHub") {
                if hub.active && !store.demo {
                    Button(hub.config.alerts ? hub.access.rawValue : "仅记录未读") {}.disabled(true)
                    if let time=hub.timing.lastSuccess {
                        Button("上次核对 " + ClockText.stamp(time,"HH:mm:ss")) {}.disabled(true)
                    }
                    Divider()
                }
                Button("打开 GitHub 收件箱") { hub.show() }.keyboardShortcut("g",modifiers:[.command,.shift])
                    .disabled(store.demo || store.panel != nil)
                Button("返回项目") { hub.showing=false }.disabled(!inGitHub || store.panel != nil)
                Divider()
                Button("回复当前条目…") {
                    if let thread=hub.current {store.panel = .compose(.init(thread:thread,mode:.reply))}
                }.keyboardShortcut("r",modifiers:[.command,.shift])
                    .disabled(!inGitHub || !hub.canPost || hub.current==nil || hub.current?.kind == .branch || store.panel != nil)
                Button("指派当前任务…") {
                    if let thread=hub.current {store.panel = .compose(.init(thread:thread,mode:.assign))}
                }.keyboardShortcut("a",modifiers:[.command,.shift])
                    .disabled(!inGitHub || !hub.canPost || hub.current?.openIssue != true || store.panel != nil)
                Divider()
                Button("将当前条目标为已读") { if let item=hub.current {hub.markRead(item)} }
                    .disabled(!inGitHub || hub.current==nil || hub.readOnly || store.panel != nil)
                Button("全部标为已读") { hub.markRead() }
                    .disabled(!inGitHub || hub.inbox.unread.isEmpty || hub.readOnly || store.panel != nil)
                Divider()
                Button(hub.config.enabled ? "暂停核对" : "继续核对") {hub.togglePause()}
                    .disabled(store.demo || hub.config.validationError != nil || hub.readOnly || store.panel != nil)
                Button("试发本地提醒") {hub.testAlert()}
                    .disabled(store.demo || !hub.active || !hub.config.alerts || store.panel != nil)
                Button("GitHub 设置…") { store.panel = .github }
                    .disabled(store.demo || store.panel != nil)
            }
            CommandGroup(replacing:.help) {
                Button("交接台使用说明") { store.panel = .guide }.keyboardShortcut("?",modifiers:[.command]).disabled(store.panel != nil)
            }
        }
    }
}
