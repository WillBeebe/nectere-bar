import Foundation

/// Shared cross-machine run history replication status reported by `GET /api/health`.
public struct SharedHistoryStatus: Codable, Sendable, Equatable {
    public let truncated: Bool?
    public let configured: Bool?
    public let role: String?
    public let syncing: Bool?
    public let syncedAt: String?
    public let registryOnline: Bool?
    public let registryHost: String?
    public let onlinePeers: Int?
    public let remoteCount: Int?
    public let lastError: String?

    public enum CodingKeys: String, CodingKey {
        case truncated, configured, role, syncing
        case syncedAt = "synced_at"
        case registryOnline = "registry_online"
        case registryHost = "registry_host"
        case onlinePeers = "online_peers"
        case remoteCount = "remote_count"
        case lastError = "last_error"
    }

    public var syncedDate: Date? {
        NectereFormatters.parseISO8601(syncedAt)
    }
}

/// Response from `GET /api/health` on the local Nectere daemon.
public struct NectereHealth: Codable, Sendable, Equatable {
    public let status: String?
    public let lsConnected: Bool?
    public let activeSwarms: Int?
    public let totalSwarms: Int?
    public let activeRuns: Int?
    public let activeSSESubscribers: Int?
    public let modelCount: Int?
    public let federationConfigured: Bool?
    public let comlinkBridgeState: String?
    public let pluginRoot: String?
    public let dataDir: String?
    public let uptimeSeconds: Double?
    public let hostLabel: String?
    public let version: String?
    public let runtimeVersion: String?
    public let gitSHA: String?
    public let gitDirty: Bool?
    public let history: SharedHistoryStatus?

    public enum CodingKeys: String, CodingKey {
        case status, version, history
        case lsConnected = "ls_connected"
        case activeSwarms = "active_swarms"
        case totalSwarms = "total_swarms"
        case activeRuns = "active_runs"
        case activeSSESubscribers = "active_sse_subscribers"
        case modelCount = "model_count"
        case federationConfigured = "federation_configured"
        case comlinkBridgeState = "comlink_bridge_state"
        case pluginRoot = "plugin_root"
        case dataDir = "data_dir"
        case uptimeSeconds = "uptime_seconds"
        case hostLabel = "host_label"
        case runtimeVersion = "runtime_version"
        case gitSHA = "git_sha"
        case gitDirty = "git_dirty"
    }

    public var reportedVersion: String? {
        for candidate in [runtimeVersion, version] {
            if let v = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                return v
            }
        }
        return nil
    }
}

public enum PeerHealthKind: String, Codable, Sendable, Equatable {
    case online
    case drained
    case edgeOnly
    case reconnecting
    case offline

    public var label: String {
        switch self {
        case .online: return "online"
        case .drained: return "drained"
        case .edgeOnly: return "edge only"
        case .reconnecting: return "reconnecting"
        case .offline: return "offline"
        }
    }
}

/// Mirrors `internal/swarm/comlink_hooks.go` (`FederationPeerInfo`).
public struct FederationPeerInfo: Codable, Sendable, Identifiable, Equatable {
    public let peerNumber: String
    public let peerShortID: String
    public let peerPubID: String?
    public let state: String
    public let online: Bool
    public let protoVersion: Int?
    public let helloVerified: Bool?
    public let inbound: Bool?
    public let allowedParent: Bool?
    public let workspacePeer: Bool?
    public let dualLaneLocal: Bool?
    public let dualLanePeer: Bool?
    public let dualLaneActive: Bool?
    public let dualLaneReady: Bool?
    public let streamCount: Int?
    public let queuedCount: Int?
    public let score: Int64?
    public let eligible: Bool
    public let ineligibleReason: String?
    public let maxLocalWorkers: Int?
    public let activeWorkers: Int?
    public let activeSwarms: Int?
    public let freeSlots: Int
    public let roleHint: String?
    public let hostKinds: [String]?
    public let familyQuotaPct: [String: Int]?
    public let bucketQuotaPct: [String: Int]?
    public let supportsGitRefRemote: Bool?
    public let wakeP95Ms: Int64?
    public let rttMs: Int64?
    public let capacityUpdatedAt: String?
    public let profileName: String?
    public let profileBio: String?
    public let profileVerified: Bool?
    public let profileTags: [String]?
    public let nodeLabels: [String: String]?
    public let nodeTaints: [String]?
    public let hostLabel: String?
    public let acceptsSelf: Bool?
    public let cpuCores: Int?
    public let load1mMilli: Int64?
    public let cpuIdlePct: Int?
    public let cpuPressureSomeAvg10Milli: Int64?
    public let memTotalBytes: UInt64?
    public let memAvailBytes: UInt64?
    public let swapUsedBytes: UInt64?
    public let diskFreeBytes: UInt64?
    public let inboundActive: Int?
    public let inboundMax: Int?
    public let warmRepoFingerprints: [String]?
    public let goCacheWarm: Bool?
    public let availableTools: [String]?
    public let runtimeVersion: String?
    public let nectereVersion: String?
    public let gitSHA: String?
    public let gitDirty: Bool?
    public let nexumVersion: String?
    public let agreementProtocol: String?

    public enum CodingKeys: String, CodingKey {
        case peerNumber = "peer_number"
        case peerShortID = "peer_short_id"
        case peerPubID = "peer_pub_id"
        case state, online, inbound, score, eligible
        case protoVersion = "proto_version"
        case helloVerified = "hello_verified"
        case allowedParent = "allowed_parent"
        case workspacePeer = "workspace_peer"
        case dualLaneLocal = "dual_lane_local"
        case dualLanePeer = "dual_lane_peer"
        case dualLaneActive = "dual_lane_active"
        case dualLaneReady = "dual_lane_ready"
        case streamCount = "stream_count"
        case queuedCount = "queued_count"
        case ineligibleReason = "ineligible_reason"
        case maxLocalWorkers = "max_local_workers"
        case activeWorkers = "active_workers"
        case activeSwarms = "active_swarms"
        case freeSlots = "free_slots"
        case roleHint = "role_hint"
        case hostKinds = "host_kinds"
        case familyQuotaPct = "family_quota_pct"
        case bucketQuotaPct = "bucket_quota_pct"
        case supportsGitRefRemote = "supports_git_ref_remote"
        case wakeP95Ms = "wake_p95_ms"
        case rttMs = "rtt_ms"
        case capacityUpdatedAt = "capacity_updated_at"
        case profileName = "profile_name"
        case profileBio = "profile_bio"
        case profileVerified = "profile_verified"
        case profileTags = "profile_tags"
        case nodeLabels = "node_labels"
        case nodeTaints = "node_taints"
        case hostLabel = "host_label"
        case acceptsSelf = "accepts_self"
        case cpuCores = "cpu_cores"
        case load1mMilli = "load_1m_milli"
        case cpuIdlePct = "cpu_idle_pct"
        case cpuPressureSomeAvg10Milli = "cpu_psi_avg10_milli"
        case memTotalBytes = "mem_total_bytes"
        case memAvailBytes = "mem_avail_bytes"
        case swapUsedBytes = "swap_used_bytes"
        case diskFreeBytes = "disk_free_bytes"
        case inboundActive = "inbound_active"
        case inboundMax = "inbound_max"
        case warmRepoFingerprints = "warm_repo_fps"
        case goCacheWarm = "gocache_warm"
        case availableTools = "available_tools"
        case runtimeVersion = "runtime_version"
        case nectereVersion = "nectere_version"
        case gitSHA = "git_sha"
        case gitDirty = "git_dirty"
        case nexumVersion = "nexum_version"
        case agreementProtocol = "agreement_protocol"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        peerNumber = try c.decodeIfPresent(String.self, forKey: .peerNumber) ?? ""
        let rawShort = try c.decodeIfPresent(String.self, forKey: .peerShortID) ?? ""
        peerShortID = rawShort.isEmpty ? String(peerNumber.prefix(16)) : rawShort
        peerPubID = try c.decodeIfPresent(String.self, forKey: .peerPubID)
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "unknown"
        online = try c.decodeIfPresent(Bool.self, forKey: .online) ?? false
        protoVersion = try c.decodeIfPresent(Int.self, forKey: .protoVersion)
        helloVerified = try c.decodeIfPresent(Bool.self, forKey: .helloVerified)
        inbound = try c.decodeIfPresent(Bool.self, forKey: .inbound)
        allowedParent = try c.decodeIfPresent(Bool.self, forKey: .allowedParent)
        workspacePeer = try c.decodeIfPresent(Bool.self, forKey: .workspacePeer)
        dualLaneLocal = try c.decodeIfPresent(Bool.self, forKey: .dualLaneLocal)
        dualLanePeer = try c.decodeIfPresent(Bool.self, forKey: .dualLanePeer)
        dualLaneActive = try c.decodeIfPresent(Bool.self, forKey: .dualLaneActive)
        dualLaneReady = try c.decodeIfPresent(Bool.self, forKey: .dualLaneReady)
        streamCount = try c.decodeIfPresent(Int.self, forKey: .streamCount)
        queuedCount = try c.decodeIfPresent(Int.self, forKey: .queuedCount)
        score = try c.decodeIfPresent(Int64.self, forKey: .score)
        eligible = try c.decodeIfPresent(Bool.self, forKey: .eligible) ?? false
        ineligibleReason = try c.decodeIfPresent(String.self, forKey: .ineligibleReason)
        maxLocalWorkers = try c.decodeIfPresent(Int.self, forKey: .maxLocalWorkers)
        activeWorkers = try c.decodeIfPresent(Int.self, forKey: .activeWorkers)
        activeSwarms = try c.decodeIfPresent(Int.self, forKey: .activeSwarms)
        freeSlots = try c.decodeIfPresent(Int.self, forKey: .freeSlots) ?? 0
        roleHint = try c.decodeIfPresent(String.self, forKey: .roleHint)
        hostKinds = try c.decodeIfPresent([String].self, forKey: .hostKinds)
        familyQuotaPct = try c.decodeIfPresent([String: Int].self, forKey: .familyQuotaPct)
        bucketQuotaPct = try c.decodeIfPresent([String: Int].self, forKey: .bucketQuotaPct)
        supportsGitRefRemote = try c.decodeIfPresent(Bool.self, forKey: .supportsGitRefRemote)
        wakeP95Ms = try c.decodeIfPresent(Int64.self, forKey: .wakeP95Ms)
        rttMs = try c.decodeIfPresent(Int64.self, forKey: .rttMs)
        capacityUpdatedAt = try c.decodeIfPresent(String.self, forKey: .capacityUpdatedAt)
        profileName = try c.decodeIfPresent(String.self, forKey: .profileName)
        profileBio = try c.decodeIfPresent(String.self, forKey: .profileBio)
        profileVerified = try c.decodeIfPresent(Bool.self, forKey: .profileVerified)
        profileTags = try c.decodeIfPresent([String].self, forKey: .profileTags)
        nodeLabels = try c.decodeIfPresent([String: String].self, forKey: .nodeLabels)
        nodeTaints = try c.decodeIfPresent([String].self, forKey: .nodeTaints)
        hostLabel = try c.decodeIfPresent(String.self, forKey: .hostLabel)
        acceptsSelf = try c.decodeIfPresent(Bool.self, forKey: .acceptsSelf)
        cpuCores = try c.decodeIfPresent(Int.self, forKey: .cpuCores)
        load1mMilli = try c.decodeIfPresent(Int64.self, forKey: .load1mMilli)
        cpuIdlePct = try c.decodeIfPresent(Int.self, forKey: .cpuIdlePct)
        cpuPressureSomeAvg10Milli = try c.decodeIfPresent(Int64.self, forKey: .cpuPressureSomeAvg10Milli)
        memTotalBytes = try c.decodeIfPresent(UInt64.self, forKey: .memTotalBytes)
        memAvailBytes = try c.decodeIfPresent(UInt64.self, forKey: .memAvailBytes)
        swapUsedBytes = try c.decodeIfPresent(UInt64.self, forKey: .swapUsedBytes)
        diskFreeBytes = try c.decodeIfPresent(UInt64.self, forKey: .diskFreeBytes)
        inboundActive = try c.decodeIfPresent(Int.self, forKey: .inboundActive)
        inboundMax = try c.decodeIfPresent(Int.self, forKey: .inboundMax)
        warmRepoFingerprints = try c.decodeIfPresent([String].self, forKey: .warmRepoFingerprints)
        goCacheWarm = try c.decodeIfPresent(Bool.self, forKey: .goCacheWarm)
        availableTools = try c.decodeIfPresent([String].self, forKey: .availableTools)
        runtimeVersion = try c.decodeIfPresent(String.self, forKey: .runtimeVersion)
        nectereVersion = try c.decodeIfPresent(String.self, forKey: .nectereVersion)
        gitSHA = try c.decodeIfPresent(String.self, forKey: .gitSHA)
        gitDirty = try c.decodeIfPresent(Bool.self, forKey: .gitDirty)
        nexumVersion = try c.decodeIfPresent(String.self, forKey: .nexumVersion)
        agreementProtocol = try c.decodeIfPresent(String.self, forKey: .agreementProtocol)
    }

    public var id: String {
        peerShortID.isEmpty ? peerNumber : peerShortID
    }

    public var displayName: String {
        if let hostLabel, !hostLabel.isEmpty { return hostLabel }
        if let profileName, !profileName.isEmpty { return profileName }
        return peerShortID.isEmpty ? "unknown" : peerShortID
    }

    public var isExpectedEdgeReject: Bool {
        online && !eligible && ineligibleReason == "peer_rejects_self"
    }

    public var isDrainedByTaint: Bool {
        if NodeLabelsStore.mode(for: nodeTaints) == .drained {
            return true
        }
        return online && !eligible && ineligibleReason == "untolerated_taint"
    }

    public var isDeprioritizedByTaint: Bool {
        NodeLabelsStore.mode(for: nodeTaints) == .deprioritized
    }

    public var healthKind: PeerHealthKind {
        if online {
            if isExpectedEdgeReject { return .edgeOnly }
            if isDrainedByTaint { return .drained }
            return .online
        }
        if state.localizedCaseInsensitiveContains("reconnect") || state.localizedCaseInsensitiveContains("connect") {
            return .reconnecting
        }
        return .offline
    }

    public var load1m: Double? {
        load1mMilli.map { Double($0) / 1000.0 }
    }

    public var cpuPressurePct: Double? {
        cpuPressureSomeAvg10Milli.map { Double($0) / 1000.0 }
    }

    public var maxSlots: Int {
        maxLocalWorkers ?? freeSlots
    }

    public var usedSlots: Int {
        max(0, maxSlots - freeSlots)
    }

    public var freeSlotFraction: Double? {
        guard maxSlots > 0 else { return nil }
        return min(1.0, max(0.0, Double(freeSlots) / Double(maxSlots)))
    }

    public var capacityUpdatedDate: Date? {
        NectereFormatters.parseISO8601(capacityUpdatedAt)
    }

    /// Resolves the SSH host alias for this peer using `config.hostAliases`.
    public func sshHost(using config: NectereBarConfig = .load()) -> String {
        config.resolvedSSHHost(for: displayName)
    }

    /// Nectere version reported directly over Comlink when supported by the peer.
    public var reportedVersion: String? {
        for candidate in [runtimeVersion, nectereVersion] {
            if let v = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                return v
            }
        }
        return nil
    }

    /// Nexum protocol version reported directly or via `nexum-v*` profile tag.
    public var effectiveNexumVersion: String? {
        if let v = nexumVersion?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
            return v
        }
        if let tag = profileTags?.first(where: { $0.hasPrefix("nexum-") }) {
            let trimmed = String(tag.dropFirst("nexum-".count))
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }
}

/// Mirrors `internal/swarm/comlink_hooks.go` (`FederationPeersSnapshot`).
public struct FederationPeersSnapshot: Codable, Sendable, Equatable {
    public let configured: Bool
    public let selfNumber: String?
    public let hostLabel: String?
    public let dualLaneEnabled: Bool
    public let outcomesNegotiated: Bool
    public let maxCalls: Int?
    public let localActiveWorkers: Int
    public let localMaxWorkers: Int?
    public let localFreeSlots: Int
    public let count: Int
    public let eligibleCount: Int
    public let peers: [FederationPeerInfo]
    public let bridgeState: String?
    public let reconnectAttempt: Int?
    public let lastError: String?
    public let nextRetryAt: String?

    public enum CodingKeys: String, CodingKey {
        case configured, count, peers
        case selfNumber = "self_number"
        case hostLabel = "host_label"
        case dualLaneEnabled = "dual_lane_enabled"
        case outcomesNegotiated = "outcomes_negotiated"
        case maxCalls = "max_calls"
        case localActiveWorkers = "local_active_workers"
        case localMaxWorkers = "local_max_workers"
        case localFreeSlots = "local_free_slots"
        case eligibleCount = "eligible_count"
        case bridgeState = "bridge_state"
        case reconnectAttempt = "reconnect_attempt"
        case lastError = "last_error"
        case nextRetryAt = "next_retry_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        configured = try c.decodeIfPresent(Bool.self, forKey: .configured) ?? false
        selfNumber = try c.decodeIfPresent(String.self, forKey: .selfNumber)
        hostLabel = try c.decodeIfPresent(String.self, forKey: .hostLabel)
        dualLaneEnabled = try c.decodeIfPresent(Bool.self, forKey: .dualLaneEnabled) ?? false
        outcomesNegotiated = try c.decodeIfPresent(Bool.self, forKey: .outcomesNegotiated) ?? false
        maxCalls = try c.decodeIfPresent(Int.self, forKey: .maxCalls)
        localActiveWorkers = try c.decodeIfPresent(Int.self, forKey: .localActiveWorkers) ?? 0
        localMaxWorkers = try c.decodeIfPresent(Int.self, forKey: .localMaxWorkers)
        localFreeSlots = try c.decodeIfPresent(Int.self, forKey: .localFreeSlots) ?? 0
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 0
        eligibleCount = try c.decodeIfPresent(Int.self, forKey: .eligibleCount) ?? 0
        peers = try c.decodeIfPresent([FederationPeerInfo].self, forKey: .peers) ?? []
        bridgeState = try c.decodeIfPresent(String.self, forKey: .bridgeState)
        reconnectAttempt = try c.decodeIfPresent(Int.self, forKey: .reconnectAttempt)
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
        nextRetryAt = try c.decodeIfPresent(String.self, forKey: .nextRetryAt)
    }

    public var selfShortID: String {
        String((selfNumber ?? "").prefix(16))
    }

    public var nextRetryDate: Date? {
        NectereFormatters.parseISO8601(nextRetryAt)
    }
}

/// Optional read-only state produced by an external mesh watchdog script
/// configured via `watchdog_state_path` / `watchdog_plist_path` in `~/.config/nectere-bar/config.json`.
public struct WatchdogStatus: Codable, Sendable, Equatable {
    public let lastStatus: String?
    public let consecutiveFailures: Int?
    public let lastFailureSig: String?
    public let lastAuthSig: String?
    public let updatedAt: String?
    public let lastWarnings: [String]?

    public enum CodingKeys: String, CodingKey {
        case lastStatus = "last_status"
        case consecutiveFailures = "consecutive_failures"
        case lastFailureSig = "last_failure_sig"
        case lastAuthSig = "last_auth_sig"
        case updatedAt = "updated_at"
        case lastWarnings = "last_warnings"
    }

    public static func load(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) -> WatchdogStatus? {
        guard let url = config.resolvedWatchdogStateURL(home: home),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(WatchdogStatus.self, from: data)
    }

    /// Reads `--ignore-peers` from an optional LaunchAgent plist if configured.
    public static func loadIgnoredPeers(from url: URL) -> Set<String> {
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let args = plist["ProgramArguments"] as? [String],
              let idx = args.firstIndex(of: "--ignore-peers"),
              args.indices.contains(idx + 1) else {
            return []
        }
        return Set(
            args[idx + 1]
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        )
    }

    public static func loadIgnoredPeers(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) -> Set<String> {
        config.resolvedIgnoredPeers(home: home)
    }
}

public enum MeshOverallStatus: String, Sendable, Equatable {
    case healthy
    case degraded
    case reconnecting
    case unconfigured

    public var label: String {
        switch self {
        case .healthy: return "Healthy"
        case .degraded: return "Degraded"
        case .reconnecting: return "Reconnecting"
        case .unconfigured: return "Unconfigured"
        }
    }
}

/// Combined local health, federation peer snapshot, and optional watchdog state.
public struct MeshSnapshot: Codable, Sendable, Equatable {
    public let fetchedAt: Date
    public let runtimePID: Int32
    public let runtimePort: Int
    public let runtimeStartedAt: Date?
    public let placementPolicy: MeshPlacementPolicy?
    public let health: NectereHealth?
    public let federation: FederationPeersSnapshot
    public let watchdog: WatchdogStatus?

    public init(
        fetchedAt: Date = Date(),
        runtimePID: Int32,
        runtimePort: Int,
        runtimeStartedAt: Date? = nil,
        placementPolicy: MeshPlacementPolicy? = nil,
        health: NectereHealth?,
        federation: FederationPeersSnapshot,
        watchdog: WatchdogStatus?
    ) {
        self.fetchedAt = fetchedAt
        self.runtimePID = runtimePID
        self.runtimePort = runtimePort
        self.runtimeStartedAt = runtimeStartedAt
        self.placementPolicy = placementPolicy
        self.health = health
        self.federation = federation
        self.watchdog = watchdog
    }

    public var effectivePlacementPolicy: MeshPlacementPolicy {
        placementPolicy ?? .autoResource
    }

    public var effectiveBridgeState: String {
        if let s = federation.bridgeState, !s.isEmpty { return s }
        if let s = health?.comlinkBridgeState, !s.isEmpty { return s }
        return federation.configured ? "connected" : "unconfigured"
    }

    public var isBridgeConnected: Bool {
        effectiveBridgeState.caseInsensitiveCompare("connected") == .orderedSame
    }

    public func visiblePeers(ignoring ignored: Set<String> = []) -> [FederationPeerInfo] {
        federation.peers
            .filter {
                !ignored.contains($0.peerShortID)
                    && !ignored.contains($0.peerNumber)
                    && !ignored.contains($0.displayName)
            }
            .sorted { lhs, rhs in
                let lr = sortRank(lhs)
                let rr = sortRank(rhs)
                if lr != rr { return lr < rr }
                let ls = lhs.score ?? 0
                let rs = rhs.score ?? 0
                if ls != rs { return ls > rs }
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
    }

    private func sortRank(_ peer: FederationPeerInfo) -> Int {
        switch peer.healthKind {
        case .online: return peer.eligible ? 0 : 1
        case .drained: return 2
        case .edgeOnly: return 3
        case .reconnecting: return 4
        case .offline: return 5
        }
    }

    public func onlineCount(ignoring ignored: Set<String> = []) -> Int {
        visiblePeers(ignoring: ignored).filter(\.online).count
    }

    public func eligibleCount(ignoring ignored: Set<String> = []) -> Int {
        visiblePeers(ignoring: ignored).filter { $0.online && $0.eligible }.count
    }

    public func totalCount(ignoring ignored: Set<String> = []) -> Int {
        visiblePeers(ignoring: ignored).count
    }

    public func remoteFreeSlots(ignoring ignored: Set<String> = []) -> Int {
        visiblePeers(ignoring: ignored).filter(\.online).reduce(0) { $0 + $1.freeSlots }
    }

    public func remoteMaxSlots(ignoring ignored: Set<String> = []) -> Int {
        visiblePeers(ignoring: ignored).filter(\.online).reduce(0) { $0 + $1.maxSlots }
    }

    public func remoteActiveWorkers(ignoring ignored: Set<String> = []) -> Int {
        visiblePeers(ignoring: ignored).reduce(0) { $0 + ($1.activeWorkers ?? 0) }
    }

    public func overallStatus(ignoring ignored: Set<String> = []) -> MeshOverallStatus {
        guard federation.configured else { return .unconfigured }
        let bridge = effectiveBridgeState.lowercased()
        if bridge.contains("reconnect") || bridge.contains("connect") && bridge != "connected" {
            return .reconnecting
        }
        let peers = visiblePeers(ignoring: ignored)
        if peers.isEmpty {
            return isBridgeConnected ? .healthy : .degraded
        }
        let allOnline = peers.allSatisfy(\.online)
        if allOnline && isBridgeConnected {
            return .healthy
        }
        return .degraded
    }
}
