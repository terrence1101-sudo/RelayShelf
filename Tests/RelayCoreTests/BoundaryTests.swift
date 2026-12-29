import Foundation
import Testing
@testable import RelayCore

@Test func failuresAreSeparatedAndDoNotChangeOriginals() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at:dir) }
    let reader = SourceReader(home:dir)
    let fixtures: [(String,Data)] = [
        ("invalid.json",Data("{bad".utf8)),
        ("binary.txt",Data([0,128])),
        ("larger.md",Data(repeating:65,count:SourceReader.limit + 1)),
        ("blank.txt",Data())
    ]
    var issues = Set<String>()
    for (name,data) in fixtures {
        let file = dir.appendingPathComponent(name)
        try data.write(to:file)
        let bad = reader.read(Source(path:file.path))
        issues.insert(try #require(bad.issue))
        let metadata = reader.read(Source(path:file.path,format:.reference))
        #expect(metadata.issue == nil && metadata.fingerprint.hasPrefix("meta:"))
        #expect(try Data(contentsOf:file) == data)
    }
    #expect(issues.count == fixtures.count)
    let url = dir.appendingPathComponent("alias.md")
    try FileManager.default.createSymbolicLink(at:url,withDestinationURL:dir.appendingPathComponent("larger.md"))
    #expect(reader.read(Source(path:url.path,format:.reference)).issue != nil)
    #expect(reader.read(Source(path:"~/absent.json")).issue != nil)
    #expect(reader.read(Source(path:"~/absent*.json")).issue != nil)
    #expect(reader.read(Source(path:dir.path)).issue == nil)
}

@Test func projectionAndCopyLimitSensitiveText() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at:dir) }
    let test = #"{"value":{"next":"找回原件","done":"完成核查"},"api_key":"hidden_key","token":"hidden_token","password":"hidden_word","unknown":"hidden_value"}"#
    try test.write(to:dir.appendingPathComponent("data.json"),atomically:true,encoding:.utf8)
    let source = Source(path:"~/data.json",fields:"value.done,value.next,api_key,password,token")
    let p = Project(name:"春册",note:"account@example.test 密码=hidden_note",sources:[source])
    let snapshot = SourceReader(home:dir).scan(p)
    #expect(snapshot.summary == "完成核查" && snapshot.next == "找回原件")
    #expect(snapshot.readings.first?.facts.isEmpty == true)
    var trail = Trail()
    trail.observe(snapshot)
    let handoff = Entry(p,trail).handoff()
    #expect(!handoff.contains("hidden_"))
    #expect(!handoff.contains("account@example"))
    #expect(!handoff.contains(dir.path))
    let cleaned = TextTools.clean("查看[说明](https://example.test/doc) 和 ~/Documents/sample.md，编号 " + UUID().uuidString)
    #expect(cleaned.contains("说明") && !cleaned.contains("example.test") && !cleaned.contains("sample.md"))
}

@Test func changeInUnselectedFieldStillHasAnEvidenceChange() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at:dir) }
    let doc = dir.appendingPathComponent("notes.json")
    let p = Project(name:"项目",sources:[Source(path:doc.path,fields:"status")])
    let reader = SourceReader()
    try #"{"status":"ok","count":1}"#.write(to:doc,atomically:true,encoding:.utf8)
    let previous = reader.scan(p)
    try #"{"status":"ok","count":2}"#.write(to:doc,atomically:true,encoding:.utf8)
    let now = reader.scan(p)
    #expect(now.summary == previous.summary)
    #expect(now.differs(from:previous))
    #expect(now.changes(since:previous).count == 1)
}

@Test func sourceReplacementWithIdenticalContentsIsIdentified() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at:dir) }
    let doc = dir.appendingPathComponent("note1.md")
    try "# 题头\n今天完成新校样。\n\n记录组 • Example".write(to:doc,atomically:true,encoding:.utf8)
    let reader = SourceReader(home:dir)
    let p = Project(name:"项目",sources:[Source(path:"~/note*.md")])
    let previous = reader.scan(p)
    #expect(previous.summary == "今天完成新校样。")
    try FileManager.default.moveItem(at:doc,to:dir.appendingPathComponent("note2.md"))
    let latest = reader.scan(p)
    #expect(latest.changes(since:previous).first?.title.hasSuffix("位置") == true)
}
