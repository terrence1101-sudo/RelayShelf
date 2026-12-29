import Testing
import Foundation
@testable import RelayCore

@Test func compareOnlyKnownVersionsFromOneSource() {
    let a = Source(label:"进展表",path:"/Example/table.json")
    let b = Source(label:"新记录",path:"/Example/log.md")
    let first = Reading(source:a,path:a.path,fingerprint:"1",modified:Date(timeIntervalSince1970:10),
                        next:"旧待办",facts:[Fact("当前版本","B"),Fact("平台版本","A")])
    var newer = Reading(source:b,path:b.path,fingerprint:"2",modified:Date(timeIntervalSince1970:11),summary:"新进展")
    let p = Project(name:"比对",sources:[a,b])
    var trail = Trail()
    trail.observe(Snapshot(readings:[newer,first]))
    let entry = Entry(p,trail)
    #expect(entry.warnings.count == 2)
    #expect(entry.handoff().contains("新记录") && entry.handoff().contains("平台记录 A"))
    #expect(Briefing.make(entries:[entry],refreshed:nil).contains("比这条待办更新"))
    newer.fingerprint = "meta:date"
    var isolated = first
    isolated.facts.removeLast()
    newer.facts = [Fact("平台版本","C")]
    let unrelated = Snapshot(readings:[newer,isolated])
    #expect(unrelated.newerThanAction == nil)
    #expect(unrelated.versionNote == nil)
}

@Test func invalidSnapshotCannotBeAttachedToAnotherProject() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at:dir) }
    let file = WorkspaceFile(url:dir.appendingPathComponent("workspace.json"))
    let source = Source(label:"旧资料",path:"/Example/data.json")
    let p = Project(name:"新项目")
    var ws = Workspace(projects:[p])
    ws[p.id].observe(Snapshot(readings:[Reading(source:source,path:source.path,fingerprint:"value")]))
    #expect(throws:WorkspaceError.self) { try file.save(ws,expecting:nil) }
    #expect(!FileManager.default.fileExists(atPath:file.url.path))
}
