import Darwin
import Foundation

/// Connection metadata written by a running local Nectere daemon (`runtime.json`).
public struct NectereRuntime: Codable, Sendable, Equatable {
    public let port: Int
    public let token: String
    public let previousToken: String?
    public let previousTokenExpiresAt: String?
    public let host: String?
    public let pid: Int32
    public let startedAt: String?
    public var fileURL: URL?

    public enum CodingKeys: String, CodingKey {
        case port, token, host, pid
        case previousToken = "previous_token"
        case previousTokenExpiresAt = "previous_token_expires_at"
        case startedAt = "started_at"
    }

    public init(
        port: Int,
        token: String,
        previousToken: String? = nil,
        previousTokenExpiresAt: String? = nil,
        host: String? = nil,
        pid: Int32,
        startedAt: String? = nil,
        fileURL: URL? = nil
    ) {
        self.port = port
        self.token = token
        self.previousToken = previousToken
        self.previousTokenExpiresAt = previousTokenExpiresAt
        self.host = host
        self.pid = pid
        self.startedAt = startedAt
        self.fileURL = fileURL
    }

    public var baseURL: URL? {
        URL(string: "http://127.0.0.1:\(port)")
    }
}

/// Discovers live local Nectere daemon `runtime.json` files without spawning subprocesses.
public enum NectereRuntimeDiscovery {
    public static func defaultPluginDataRoots(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) -> [URL] {
        var roots = [
            home.appendingPathComponent(".gemini/antigravity/plugin_data", isDirectory: true),
            home.appendingPathComponent(".codex/plugin_data", isDirectory: true),
            home.appendingPathComponent(".cursor/plugin_data", isDirectory: true),
            home.appendingPathComponent(".claude/plugin_data", isDirectory: true),
            home.appendingPathComponent(".local/share/nectere", isDirectory: true),
        ]
        roots.append(contentsOf: config.resolvedExtraPluginDataRoots(home: home))
        return roots
    }

    public static func discoverCandidateFiles(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) -> [URL] {
        let fm = FileManager.default
        var matches: [(url: URL, mtime: Date)] = []
        var seen = Set<String>()

        func consider(_ candidate: URL) {
            let std = candidate.standardizedFileURL.path
            guard seen.insert(std).inserted else { return }
            guard let attrs = try? fm.attributesOfItem(atPath: std),
                  let mtime = attrs[.modificationDate] as? Date else {
                return
            }
            matches.append((candidate, mtime))
        }

        for root in defaultPluginDataRoots(home: home, config: config) {
            consider(root.appendingPathComponent("runtime.json"))
            guard let entries = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else {
                continue
            }
            for dir in entries where dir.lastPathComponent.localizedCaseInsensitiveContains("nectere") {
                consider(dir.appendingPathComponent("runtime.json"))
            }
        }

        return matches
            .sorted { $0.mtime > $1.mtime }
            .map(\.url)
    }

    public static func isProcessAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 {
            return true
        }
        return errno == EPERM
    }

    public static func load(from url: URL) -> NectereRuntime? {
        guard let data = try? Data(contentsOf: url),
              var runtime = try? JSONDecoder().decode(NectereRuntime.self, from: data),
              runtime.pid > 0,
              runtime.port > 0 else {
            return nil
        }
        runtime.fileURL = url
        return runtime
    }

    /// Returns the most recently modified `runtime.json` whose PID is alive.
    public static func discoverLive(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) -> NectereRuntime? {
        for url in discoverCandidateFiles(home: home, config: config) {
            if let runtime = load(from: url), isProcessAlive(runtime.pid) {
                return runtime
            }
        }
        return nil
    }
}
