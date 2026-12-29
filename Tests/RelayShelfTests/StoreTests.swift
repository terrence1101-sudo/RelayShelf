import Foundation
import Testing
import RelayCore
@testable import RelayShelf

private struct Fixture {
    let dir: URL
    let file: WorkspaceFile
    let doc: URL

    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ShelfStore-" + UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        file = WorkspaceFile(url:dir.appendingPathComponent("workspace.json"))
        doc = dir.appendingPathComponent("progress.md")
        try "收齐第一轮意见。".write(to:doc,atomically:true,encoding:.utf8)
    }
    func cleanup() { try? FileManager.default.removeItem(at:dir) }
    var project: Project { Project(name:"样本",sources:[Source(path:doc.path)]) }
}

@MainActor private func finish(_ store: Store) async throws {
    let deadline = ContinuousClock.now.advanced(by:.seconds(6))
    while store.busy && ContinuousClock.now < deadline {
        try await Task.sleep(for:.milliseconds(10))
    }
    try #require(!store.busy && store.failure == nil)
}

@MainActor @Test func savedProjectsReopenAndArchivedSourcesPause() async throws {
    let fx = try Fixture()
    defer { fx.cleanup() }
    let store = Store(file:fx.file)
    let project = fx.project
    store.save(project)
    try await finish(store)
    let first = try #require(store.current)
    #expect(first.summary == "收齐第一轮意见。")
    store.mark(first)
    store.filter(.unread)
    #expect(store.visible.isEmpty)
    store.filter(.all)
    store.update(project.id) { $0.archived = true }
    try "第二轮核对完毕。".write(to:fx.doc,atomically:true,encoding:.utf8)
    let reopened = Store(file:fx.file)
    try await finish(reopened)
    #expect(reopened.visible.isEmpty)
    reopened.filter(.archived)
    #expect(reopened.current?.summary == first.summary)
    reopened.update(project.id) { $0.archived = false }
    try await finish(reopened)
    reopened.filter(.unread)
    let latest = try #require(reopened.current)
    #expect(latest.summary == "第二轮核对完毕。")
    #expect(latest.trail.records.count == 2)
    reopened.mark(first)
    #expect(reopened.current?.trail.unread == true)
    reopened.mark(latest)
    #expect(reopened.visible.isEmpty)
    reopened.remove(project)
    #expect(try fx.file.load().workspace.projects.isEmpty)
    #expect(try String(contentsOf:fx.doc,encoding:.utf8) == "第二轮核对完毕。")
}

@MainActor @Test func demoCannotPolluteRealProjects() async throws {
    let fx = try Fixture()
    defer { fx.cleanup() }
    let store = Store(file:fx.file)
    let p = fx.project
    store.save(p)
    try await finish(store)
    let data = try Data(contentsOf:fx.file.url)
    store.startDemo()
    let example = try #require(store.current)
    #expect(example.id != p.id)
    store.mark(example)
    store.update(example.id) { $0.archived = true }
    #expect(try Data(contentsOf:fx.file.url) == data)
    store.load()
    try await finish(store)
    #expect(!store.demo && store.current?.id == p.id)
    #expect(store.entries.count == 1)
}

@MainActor @Test func readOnlyStateStopsAStaleSave() throws {
    let fx = try Fixture()
    defer { fx.cleanup() }
    let store = Store(file:fx.file)
    let other = Workspace(projects:[Project(name:"另一窗口")])
    let data = try fx.file.save(other,expecting:nil)
    store.save(fx.project)
    #expect(store.readOnly && store.failure != nil)
    #expect(try Data(contentsOf:fx.file.url) == data)
    store.load()
    #expect(!store.readOnly && store.current?.project.name == "另一窗口")
}

@MainActor @Test func switchingToDemoCancelsOldScans() async throws {
    let fx = try Fixture()
    defer { fx.cleanup() }
    let store = Store(file:fx.file)
    store.save(fx.project)
    store.startDemo()
    try await Task.sleep(for:.milliseconds(100))
    #expect(store.demo && !store.busy)
    #expect(store.entries.allSatisfy { $0.project.name != "样本" })
    #expect(try fx.file.load().workspace.projects.count == 1)
}
