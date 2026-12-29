import Foundation

public enum Stage: String, Codable, Sendable, CaseIterable {
    case tracking, decision, waiting, done
    public var label: String {
        switch self {
        case .tracking: "跟进中"
        case .decision: "待决定"
        case .waiting: "等回复"
        case .done: "已办结"
        }
    }
}

public enum Format: String, Codable, Sendable, CaseIterable {
    case auto, json, first, last, reference
    public var label: String {
        switch self {
        case .auto: "自动识别"
        case .json: "JSON 字段"
        case .first: "开头摘要"
        case .last: "末段进展"
        case .reference: "只看文件信息"
        }
    }
}

public struct Source: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var label: String
    public var path: String
    public var format: Format
    /// Optional comma-separated key paths, in presentation order.
    public var fields: String
    public init(id: UUID = UUID(), label: String = "", path: String, format: Format = .auto, fields: String = "") {
        self.id = id
        self.label = label
        self.path = path
        self.format = format
        self.fields = fields
    }
    public var displayName: String {
        label.trim.isEmpty ? (path as NSString).lastPathComponent : label.trim
    }
}

public struct Project: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var group: String
    public var owner: String?
    public var symbol: String
    public var stage: Stage
    public var note: String
    public var next: String
    public var thread: String
    public var starred: Bool
    public var archived: Bool
    public var sources: [Source]
    public var due: Date?
    public var edited: Date

    public init(id: UUID = UUID(), name: String, group: String = "", symbol: String = "folder",
                stage: Stage = .tracking, note: String = "", next: String = "", thread: String = "",
                starred: Bool = false, archived: Bool = false, sources: [Source] = [],
                due: Date? = nil, edited: Date = .now, owner: String? = nil) {
        self.id = id
        self.name = name
        self.group = group
        self.owner = owner
        self.symbol = symbol
        self.stage = stage
        self.note = note
        self.next = next
        self.thread = thread
        self.starred = starred
        self.archived = archived
        self.sources = sources
        self.due = due
        self.edited = edited
    }

    public var contact: String { owner?.trim ?? "" }
    public var section: String { group.trim.isEmpty ? "未分组" : group.trim }

    public var threadURL: URL? {
        guard let uuid = UUID(uuidString: thread.trim) else { return nil }
        return URL(string: "codex://threads/" + uuid.uuidString.lowercased())
    }

    public var validationError: String? {
        if name.trim.isEmpty { return "请填写项目名称。" }
        if !thread.trim.isEmpty && threadURL == nil { return "会话编号需为 UUID，也可以留空。" }
        let paths = sources.map { $0.path.trim }
        if paths.contains(where: { !$0.hasPrefix("/") && !$0.hasPrefix("~/") }) {
            return "资料需使用本机绝对路径或以 ~/ 开头。"
        }
        if paths.contains(where: { $0.hasPrefix("//") || $0.contains("\u{0000}") || $0.split(separator:"/").contains("..") }) {
            return "请直接选择资料所在路径，不能含 .. 或以 // 开头。"
        }
        for path in paths {
            let patterns = path.split(separator: "/").filter { $0.contains("*") }
            if patterns.count > 1 || patterns.contains(where: { $0 == "*" || $0.filter { $0 == "*" }.count > 1 }) {
                return "每条路径只支持一处带前缀或后缀的 *。"
            }
        }
        if sources.contains(where: { $0.fields.split(separator:",").count > 12 }) {
            return "每份 JSON 最多选择 12 个字段。"
        }
        if Set(paths).count != paths.count { return "同一份资料只需关联一次。" }
        if Set(sources.map(\.id)).count != sources.count { return "资料编号重复。" }
        return nil
    }
}

public struct Fact: Codable, Equatable, Sendable, Hashable {
    public var key: String
    public var value: String
    public init(_ key: String, _ value: String) { self.key = key; self.value = value }
}

public struct Reading: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var label: String
    public var path: String
    public var fingerprint: String
    public var modified: Date?
    public var summary: String
    public var next: String
    public var facts: [Fact]
    public var needsDecision: Bool
    public var issue: String?

    public init(source: Source, path: String, fingerprint: String, modified: Date? = nil,
                summary: String = "", next: String = "", facts: [Fact] = [],
                needsDecision: Bool = false, issue: String? = nil) {
        id = source.id
        label = source.displayName
        self.path = path
        self.fingerprint = fingerprint
        self.modified = modified
        self.summary = summary
        self.next = next
        self.facts = facts
        self.needsDecision = needsDecision
        self.issue = issue
    }

    public var excerpt: String {
        if let issue { return issue }
        if !summary.isEmpty { return summary }
        if !facts.isEmpty { return facts.map { $0.key + " " + $0.value }.joined(separator: " · ") }
        return (path as NSString).lastPathComponent
    }

    public func equivalent(to other: Reading) -> Bool {
        id == other.id && path == other.path && fingerprint == other.fingerprint &&
        summary == other.summary && next == other.next && facts == other.facts &&
        issue == other.issue && needsDecision == other.needsDecision
    }
}

public struct Snapshot: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var at: Date
    public var readings: [Reading]
    public init(readings: [Reading], at: Date = .now) {
        self.id = UUID()
        self.at = at
        self.readings = readings
    }
    public var modified: Date? { readings.compactMap(\.modified).max() }
    public var needsDecision: Bool { readings.contains(where: \.needsDecision) }
    public var hasIssue: Bool { readings.contains { $0.issue != nil } }
    public var summary: String {
        let usable = readings.filter { $0.issue == nil }
        let lead = usable.first { !$0.fingerprint.hasPrefix("meta:") && (!$0.summary.isEmpty || !$0.facts.isEmpty) }
        return lead?.excerpt ?? usable.first?.excerpt ?? readings.first?.excerpt ?? ""
    }
    public var actionSource: Reading? { readings.first { !$0.next.isEmpty && $0.issue == nil } }
    public var next: String { actionSource?.next ?? "" }
    /// Compare explicit fields within one record. Dates do not establish which instruction is valid.
    public var versionNote: String? {
        for r in readings where r.issue == nil {
            guard let current = r.facts.first(where: { $0.key == "当前版本" })?.value,
                  let platform = r.facts.first(where: { $0.key == "平台版本" })?.value,
                  !current.isEmpty, !platform.isEmpty, current != platform else { continue }
            return "当前版本 \(current)，平台记录 \(platform)。请先核对两版的回执。"
        }
        return nil
    }
    public var newerThanAction: Reading? {
        guard let origin = actionSource, let time = origin.modified else { return nil }
        return readings.filter {
            $0.id != origin.id && $0.issue == nil && !$0.fingerprint.hasPrefix("meta:") &&
            ($0.modified ?? .distantPast) > time
        }.max { ($0.modified ?? .distantPast) < ($1.modified ?? .distantPast) }
    }
    public func differs(from prior: Snapshot) -> Bool {
        if readings.count != prior.readings.count { return true }
        return readings.contains { r in
            !prior.readings.contains { $0.equivalent(to: r) }
        }
    }
}

public struct Trail: Codable, Equatable, Sendable {
    public var records: [Snapshot] = []
    public var seen: Snapshot?
    public init() {}
    public var latest: Snapshot? { records.first }
    public var unread: Bool {
        guard let latest, !latest.readings.isEmpty else { return false }
        guard let seen else { return true }
        return latest.differs(from: seen)
    }
    public mutating func markSeen(_ flag: Bool) { seen = flag ? latest : nil }

    public mutating func observe(_ next: Snapshot) {
        if let prior = latest, !next.differs(from: prior) {
            // Mere changes to metadata don't produce a second entry.
            records[0].readings = next.readings
        } else {
            records.insert(next, at: 0)
            if records.count > 12 { records.removeLast(records.count - 12) }
        }
    }
}

public struct Workspace: Codable, Equatable, Sendable {
    public var schema = 1
    public var projects: [Project]
    public var trails: [String: Trail] = [:]
    public init(projects: [Project] = []) { self.projects = projects }

    public subscript(_ id: UUID) -> Trail {
        get { trails[id.uuidString] ?? Trail() }
        set { trails[id.uuidString] = newValue }
    }
    public mutating func remove(_ id: UUID) {
        projects.removeAll { $0.id == id }
        trails[id.uuidString] = nil
    }
    public mutating func update(_ project: Project) {
        if let idx = projects.firstIndex(where: { $0.id == project.id }) {
            let removed = Set(projects[idx].sources.compactMap { old -> UUID? in
                let keep = project.sources.contains {
                    $0.id == old.id && $0.path == old.path && $0.format == old.format && $0.fields == old.fields
                }
                return keep ? nil : old.id
            })
            if !removed.isEmpty {
                // Forget detached source data, including its copies in history.
                var trail = self[project.id]
                for i in trail.records.indices {
                    trail.records[i].readings.removeAll { removed.contains($0.id) }
                }
                trail.seen?.readings.removeAll { removed.contains($0.id) }
                trail.records.removeAll { $0.readings.isEmpty }
                if trail.seen?.readings.isEmpty == true { trail.seen = nil }
                self[project.id] = trail
            }
            projects[idx] = project
        } else {
            projects.append(project)
        }
    }
}

public extension String {
    var trim: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    func short(_ limit: Int) -> String { count > limit ? String(prefix(limit)) + "…" : self }
}
