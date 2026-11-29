//
//  HostAccessCore.swift
//  Reverse/Host
//
//  宿主访问的策略层：规则模型 + 越狱根发现 + 生效级别 + 审计日志。
//  Rebuilt from AzTuT (Minis 1.14 fork): HostAccessManager / HostAccessRule /
//  HostAccessLocation / HostAccessLevel + 设置页文案。
//
//  GPL-3.0
//

import Foundation

// MARK: - 模型

public enum HostAccessLocation: String, Codable, CaseIterable, Identifiable, Sendable {
    case apps
    case containers
    case shared
    case jb
    case media
    case root
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .apps:       return "已安装应用"
        case .containers: return "应用数据容器"
        case .shared:     return "共享目录"
        case .jb:         return "越狱目录"
        case .media:      return "媒体库"
        case .root:       return "根目录"
        case .custom:     return "自定义路径"
        }
    }

    public var detail: String {
        switch self {
        case .apps:       return "读取 /var/containers/Bundle/Application 下的 App 列表"
        case .containers: return "读取各 App 的 Documents / Library 数据"
        case .shared:     return "/var/mobile/Library 下的共享数据"
        case .jb:         return "越狱环境根目录（/var/jb 或 roothide 随机根）"
        case .media:      return "/var/mobile/Media（照片、下载、录音）"
        case .root:       return "整个文件系统根目录，最危险"
        case .custom:     return "用户手动指定的绝对路径"
        }
    }
}

public enum HostAccessLevel: Int, Codable, CaseIterable, Identifiable, Comparable, Sendable {
    case off = 0
    case read = 1
    case write = 2

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .off:   return "关闭"
        case .read:  return "只读"
        case .write: return "读写"
        }
    }

    public static func < (lhs: HostAccessLevel, rhs: HostAccessLevel) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// MARK: - 规则

public struct HostAccessRule: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var location: HostAccessLocation
    public var level: HostAccessLevel
    /// custom 时非空；内置位置为 nil（运行时解析）
    public var customPath: String?
    public var addedAt: Date

    public init(location: HostAccessLocation,
                level: HostAccessLevel,
                customPath: String? = nil) {
        self.id = UUID()
        self.location = location
        self.level = level
        self.customPath = customPath
        self.addedAt = Date()
    }

    public var displayPath: String {
        if let customPath { return customPath }
        if let resolved = HostAccessManager.shared.path(for: location) { return resolved }
        return "(未解析)"
    }
}

// MARK: - 错误

public enum HostAccessError: LocalizedError {
    case closed(String)
    case readOnly(String)
    case notPermitted(String)
    case invalidPath(String)

    public var errorDescription: String? {
        switch self {
        case .closed(let path):        return "宿主访问已被关闭：\(path)"
        case .readOnly(let path):      return "该位置为只读：\(path)"
        case .notPermitted(let path):  return "无权访问（EPERM）：\(path)\n如果你用官方签名安装，请改用「授权目录」通道。"
        case .invalidPath(let path):   return "路径非法：\(path)"
        }
    }
}

// MARK: - 管理器

public final class HostAccessManager: ObservableObject, @unchecked Sendable {

    public static let shared = HostAccessManager()

    private let defaults = UserDefaults.standard
    private let rulesKey = "reverse.hostAccess.rules"
    private let auditKey = "reverse.hostAccess.audit"
    private let queue = DispatchQueue(label: "reverse.host.access")

    @Published public private(set) var rules: [HostAccessRule] = []
    @Published public private(set) var audit: [String] = []

    /// 强制只读的系统路径前缀
    private let readOnlyPrefixes = ["/System", "/usr", "/bin", "/sbin", "/private/preboot", "/var/jb/basebin"]

    public init() {
        load()
    }

    // MARK: 位置解析

    public func path(for location: HostAccessLocation) -> String? {
        switch location {
        case .apps:
            return "/var/containers/Bundle/Application"
        case .containers:
            return "/var/mobile/Containers/Data/Application"
        case .shared:
            return "/var/mobile/Library"
        case .jb:
            return JailbreakRoot.resolve()
        case .media:
            return "/var/mobile/Media"
        case .root:
            return "/"
        case .custom:
            return nil
        }
    }

    /// 全部已注册（内置 + 自定义）路径，按长度降序，便于最长前缀匹配
    public var allPaths: [(String, HostAccessLocation)] {
        var out: [(String, HostAccessLocation)] = []
        for location in HostAccessLocation.allCases where location != .custom {
            if let p = path(for: location) { out.append((standardize(p), location)) }
        }
        for rule in rules where rule.location == .custom {
            if let p = rule.customPath { out.append((standardize(p), .custom)) }
        }
        return out.sorted { $0.0.count > $1.0.count }
    }

    // MARK: 策略判定

    /// 返回该路径实际生效的级别（0 = 拒绝）。
    public func level(for rawPath: String) -> HostAccessLevel {
        let path = standardize(rawPath)
        var best: HostAccessLevel = .off
        var bestLength = -1

        for rule in rules where rule.level != .off {
            let root: String?
            if rule.location == .custom {
                root = rule.customPath.map(standardize)
            } else {
                root = self.path(for: rule.location).map(standardize)
            }
            guard let root, !root.isEmpty else { continue }
            guard path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/") else { continue }
            if root.count > bestLength {
                bestLength = root.count
                best = rule.level
            }
        }

        guard best != .off else { return .off }

        // 系统路径强制只读
        if readOnlyPrefixes.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) {
            return .read
        }
        return best
    }

    /// 写操作前置检查：返回 nil 表示放行。
    public func checkWrite(_ rawPath: String) throws {
        let path = standardize(rawPath)
        switch level(for: path) {
        case .off:   throw HostAccessError.closed(path)
        case .read:  throw HostAccessError.readOnly(path)
        case .write: break
        }
    }

    public func checkRead(_ rawPath: String) throws {
        let path = standardize(rawPath)
        guard level(for: path) != .off else { throw HostAccessError.closed(path) }
    }

    // MARK: 规则维护

    public func setLevel(_ level: HostAccessLevel, for location: HostAccessLocation, customPath: String? = nil) {
        queue.sync {
            if let idx = rules.firstIndex(where: {
                $0.location == location && (location != .custom || $0.customPath == customPath)
            }) {
                rules[idx].level = level
            } else {
                rules.append(HostAccessRule(location: location, level: level, customPath: customPath))
            }
            rules.removeAll { $0.level == .off }
            persistRules()
        }
        objectWillChange.send()
    }

    public func removeRule(_ rule: HostAccessRule) {
        queue.sync {
            rules.removeAll { $0.id == rule.id }
            persistRules()
        }
        objectWillChange.send()
    }

    public func setAll(_ level: HostAccessLevel) {
        queue.sync {
            rules = level == .off ? [] : HostAccessLocation.allCases
                .filter { $0 != .custom && $0 != .root }
                .map { HostAccessRule(location: $0, level: level) }
            persistRules()
        }
        objectWillChange.send()
    }

    // MARK: 审计

    public func record(_ message: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(stamp)] \(message)"
        queue.async {
            self.audit.append(line)
            if self.audit.count > 200 { self.audit.removeFirst(self.audit.count - 200) }
            self.defaults.set(self.audit, forKey: self.auditKey)
            // 落盘一份，便于事后排查
            if let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first {
                let url = dir.appendingPathComponent("host_access_audit.log")
                if let data = (line + "\n").data(using: .utf8) {
                    if let fh = try? FileHandle(forWritingTo: url) {
                        fh.seekToEndOfFile()
                        fh.write(data)
                        try? fh.close()
                    } else {
                        try? data.write(to: url)
                    }
                }
            }
        }
    }

    // MARK: 持久化

    private func persistRules() {
        if let data = try? JSONEncoder().encode(rules) {
            defaults.set(data, forKey: rulesKey)
        }
    }

    private func load() {
        if let data = defaults.data(forKey: rulesKey),
           let decoded = try? JSONDecoder().decode([HostAccessRule].self, from: data) {
            rules = decoded
        }
        audit = defaults.stringArray(forKey: auditKey) ?? []
    }

    // MARK: 路径标准化

    /// 折叠 `..`、去掉多余分隔符；已存在的路径解析符号链接。
    public func standardize(_ path: String) -> String {
        guard !path.isEmpty else { return "/" }
        var resolved = path.hasPrefix("/") ? path : "/" + path
        resolved = (resolved as NSString).standardizingPath
        if FileManager.default.fileExists(atPath: resolved),
           let real = try? FileManager.default.destinationOfSymbolicLink(atPath: resolved) {
            return (resolved as NSString).deletingLastPathComponent + "/" + real
        }
        return resolved
    }
}