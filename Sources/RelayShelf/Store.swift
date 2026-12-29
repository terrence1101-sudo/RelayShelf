import AppKit
import SwiftUI
import RelayCore

enum InspectorTab: String, CaseIterable, Identifiable {
    case overview = "概览", changes = "变化", history = "历史"
    var id: String { rawValue }
}

enum Panel: Identifiable {
    case project(Project), share(Entry), brief([Entry],Date?), guide, github, compose(GitHubComposeTarget), remove(Project)
    var id: String {
        switch self {
        case .project(let p): "edit" + p.id.uuidString
        case .share(let e): "share" + e.id.uuidString
        case .brief: "brief"
        case .guide: "guide"
        case .github: "github"
        case .compose(let target): "post"+target.id.uuidString
        case .remove(let p): "remove" + p.id.uuidString
        }
    }
}

@MainActor final class Store: ObservableObject {
    @Published private(set) var workspace = Workspace()
    @Published private(set) var demo = false
    @Published var scope: Scope = .all
    @Published var selection: UUID?
    @Published var query = ""
    @Published var tab: InspectorTab = .overview
    @Published var panel: Panel?
    @Published var message = ""
    @Published var failure: String?
    @Published var searchFocus = false
    @Published private(set) var busy = false
    @Published private(set) var readOnly = false
    @Published private(set) var refreshed: Date?
    private let file: WorkspaceFile
    private var source: Data?
    private var generation = 0
    private var messageTask: Task<Void,Never>?
    private var scanning: Task<Void,Never>?

    init(file: WorkspaceFile = .standard, sample: Bool = false) {
        self.file = file
        if sample { startDemo() } else { load() }
    }
    var entries: [Entry] { workspace.entries }
    var groups: [String] {
        Array(Set(workspace.projects.filter { !$0.archived }.map(\.section)))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
    var visible: [Entry] { entries.filter { $0.matches(scope,text:query) } }
    var current: Entry? {
        let filtered = visible
        return filtered.first { $0.id == selection } ?? filtered.first
    }

    func info(_ note: String) {
        messageTask?.cancel()
        message = note
        messageTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { message = "" }
        }
    }
    func select(_ id: UUID?) { selection = id; tab = .overview }
    func filter(_ filter: Scope) {
        scope = filter
        query = ""
        select(visible.first?.id)
    }
    func move(_ delta: Int) {
        let list = visible
        guard !list.isEmpty else { return }
        let position = list.firstIndex(where: { $0.id == current?.id }) ?? 0
        select(list[min(list.count - 1, max(0, position + delta))].id)
    }
    func load() {
        stopRefresh()
        do {
            let loaded = try file.load()
            workspace = loaded.workspace
            source = loaded.data
            demo = false
            failure = nil
            readOnly = false
            filter(.all)
            refreshed = nil
            refresh()
        } catch {
            if demo { workspace = Workspace() }
            demo = false
            readOnly = true
            failure = error.localizedDescription
        }
    }
    func startDemo() {
        stopRefresh()
        demo = true
        workspace = Sample.make()
        filter(.all)
        refreshed = Date()
    }
    private func persist(_ value: Workspace) -> Bool {
        guard !readOnly else { return false }
        if !demo {
            do { source = try file.save(value, expecting: source) }
            catch {
                readOnly = true
                failure = error.localizedDescription
                return false
            }
        }
        workspace = value
        if case .group(let group) = scope, !groups.contains(group) { scope = .all }
        return true
    }
    func activate() {
        guard !demo, !busy, panel == nil, !readOnly else { return }
        if let refreshed, Date().timeIntervalSince(refreshed) < 20 { return }
        refresh()
    }
    private func stopRefresh() {
        generation += 1
        scanning?.cancel()
        scanning = nil
        busy = false
    }
    func refresh(manual: Bool = false) {
        guard !demo, !readOnly else { return }
        stopRefresh()
        let key = generation
        let items = workspace.projects.filter { !$0.archived && !$0.sources.isEmpty }
        if items.isEmpty {
            refreshed = Date()
            if manual { info("还没有关联资料") }
            return
        }
        busy = true
        scanning = Task {
            let worker = Task.detached(priority: .userInitiated) {
                let reader = SourceReader()
                var results = [UUID: Snapshot]()
                for project in items {
                    if Task.isCancelled { break }
                    results[project.id] = reader.scan(project)
                }
                return results
            }
            let results = await withTaskCancellationHandler {
                await worker.value
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled, key == generation else { return }
            busy = false
            var updated = workspace
            var changes = 0
            for project in workspace.projects where !project.archived {
                guard let value = results[project.id],
                      items.first(where: { $0.id == project.id })?.sources == project.sources else { continue }
                let prior = workspace[project.id].latest
                if prior.map({ value.differs(from: $0) }) ?? true { changes += 1 }
                updated[project.id].observe(value)
            }
            if updated == workspace || persist(updated) {
                refreshed = Date()
                if manual { info(changes > 0 ? "\(changes) 个项目有新记录" : "已核对，资料无变化") }
            }
        }
    }
    func save(_ original: Project) {
        var project = original
        if let invalid = project.validationError { failure = invalid; return }
        let before = workspace.projects.first { $0.id == project.id }
        let changed = before?.sources != project.sources
        project.name = project.name.trim
        project.group = project.group.trim
        project.owner = project.contact.isEmpty ? nil : project.contact
        project.edited = Date()
        var next = workspace
        next.update(project)
        if changed && project.sources.isEmpty { next[project.id] = Trail() }
        if persist(next) {
            panel = nil
            filter(project.archived ? .archived : .all)
            select(project.id)
            if changed { refresh() }
            info(demo ? "仅在示例中更改" : "已保存到本机")
        }
    }
    func update(_ id: UUID, _ change: (inout Project) -> Void) {
        var next = workspace
        guard let index = next.projects.firstIndex(where: { $0.id == id }) else { return }
        let archived = next.projects[index].archived
        change(&next.projects[index])
        if persist(next) && archived != next.projects[index].archived {
            if archived { refresh() }
            info(archived ? "已恢复跟进" : "已归档，原件未变")
            select(visible.first?.id)
        }
    }
    func mark(_ entry: Entry) {
        guard entry.current != nil, workspace[entry.id].latest?.id == entry.current?.id else {
            info("记录已更新，请先查看新版")
            return
        }
        var next = workspace
        next[entry.id].markSeen(entry.trail.unread)
        if persist(next) {
            info(entry.trail.unread ? "已看过这版资料" : "已标为未读")
            if scope == .unread { select(visible.first?.id) }
        }
    }
    func remove(_ p: Project) {
        var next = workspace
        next.remove(p.id)
        if persist(next) {
            panel = nil
            select(visible.first?.id)
            info("已移出工作区，原件未变")
        }
    }
    func open(_ r: Reading, reveal: Bool) {
        guard !demo, r.issue == nil, !r.path.isEmpty, r.path.hasPrefix("/") else { return }
        let url = URL(fileURLWithPath:r.path)
        guard FileManager.default.fileExists(atPath:url.path),
              (try? url.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) == false else {
            failure = "文件已移动或不可读，请刷新。"; return
        }
        let safe = ["md","txt","markdown","json","pdf","epub","log","csv","tsv","png","jpeg","jpg","webp","mov","mp4","m4a","wav"]
        if reveal || !safe.contains(url.pathExtension.lowercased()) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else if !NSWorkspace.shared.open(url) {
            failure = "无法打开，请从 Finder 中选择应用。"
        }
    }
    func openThread(_ p: Project) {
        guard !demo, let url = p.threadURL else { return }
        if NSWorkspace.shared.urlForApplication(toOpen:url) == nil || !NSWorkspace.shared.open(url) {
            failure = "未找到能打开该会话的 Codex，请检查安装或复制会话编号。"
        }
    }
    func showData() {
        let url = file.url
        if FileManager.default.fileExists(atPath:url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            info("首次保存项目时会创建本机工作区")
        }
    }
    func add(files: [URL] = []) {
        guard !readOnly else { return }
        var group = ""
        if case .group(let selected) = scope { group = selected }
        let sources = files.map { Source(path:$0.path) }
        panel = .project(Project(name:files.first?.deletingPathExtension().lastPathComponent ?? "",group:group,sources:sources))
    }
    func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(value,forType:.string) {
            panel = nil
            info("已复制，尚未发送")
        } else { failure = "粘贴板暂时不可用" }
    }
}
