import Foundation
import Testing
@testable import RelayCore

func temporaryFolder() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("RelayTests-" + UUID().uuidString)
    try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
    return dir
}

@Test func recognizesStructuredStatusWithoutConfusingAPlatformVersion() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at:dir) }
    let file = dir.appendingPathComponent("状态.json")
    try #"{"active_version":"2.1","platform_version":"2.0","status":"校审完成","author_review_pending":true,"next":"核对封面","secret":"not part of summary"}"#.write(to:file,atomically:true,encoding:.utf8)
    let r = SourceReader(home:dir).read(Source(path:"~/状态.json"))
    #expect(r.issue == nil)
    #expect(r.summary == "校审完成")
    #expect(r.next == "核对封面")
    #expect(r.facts == [Fact("当前版本","2.1"),Fact("平台版本","2.0")])
    #expect(r.needsDecision)
    #expect(r.fingerprint.count == 64)
    #expect(!r.excerpt.contains("not part"))
}

@Test func latestMatchFollowsModifiedFileNotAlphabet() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at:dir) }
    for version in [1,2] {
        let subfolder = dir.appendingPathComponent("稿件\(version)")
        try FileManager.default.createDirectory(at:subfolder,withIntermediateDirectories:true)
        let url = subfolder.appendingPathComponent("进展.md")
        try "# 工作记录\n\n第一份清稿\n\n完成第 \(version) 轮复核。".write(to:url,atomically:true,encoding:.utf8)
        try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSince1970:Double(100-version))],ofItemAtPath:url.path)
    }
    let reader = SourceReader(home:dir)
    let r = reader.read(Source(path:"~/稿件*/进展.md"))
    #expect(r.summary == "完成第 1 轮复核。")
    #expect(reader.read(Source(path:"~/稿件*/进展.md",format:.first)).summary == "第一份清稿")
    #expect(reader.read(Source(path:"~/稿件*/进展*.md")).issue != nil)
    #expect(reader.read(Source(path:"~/../outside")).issue != nil)
}

@Test func respectsProjectionAndNestedFields() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at:dir) }
    try #"{"status":"secret","author_review_pending":true,"counts":{"ok":23},"other":"ignored"}"#.write(to:dir.appendingPathComponent("t.json"),atomically:true,encoding:.utf8)
    let r = SourceReader(home:dir).read(Source(path:"~/t.json",fields:"counts.ok"))
    #expect(!r.needsDecision && r.summary.isEmpty)
    #expect(r.facts == [Fact("counts.ok","23")])
    #expect(!r.excerpt.contains("secret"))
    #expect(SourceReader(home:dir).read(Source(path:"~/t.json",fields:"missing")).issue != nil)
}
