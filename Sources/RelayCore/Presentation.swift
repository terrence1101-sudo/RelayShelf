import Foundation

public struct Change: Equatable, Sendable {
    public var title: String
    public var before: String
    public var after: String
    public init(_ title: String, _ before: String, _ after: String) {
        self.title = title
        self.before = before
        self.after = after
    }
}

public extension Snapshot {
    func changes(since old: Snapshot) -> [Change] {
        var changes: [Change] = []
        for r in readings {
            guard let p = old.readings.first(where: { $0.id == r.id }) else {
                changes.append(Change(r.label, "新增资料", r.excerpt))
                continue
            }
            if p.equivalent(to: r) { continue }
            let count = changes.count
            func pair(_ detail: String, _ before: String, _ after: String) {
                if before != after {
                    changes.append(Change(r.label + " · " + detail, before.isEmpty ? "—" : before, after.isEmpty ? "—" : after))
                }
            }
            if let issue = r.issue ?? p.issue {
                pair("读取",p.issue ?? "可读取",r.issue ?? "恢复可读")
                if r.issue == issue { continue }
            }
            pair("摘要",p.summary,r.summary)
            pair("下一步",p.next,r.next)
            pair("待决定",p.needsDecision ? "是" : "否",r.needsDecision ? "是" : "否")
            var processed: Set<String> = []
            for f in r.facts + p.facts where processed.insert(f.key).inserted {
                pair(f.key, p.facts.first { $0.key == f.key }?.value ?? "", r.facts.first { $0.key == f.key }?.value ?? "")
            }
            if p.path != r.path {
                pair("位置",p.path,r.path)
            }
            if changes.count == count {
                let label = r.fingerprint.hasPrefix("meta:") ? "文件信息" : "内容摘要值"
                changes.append(Change(r.label + " · " + label,String(p.fingerprint.prefix(20)),String(r.fingerprint.prefix(20))))
            }
        }
        for r in old.readings where !readings.contains(where: { $0.id == r.id }) {
            changes.append(Change(r.label, r.excerpt, "资料已移出"))
        }
        return changes
    }
}

public enum Scope: Hashable, Sendable {
    case all, unread, decision, starred, issue, due, archived, group(String)
    public var name: String {
        switch self {
        case .all: "全部项目"
        case .unread: "未读更新"
        case .decision: "待我决定"
        case .starred: "星标"
        case .issue: "资料异常"
        case .due: "到期复查"
        case .archived: "归档"
        case .group(let group): group
        }
    }
}

public enum ClockText {
    public static var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return cal
    }
    public static func stamp(_ date: Date, _ format: String = "yyyy-MM-dd HH:mm") -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.timeZone = calendar.timeZone
        fmt.dateFormat = format
        return fmt.string(from: date)
    }
}

public struct Entry: Identifiable, Sendable {
    public let project: Project
    public let trail: Trail
    public var id: UUID { project.id }
    public init(_ project: Project, _ trail: Trail) {
        self.project = project
        self.trail = trail
    }
    public var current: Snapshot? { trail.latest }
    public var updated: Date { current?.modified ?? project.edited }
    public var decision: Bool { project.stage == .decision || current?.needsDecision == true }
    public var issue: Bool { current?.hasIssue == true }
    public var stage: Stage { decision ? .decision : project.stage }
    public var summary: String {
        let excerpt = current?.summary ?? ""
        if !excerpt.isEmpty { return excerpt }
        if !project.note.trim.isEmpty { return project.note }
        return project.next.trim.isEmpty ? "还没有进展记录" : project.next
    }
    public var next: String { project.next.trim.isEmpty ? current?.next ?? "" : project.next }
    public var warnings: [String] {
        var lines = [String]()
        if let note = current?.versionNote { lines.append(note) }
        if project.next.trim.isEmpty, let newer = current?.newerThanAction {
            lines.append("「\(newer.label)」比这条待办更新，请先查看。")
        }
        return lines
    }
    public var isDue: Bool {
        guard let date = project.due, stage != .done else { return false }
        return ClockText.calendar.compare(date, to: Date(), toGranularity: .day) != .orderedDescending
    }
    public func matches(_ scope: Scope, text: String = "") -> Bool {
        guard project.archived == (scope == .archived) else { return false }
        switch scope {
        case .all,.archived: break
        case .unread: guard trail.unread else { return false }
        case .decision: guard decision else { return false }
        case .issue: guard issue else { return false }
        case .due: guard isDue else { return false }
        case .starred: guard project.starred else { return false }
        case .group(let group): guard project.section == group else { return false }
        }
        guard !text.trim.isEmpty else { return true }
        let docs = current?.readings.flatMap { [$0.label,$0.path,$0.excerpt,$0.next] + $0.facts.flatMap { [$0.key,$0.value] } } ?? []
        let haystack = ([project.name,project.section,project.contact,stage.label,project.note,next] + docs).joined(separator:" ")
        return text.split(whereSeparator: \.isWhitespace).allSatisfy { haystack.localizedStandardContains(String($0)) }
    }

    public func handoff(includePaths: Bool = false) -> String {
        var parts = ["【\(TextTools.clean(project.section)) / \(TextTools.clean(project.name))】", "本地跟进状态　" + stage.label]
        if !project.contact.isEmpty { parts.append("跟进人　" + TextTools.clean(project.contact)) }
        if project.archived { parts.append("已归档，资料暂停刷新") }
        if let due = project.due { parts.append("复查日期　" + ClockText.stamp(due, "yyyy-MM-dd") + " 北京时间") }
        for warning in warnings { parts.append("提醒　" + TextTools.clean(warning)) }
        for r in current?.readings ?? [] {
            let stamp = r.modified.map { " · " + ClockText.stamp($0) + " 北京时间" } ?? ""
            parts.append("\n\(TextTools.clean(r.label))\(stamp)")
            if let reason = r.issue { parts.append("待核实　" + reason) }
            else {
                if !r.summary.isEmpty { parts.append(TextTools.clean(r.summary)) }
                for fact in r.facts { parts.append("\(TextTools.clean(fact.key))　\(TextTools.clean(fact.value))") }
                if !r.next.isEmpty { parts.append("记录中的下一步　" + TextTools.clean(r.next)) }
                if r.needsDecision { parts.append("资料中标有待确认事项") }
                if !r.fingerprint.hasPrefix("meta:") { parts.append("SHA-256　" + r.fingerprint) }
            }
            if includePaths && !r.path.isEmpty { parts.append("资料位置　" + r.path) }
        }
        if !project.note.trim.isEmpty { parts.append("\n我的备注　" + TextTools.clean(project.note)) }
        if !project.next.trim.isEmpty { parts.append("待办　" + TextTools.clean(project.next)) }
        parts.append("\n以上为本地记录。请先核实原件和在途任务，避免重复处理。本条不增加发布、外发或付费权限。")
        return parts.joined(separator:"\n")
    }
}

public extension Workspace {
    var entries: [Entry] {
        projects.map { Entry($0, self[$0.id]) }.sorted {
            if $0.project.starred != $1.project.starred { return $0.project.starred }
            if $0.decision != $1.decision { return $0.decision }
            if $0.isDue != $1.isDue { return $0.isDue }
            if $0.updated != $1.updated { return $0.updated > $1.updated }
            return $0.project.name.localizedStandardCompare($1.project.name) == .orderedAscending
        }
    }
}
