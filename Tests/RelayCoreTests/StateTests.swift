import Foundation
import Testing
@testable import RelayCore

private let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)

private func record(_ doc: Source, _ number: Int, offset: TimeInterval = 0) -> Snapshot {
    let date = fixedDate.addingTimeInterval(offset)
    return Snapshot(readings: [Reading(source:doc,path:doc.path,fingerprint:"test-\(number)",modified:date,
        summary:"进展 \(number)",next:"校对封面",facts:[Fact("版本","R\(number)")])],at:date)
}

@Test func tracksChangesFromSeenAcrossRefreshesAndBoundsHistory() throws {
    var trail = Trail()
    let doc = Source(path:"/Example/test.json")
    #expect(!trail.unread)
    trail.observe(record(doc,1))
    #expect(trail.unread)
    trail.markSeen(true)
    trail.observe(record(doc,1,offset:10))
    #expect(!trail.unread)
    #expect(trail.records.count == 1)
    #expect(trail.latest?.modified == fixedDate.addingTimeInterval(10))
    for i in 2...20 { trail.observe(record(doc,i,offset:Double(i+10))) }
    #expect(trail.records.count == 12)
    #expect(trail.unread)
    let previous = try #require(trail.seen)
    let latest = try #require(trail.latest)
    let changes = latest.changes(since:previous)
    #expect(changes.contains { $0.before == "R1" && $0.after == "R20" })
    trail.observe(record(doc,1))
    #expect(!trail.unread)
    trail.markSeen(false)
    #expect(trail.unread)
}

@Test func identifiesMissingAndRestoredDocuments() {
    let doc = Source(path:"/Example/test.json")
    let good = record(doc,1)
    let broken = Snapshot(readings:[Reading(source:doc,path:doc.path,fingerprint:"missing",issue:"找不到文档")])
    #expect(broken.hasIssue)
    #expect(broken.changes(since:good).first?.after == "找不到文档")
    #expect(good.changes(since:broken).first?.after == "恢复可读")
    let e = Entry(Project(name:"一号"),Trail())
    #expect(!e.matches(.issue))
    var trail = Trail()
    trail.observe(broken)
    #expect(Entry(e.project,trail).matches(.issue))
}

@Test func dropsRemovedSourceHistoryAndKeepsOtherEvidence() throws {
    let a = Source(path:"/Example/alpha.json")
    let b = Source(path:"/Example/beta.json")
    var p = Project(name:"两份资料",sources:[a,b])
    var space = Workspace(projects:[p])
    let current = Snapshot(readings: record(a,1).readings + record(b,2).readings)
    space[p.id].observe(current)
    space[p.id].markSeen(true)
    #expect(!Snapshot(readings:current.readings.reversed()).differs(from:current))
    p.sources = [b]
    space.update(p)
    #expect(space[p.id].seen?.readings.map(\.id) == [b.id])
    #expect(space[p.id].latest?.readings.map(\.id) == [b.id])
    #expect(!space[p.id].unread)
    p.sources[0].fields = "counts.ok"
    space.update(p)
    #expect(space[p.id].records.isEmpty && space[p.id].seen == nil)
    space.remove(p.id)
    #expect(space.projects.isEmpty && space.trails.isEmpty)
}

@Test func searchAndBriefingUseOnlySelectedProjects() throws {
    let a = Source(label:"校对单",path:"/Example/notes.md")
    var p = Project(name:"书店",group:"春季",stage:.waiting,starred:true,sources:[a],owner:"编辑部")
    var trail = Trail()
    var snapshot = record(a,3)
    snapshot.readings[0].needsDecision = true
    trail.observe(snapshot)
    let entry = Entry(p,trail)
    #expect(entry.matches(.starred))
    #expect(entry.matches(.group("春季"),text:"书店 R3 编辑部"))
    #expect(entry.matches(.decision,text:"r3 校对"))
    #expect(!entry.matches(.all,text:"R3 R2"))
    #expect(!entry.handoff().contains(a.path))
    #expect(entry.handoff(includePaths:true).contains(a.path))
    let brief = Briefing.make(entries:[entry],refreshed:fixedDate)
    #expect(brief.contains("编辑部") && brief.contains("R3") && brief.contains("待决定 1"))
    #expect(!brief.contains(a.path))
    p.archived = true
    #expect(Entry(p,trail).matches(.archived))
    #expect(!Entry(p,trail).matches(.all))
    #expect(!Entry(p,trail).matches(.decision))
}

@Test func localDatesAndValidation() {
    let utc = Date(timeIntervalSince1970: 16*3600)
    #expect(ClockText.stamp(utc) == "1970-01-02 00:00")
    var p = Project(name:"临时",due:Date.distantPast)
    #expect(Entry(p,Trail()).matches(.due))
    p.stage = .done
    #expect(!Entry(p,Trail()).matches(.due))
    p.thread = "https://invalid.example"
    #expect(p.validationError != nil && p.threadURL == nil)
    p.thread = UUID().uuidString
    #expect(p.threadURL?.host == "threads")
    for path in ["relative","//remote/share","~/../skip","~/Docs/*","~/dates*/name*.md"] {
        p.sources = [Source(path:path)]
        #expect(p.validationError != nil)
    }
    p.sources = [Source(path:"~/Docs/notes*.md")]
    #expect(p.validationError == nil)
    p.sources.append(Source(path:"~/Docs/notes*.md"))
    #expect(p.validationError != nil)
}

@Test func saveReloadAndStaleWriterProtection() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at:dir) }
    let file = WorkspaceFile(url:dir.appendingPathComponent("store/workspace.json"))
    let empty = try file.load()
    #expect(empty.data == nil)
    let doc = Source(path:"/Example/one.json")
    let p = Project(name:"一号",sources:[doc],edited:fixedDate,owner:"编辑")
    var ws = Workspace(projects:[p])
    ws[p.id].observe(record(doc,1))
    ws[p.id].markSeen(true)
    let first = try file.save(ws,expecting:nil)
    #expect(try file.load().workspace == ws)
    ws[p.id].observe(record(doc,2))
    let second = try file.save(ws,expecting:first)
    #expect(try Data(contentsOf:file.backup) == first)
    #expect(try file.load().workspace[p.id].unread)
    #expect(throws: WorkspaceError.self) { try file.save(Workspace(),expecting:first) }
    #expect(try Data(contentsOf:file.url) == second)
    for url in [file.url,file.backup] {
        let attrs = try FileManager.default.attributesOfItem(atPath:url.path)
        #expect(attrs[.posixPermissions] as? Int == 0o600)
    }
    try Data("broken".utf8).write(to:file.url)
    #expect(throws:WorkspaceError.self) { try file.load() }
    #expect(throws:WorkspaceError.self) { try file.save(ws,expecting:second) }
    #expect(try Data(contentsOf:file.url) == Data("broken".utf8))
    try FileManager.default.removeItem(at:file.url)
    #expect(throws:WorkspaceError.self) { try file.load() }
}

@Test func malformedOrDuplicateWorkspaceDoesNotOverwriteGoodData() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at:dir) }
    let file = WorkspaceFile(url:dir.appendingPathComponent("data.json"))
    let p = Project(name:"旧版")
    let previous = try file.save(Workspace(projects:[p]),expecting:nil)
    var invalid = Workspace()
    invalid.schema = 10
    #expect(throws:WorkspaceError.self) { try file.save(invalid,expecting:previous) }
    #expect(throws:WorkspaceError.self) { try file.save(Workspace(projects:[p,p]),expecting:previous) }
    #expect(try Data(contentsOf:file.url) == previous)
}
