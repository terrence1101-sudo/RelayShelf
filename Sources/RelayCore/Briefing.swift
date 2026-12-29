import Foundation

/// Text only. The caller decides whether to copy a preview to the system clipboard.
public enum Briefing {
    public static func make(entries: [Entry], refreshed: Date?) -> String {
        var lines = ["【跟进简报】共 \(entries.count) 项"]
        if let refreshed { lines.append("最近核对　" + ClockText.stamp(refreshed) + " 北京时间") }
        let decisions = entries.filter(\.decision).count
        let issues = entries.filter(\.issue).count
        let unread = entries.filter(\.trail.unread).count
        lines.append("待决定 \(decisions)　资料异常 \(issues)　未读 \(unread)")
        for (index, entry) in entries.enumerated() {
            let p = entry.project
            let name = TextTools.clean([p.section, p.name, p.contact].filter { !$0.isEmpty }.joined(separator:" / "))
            let status = p.archived ? "归档 · " + entry.stage.label : entry.stage.label
            lines.append("\n\(index + 1). \(name)　〔\(status)〕")
            if let modified = entry.current?.modified {
                lines.append("资料修改　" + ClockText.stamp(modified) + " 北京时间")
            }
            let versions = entry.current?.readings.flatMap { reading in
                reading.facts.filter { $0.key.contains("版本") || $0.key.lowercased().contains("version") }
                    .map { $0.key + " " + $0.value }
            } ?? []
            if !versions.isEmpty { lines.append(TextTools.clean(versions.prefix(4).joined(separator:"　"))) }
            lines.append("进展　" + TextTools.clean(entry.summary).short(180))
            if !entry.next.isEmpty && entry.next != entry.summary {
                lines.append("下一步　" + TextTools.clean(entry.next).short(180))
            }
            for warning in entry.warnings { lines.append("提醒　" + TextTools.clean(warning)) }
            if let due = p.due { lines.append("复查　" + ClockText.stamp(due,"yyyy-MM-dd")) }
            for r in entry.current?.readings ?? [] {
                if let issue = r.issue { lines.append("待核实　" + TextTools.clean(r.label + " · " + issue)) }
            }
        }
        lines.append("\n以上为本机记录，平台状态和在途任务请以原件为准。这份简报不构成授权。")
        return lines.joined(separator:"\n")
    }
}
