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

struct RelayApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        Window("交接台", id:"main") {
            Desk(store:store)
                .environment(\.locale, Locale(identifier:"zh_CN"))
        }
        .defaultSize(width:1260,height:800)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing:.newItem) {
                Button("新建项目…") { store.add() }.keyboardShortcut("n")
                    .disabled(store.panel != nil || store.readOnly || store.demo)
            }
            CommandMenu("项目") {
                Button("刷新资料") { store.refresh(manual:true) }.keyboardShortcut("r")
                    .disabled(store.demo || store.busy || store.readOnly || store.panel != nil)
                Button("搜索") { store.searchFocus.toggle() }.keyboardShortcut("f")
                    .disabled(store.panel != nil)
                Divider()
                Button("上一个项目") { store.move(-1) }.keyboardShortcut(.upArrow,modifiers:.command)
                    .disabled(store.panel != nil)
                Button("下一个项目") { store.move(1) }.keyboardShortcut(.downArrow,modifiers:.command)
                    .disabled(store.panel != nil)
                Button("编辑项目…") {
                    if let e = store.current { store.panel = .project(e.project) }
                }.keyboardShortcut("e").disabled(store.panel != nil || store.current == nil || store.readOnly || store.demo)
                Button("预览交接单…") {
                    if let e = store.current { store.panel = .share(e) }
                }.keyboardShortcut("c",modifiers:[.shift,.command]).disabled(store.panel != nil || store.current == nil)
                Divider()
                Button("汇总当前列表…") {
                    store.panel = .brief(store.visible,store.refreshed)
                }.keyboardShortcut("b", modifiers:[.command,.shift])
                    .disabled(store.panel != nil || store.visible.isEmpty)
                Button("显示本地工作区文件") { store.showData() }.disabled(store.demo)
                Button("重新载入本机记录") { store.load() }.disabled(store.panel != nil || store.busy)
            }
            CommandGroup(replacing:.help) {
                Button("交接台使用说明") { store.panel = .guide }.keyboardShortcut("?",modifiers:[.command]).disabled(store.panel != nil)
            }
        }
    }
}
