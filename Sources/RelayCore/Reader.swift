import Foundation
import CryptoKit
import Darwin

public enum TextTools {
    static func replace(_ input: String, _ pattern: String, _ replacement: String) -> String {
        input.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }

    /// Defensive display filter, not a promise of anonymisation. Raw documents are never cached.
    public static func clean(_ raw: String) -> String {
        var s = String(raw.prefix(4096))
        s = replace(s, #"\[([^\]]{1,150})\]\([^\r\n)]{1,1200}\)"#, "$1")
        s = replace(s, #"(?i)(?:https?|file|codex)://[^\s，。；、）\]]+"#, "〔链接〕")
        s = replace(s, #"(?:/Users/|/home/|~/|[A-Za-z]:\\)[^\s，。；、）\]]+"#, "〔路径〕")
        s = replace(s, #"(?i)(?:bearer\s+|(?:password|secret|access[_-]?token|api[_-]?key|密码|密钥|令牌)\s*[:=：]\s*)[^\s，；。]+"#, "〔已隐藏〕")
        s = replace(s, #"(?i)\b(?:github_pat_|gh[pousr]_|sk-)[A-Za-z0-9_\-]{10,}"#, "〔已隐藏〕")
        s = replace(s, #"[a-zA-Z0-9._%+\-]+@[a-zA-Z0-9.\-]+\.[A-Za-z]{2,}"#, "〔邮箱〕")
        s = replace(s, #"(?i)\b[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\b|\b[a-f0-9]{32,}\b|[0-9]{11,}"#, "〔编号〕")
        s = replace(s, #"\s+"#, " ")
        return s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "\u{0000}", with: "").trim
    }

    static func paragraph(_ value: String, first: Bool) -> String {
        let lines = value.split(whereSeparator: \.isNewline)
        for raw in (first ? lines : Array(lines.reversed())) {
            let line = String(raw).trim
            if line.count < 5 || line.hasPrefix("#") || line.hasPrefix("```") ||
                (line.count < 42 && line.contains(" • ")) ||
                line.hasPrefix("<!--") || line.hasPrefix("~~~") || line.hasPrefix("＃") ||
                line.hasPrefix("---") || line.hasPrefix("|") || line.hasPrefix("===") { continue }
            let s = clean(line)
            if !s.isEmpty { return s.short(420) }
        }
        return clean(value).short(420)
    }
}

public struct SourceReader: Sendable {
    public static let limit = 2_097_152
    private let home: URL
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.home = home
    }
    private struct Failure: Error {
        let text: String
        init(_ text: String) { self.text = text }
    }

    /// Support one wildcard in one path component. No recursive filesystem walks.
    private func resolve(_ raw: String) throws -> URL {
        let fm = FileManager.default
        let path = raw.trim
        guard path.hasPrefix("~/") || path.hasPrefix("/"),
              !path.contains("\u{0000}"), !path.hasPrefix("//"),
              !path.split(separator: "/").contains("..") else { throw Failure("请选择本机资料路径") }
        let full = path.hasPrefix("~/") ? home.appendingPathComponent(String(path.dropFirst(2))) : URL(fileURLWithPath: path)
        let parts = full.pathComponents
        guard let idx = parts.firstIndex(where: { $0.contains("*") }) else { return full }
        let pattern = parts[idx].split(separator: "*", omittingEmptySubsequences: false)
        guard idx >= 2, pattern.count == 2, parts[idx] != "*",
              !parts.dropFirst(idx + 1).contains(where: { $0.contains("*") }) else {
            throw Failure("只支持一处带前缀或后缀的 *")
        }
        let parent = URL(fileURLWithPath: NSString.path(withComponents: Array(parts.prefix(idx))))
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .contentModificationDateKey]
        let entries = try fm.contentsOfDirectory(at: parent, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        guard entries.count <= 10_000 else { throw Failure("资料目录太大，请缩小范围") }
        var hits = [(url: URL, date: Date)]()
        for entry in entries {
            let name = entry.lastPathComponent
            guard name.hasPrefix(pattern[0]), name.hasSuffix(pattern[1]),
                  name.count >= pattern[0].count + pattern[1].count,
                  (try? entry.resourceValues(forKeys: keys).isSymbolicLink) == false else { continue }
            let file = parts.dropFirst(idx + 1).reduce(entry) { $0.appendingPathComponent($1) }
            guard let props = try? file.resourceValues(forKeys: keys), props.isSymbolicLink == false,
                  let date = props.contentModificationDate else { continue }
            hits.append((file, date))
        }
        guard let match = hits.max(by: { $0.date == $1.date ? $0.url.path < $1.url.path : $0.date < $1.date }) else {
            throw Failure("没有找到匹配的本地文件")
        }
        return match.url
    }

    private func contents(_ file: URL) throws -> Data {
        let fd = open(file.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { throw Failure("文件不可读，请检查权限") }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw Failure("请使用普通文件")
        }
        guard info.st_size <= Self.limit else { throw Failure("超过 2 MB，可改用「只看文件信息」") }
        let data = try handle.read(upToCount: Self.limit + 1) ?? Data()
        guard data.count == Int(info.st_size) else { throw Failure("文件正在变化，请稍后刷新") }
        guard !data.isEmpty else { throw Failure("文件内容为空") }
        return data
    }

    public func read(_ source: Source) -> Reading {
        var path = ""
        var modified: Date?
        do {
            let file = try resolve(source.path)
            path = file.path
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey,
                                              .fileSizeKey, .contentModificationDateKey, .isUbiquitousItemKey,
                                              .ubiquitousItemDownloadingStatusKey, .volumeIsLocalKey]
            let props = try file.resourceValues(forKeys: keys)
            guard props.isSymbolicLink != true else { throw Failure("请关联原文件，跳过符号链接") }
            guard props.volumeIsLocal != false else { throw Failure("跳过非本机卷") }
            modified = props.contentModificationDate
            let suffix = file.pathExtension.lowercased()
            let isFolder = props.isDirectory == true
            let mode: Format
            if source.format == .auto {
                mode = isFolder ? .reference : (suffix == "json" ? .json : (["md", "txt", "log", "markdown"].contains(suffix) ? .last : .reference))
            } else {
                mode = source.format
            }
            guard isFolder || props.isRegularFile == true else { throw Failure("资料不是普通文件或目录") }
            if mode == .reference {
                let size = Int64(props.fileSize ?? 0)
                let stamp = "meta:\(modified?.timeIntervalSince1970 ?? 0):\(size)"
                let fact = isFolder ? Fact("类型","文件夹") : Fact("大小",ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                return Reading(source: source, path: path, fingerprint: stamp, modified: modified,
                               summary: file.lastPathComponent, facts: [fact])
            }
            guard !isFolder else { throw Failure("文件夹请选择「只看文件信息」") }
            if props.isUbiquitousItem == true && props.ubiquitousItemDownloadingStatus != .current {
                throw Failure("此文件尚未下载到本机")
            }
            let data = try contents(file)
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            var result = Reading(source: source, path: path, fingerprint: digest, modified: modified)
            switch mode {
            case .json:
                try parse(data, into: &result, fields: source.fields)
            case .first, .last:
                guard let raw = String(data: data, encoding: .utf8), !raw.contains("\u{0000}") else {
                    throw Failure("请使用 UTF-8 文本或只看文件信息")
                }
                result.summary = TextTools.paragraph(raw, first: mode == .first)
                if result.summary.isEmpty { throw Failure("没有可读段落") }
            case .auto, .reference: break
            }
            return result
        } catch {
            let issue = (error as? Failure)?.text ?? "找不到资料或没有访问权限"
            return Reading(source: source, path: path, fingerprint: "missing", modified: modified, issue: issue)
        }
    }

    private func parse(_ data: Data, into result: inout Reading, fields: String) throws {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure("无法解析，请检查 JSON 对象格式")
        }
        func get(_ key: String) -> Any? {
            var v: Any = json
            for piece in key.split(separator: ".") {
                guard let dict = v as? [String: Any], let next = dict[String(piece)] else { return nil }
                v = next
            }
            return v
        }
        func text(_ key: String) -> String? {
            let sensitive = #"(?i)(password|passwd|secret|token|bearer|api[-_]?key|cookie|private[-_]?key|authorization|credential|密码|密钥|令牌)"#
            guard key.range(of: sensitive, options: .regularExpression) == nil else { return nil }
            if let s = get(key) as? String { return s.trim.isEmpty ? nil : TextTools.clean(s) }
            if let number = get(key) as? NSNumber {
                if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue ? "是" : "否" }
                return TextTools.clean(number.stringValue)
            }
            return nil
        }

        let names = ["active_version": "当前版本", "platform_version": "平台版本", "platform_status": "平台记录",
                     "version": "版本", "stage": "阶段", "state": "状态", "title": "标题", "updated_at": "记录时间",
                     "progress.published": "已发布", "progress.signed": "已签约", "progress.total": "总数",
                     "status": "进展", "next": "下一步", "receipt": "回执",
                     "author_review_pending": "待作者确认", "needs_decision": "待决定", "progress.completed": "已完成"]
        let primary = ["summary","status","摘要","状态","进展","最新进展","message","title","value.text","value.done"]
        let action = ["next","next_step","下一步","待办","value.next"]
        let chosen = fields.split(separator: ",").map { String($0).trim }.filter { !$0.isEmpty }
        let keys = chosen.isEmpty ? ["active_version","version","platform_version","platform_status","stage","state","版本","阶段"] : Array(chosen.prefix(12))
        func allowed(_ key: String) -> Bool { chosen.isEmpty || keys.contains(key) }
        let summaryKeys = chosen.isEmpty ? primary.filter { !$0.hasPrefix("value.") } : primary.filter(allowed)
        let actionKeys = chosen.isEmpty ? action.filter { !$0.hasPrefix("value.") } : action.filter(allowed)
        result.summary = summaryKeys.compactMap(text).first?.short(420) ?? ""
        result.next = actionKeys.compactMap(text).first?.short(300) ?? ""
        result.needsDecision = ["needs_decision","author_review_pending","待确认"].contains { k in
            guard allowed(k), let n = get(k) as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return false }
            return n.boolValue
        }
        for key in keys {
            if primary.contains(key) && text(key)?.short(420) == result.summary { continue }
            if action.contains(key) && text(key)?.short(300) == result.next { continue }
            guard let value = text(key) else { continue }
            let name = names[key] ?? key
            if !result.facts.contains(where: { $0.key == name }) {
                result.facts.append(Fact(name.short(36), value.short(160)))
            }
        }
        if result.summary.isEmpty && result.facts.isEmpty && result.next.isEmpty {
            if !chosen.isEmpty { throw Failure("未匹配到指定字段，检查名称或层级") }
            result.summary = "JSON 记录 · \(json.count) 个顶层字段"
        }
    }

    public func scan(_ project: Project, at: Date = .now) -> Snapshot {
        Snapshot(readings: project.sources.map(read), at: at)
    }
}
