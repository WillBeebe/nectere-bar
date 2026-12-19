import Foundation

/// Optional user configuration loaded from `~/.config/nectere-bar/config.json`.
/// All fields are optional so NectereBar works out of the box with generic defaults
/// on any standard Nectere installation, while allowing site-specific SSH binaries,
/// host aliases, update/restart scripts, and external watchdog files.
public struct NectereBarConfig: Codable, Sendable, Equatable {
    public var sshBinary: String?
    public var localRepoDir: String?
    public var localPluginDir: String?
    public var upstreamRepoURL: String?
    public var upstreamBranch: String?
    public var pluginDataRoots: [String]?
    public var remotePluginDirs: [String]?
    public var hostAliases: [String: String]?
    public var ignoredPeers: [String]?
    public var localUpdateCommand: String?
    public var remoteUpdateCommand: String?
    public var remoteRestartCommand: String?
    public var remoteDiskCheckCommand: String?
    public var watchdogStatePath: String?
    public var watchdogPlistPath: String?
    public var watchdogDryRunCommand: String?
    public var bridgeRecoveryLabel: String?
    public var bridgeRecoveryCommand: String?
    public var multiPeerRecoveryLabel: String?
    public var multiPeerRecoveryCommand: String?
    public var peerRecoveryLabel: String?
    public var peerRecoveryCommand: String?
    public var terminalApp: String?

    public enum CodingKeys: String, CodingKey {
        case sshBinary = "ssh_binary"
        case localRepoDir = "local_repo_dir"
        case localPluginDir = "local_plugin_dir"
        case upstreamRepoURL = "upstream_repo_url"
        case upstreamBranch = "upstream_branch"
        case pluginDataRoots = "plugin_data_roots"
        case remotePluginDirs = "remote_plugin_dirs"
        case hostAliases = "host_aliases"
        case ignoredPeers = "ignored_peers"
        case localUpdateCommand = "local_update_command"
        case remoteUpdateCommand = "remote_update_command"
        case remoteRestartCommand = "remote_restart_command"
        case remoteDiskCheckCommand = "remote_disk_check_command"
        case watchdogStatePath = "watchdog_state_path"
        case watchdogPlistPath = "watchdog_plist_path"
        case watchdogDryRunCommand = "watchdog_dry_run_command"
        case bridgeRecoveryLabel = "bridge_recovery_label"
        case bridgeRecoveryCommand = "bridge_recovery_command"
        case multiPeerRecoveryLabel = "multi_peer_recovery_label"
        case multiPeerRecoveryCommand = "multi_peer_recovery_command"
        case peerRecoveryLabel = "peer_recovery_label"
        case peerRecoveryCommand = "peer_recovery_command"
        case terminalApp = "terminal_app"
    }

    public init(
        sshBinary: String? = nil,
        localRepoDir: String? = nil,
        localPluginDir: String? = nil,
        upstreamRepoURL: String? = nil,
        upstreamBranch: String? = nil,
        pluginDataRoots: [String]? = nil,
        remotePluginDirs: [String]? = nil,
        hostAliases: [String: String]? = nil,
        ignoredPeers: [String]? = nil,
        localUpdateCommand: String? = nil,
        remoteUpdateCommand: String? = nil,
        remoteRestartCommand: String? = nil,
        remoteDiskCheckCommand: String? = nil,
        watchdogStatePath: String? = nil,
        watchdogPlistPath: String? = nil,
        watchdogDryRunCommand: String? = nil,
        bridgeRecoveryLabel: String? = nil,
        bridgeRecoveryCommand: String? = nil,
        multiPeerRecoveryLabel: String? = nil,
        multiPeerRecoveryCommand: String? = nil,
        peerRecoveryLabel: String? = nil,
        peerRecoveryCommand: String? = nil,
        terminalApp: String? = nil
    ) {
        self.sshBinary = sshBinary
        self.localRepoDir = localRepoDir
        self.localPluginDir = localPluginDir
        self.upstreamRepoURL = upstreamRepoURL
        self.upstreamBranch = upstreamBranch
        self.pluginDataRoots = pluginDataRoots
        self.remotePluginDirs = remotePluginDirs
        self.hostAliases = hostAliases
        self.ignoredPeers = ignoredPeers
        self.localUpdateCommand = localUpdateCommand
        self.remoteUpdateCommand = remoteUpdateCommand
        self.remoteRestartCommand = remoteRestartCommand
        self.remoteDiskCheckCommand = remoteDiskCheckCommand
        self.watchdogStatePath = watchdogStatePath
        self.watchdogPlistPath = watchdogPlistPath
        self.watchdogDryRunCommand = watchdogDryRunCommand
        self.bridgeRecoveryLabel = bridgeRecoveryLabel
        self.bridgeRecoveryCommand = bridgeRecoveryCommand
        self.multiPeerRecoveryLabel = multiPeerRecoveryLabel
        self.multiPeerRecoveryCommand = multiPeerRecoveryCommand
        self.peerRecoveryLabel = peerRecoveryLabel
        self.peerRecoveryCommand = peerRecoveryCommand
        self.terminalApp = terminalApp
    }

    public static let `default` = NectereBarConfig()

    public static func defaultConfigURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent(".config/nectere-bar/config.json")
    }

    public static func load(
        from url: URL? = nil,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> NectereBarConfig {
        let target = url ?? defaultConfigURL(home: home)
        guard let data = try? Data(contentsOf: target),
              let decoded = try? JSONDecoder().decode(NectereBarConfig.self, from: data) else {
            return .default
        }
        return decoded
    }

    public static func expandPath(_ raw: String, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "~" {
            return home
        }
        if trimmed.hasPrefix("~/") {
            return home.appendingPathComponent(String(trimmed.dropFirst(2)))
        }
        if trimmed.hasPrefix("$HOME/") {
            return home.appendingPathComponent(String(trimmed.dropFirst("$HOME/".count)))
        }
        return URL(fileURLWithPath: trimmed)
    }

    public func resolvedSSHBinary() -> String {
        let fm = FileManager.default
        if let configured = sshBinary?.trimmingCharacters(in: .whitespacesAndNewlines),
           !configured.isEmpty,
           fm.isExecutableFile(atPath: configured) {
            return configured
        }
        for candidate in ["/usr/bin/ssh", "/opt/homebrew/bin/ssh"] where fm.isExecutableFile(atPath: candidate) {
            return candidate
        }
        return "/usr/bin/ssh"
    }

    public func resolvedLocalRepoURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        if let dir = localRepoDir?.trimmingCharacters(in: .whitespacesAndNewlines), !dir.isEmpty {
            return Self.expandPath(dir, home: home)
        }
        return home.appendingPathComponent("repos/nectere", isDirectory: true)
    }

    public func resolvedLocalPluginURL(
        healthPluginRoot: String? = nil,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        if let root = healthPluginRoot?.trimmingCharacters(in: .whitespacesAndNewlines), !root.isEmpty {
            return URL(fileURLWithPath: root, isDirectory: true)
        }
        if let dir = localPluginDir?.trimmingCharacters(in: .whitespacesAndNewlines), !dir.isEmpty {
            return Self.expandPath(dir, home: home)
        }
        return home.appendingPathComponent(".gemini/config/plugins/nectere", isDirectory: true)
    }

    public func resolvedUpstreamURL() -> String {
        if let url = upstreamRepoURL?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty {
            return url
        }
        return "https://github.com/WillBeebe/nectere.git"
    }

    public func resolvedUpstreamBranch() -> String {
        if let branch = upstreamBranch?.trimmingCharacters(in: .whitespacesAndNewlines), !branch.isEmpty {
            return branch
        }
        return "main"
    }

    public func resolvedSSHHost(for displayName: String) -> String {
        if let mapped = hostAliases?[displayName]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !mapped.isEmpty {
            return mapped
        }
        return displayName
    }

    public func resolvedRemotePluginDirs() -> [String] {
        let custom = (remotePluginDirs ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !custom.isEmpty {
            return custom
        }
        return [
            "$HOME/.gemini/config/plugins/nectere",
            "$HOME/.codex/plugins/nectere",
            "$HOME/.cursor/plugins/local/cursor-nectere",
            "$HOME/.claude/plugins/local/claude-nectere",
            "$HOME/.local/share/nectere",
        ]
    }

    public func resolvedExtraPluginDataRoots(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        (pluginDataRoots ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { Self.expandPath($0, home: home) }
    }

    public func resolvedWatchdogStateURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        guard let raw = watchdogStatePath?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return Self.expandPath(raw, home: home)
    }

    public func resolvedWatchdogPlistURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
        guard let raw = watchdogPlistPath?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        return Self.expandPath(raw, home: home)
    }

    public func resolvedIgnoredPeers(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Set<String> {
        var result = Set(
            (ignoredPeers ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
        if let plistURL = resolvedWatchdogPlistURL(home: home) {
            result.formUnion(WatchdogStatus.loadIgnoredPeers(from: plistURL))
        }
        return result
    }
}
