import CryptoKit
import Foundation

// MARK: - System Hygiene Models (`GET /api/debug/memory`, `GET/POST /api/worktrees`)

public struct ServerCacheMetrics: Codable, Sendable, Equatable {
    public let convMetaEntries: Int?
    public let convMetaBytes: Int64?
    public let convMetaMaxBytes: Int64?
    public let terminalUsageEntries: Int?
    public let usageCacheEntries: Int?
    public let liveAssetsEntries: Int?
    public let staticAssetsBytes: Int64?
    public let graphsCacheEntries: Int?
    public let pipelinesCacheEntries: Int?
    public let agentsCacheEntries: Int?
    public let hookUICacheEntries: Int?
    public let dashboardLinksCount: Int?
    public let interactiveWakesCount: Int?
    public let mcpSessionsCount: Int?
    public let snapshotCacheEntries: Int?
    public let snapshotCacheBytes: Int64?
    public let authorityClusters: Int?
    public let sseSubscribers: Int64?

    public enum CodingKeys: String, CodingKey {
        case convMetaEntries = "conv_meta_entries"
        case convMetaBytes = "conv_meta_bytes"
        case convMetaMaxBytes = "conv_meta_max_bytes"
        case terminalUsageEntries = "terminal_usage_entries"
        case usageCacheEntries = "usage_cache_entries"
        case liveAssetsEntries = "live_assets_entries"
        case staticAssetsBytes = "static_assets_bytes"
        case graphsCacheEntries = "graphs_cache_entries"
        case pipelinesCacheEntries = "pipelines_cache_entries"
        case agentsCacheEntries = "agents_cache_entries"
        case hookUICacheEntries = "hook_ui_cache_entries"
        case dashboardLinksCount = "dashboard_links_count"
        case interactiveWakesCount = "interactive_wakes_count"
        case mcpSessionsCount = "mcp_sessions_count"
        case snapshotCacheEntries = "snapshot_cache_entries"
        case snapshotCacheBytes = "snapshot_cache_bytes"
        case authorityClusters = "authority_clusters"
        case sseSubscribers = "sse_subscribers"
    }
}

public struct RuntimeMemorySnapshot: Codable, Sendable, Equatable {
    public let collectedAt: String?
    public let numGoroutine: Int
    public let heapObjectsBytes: UInt64
    public let heapUnusedBytes: UInt64?
    public let heapFreeBytes: UInt64?
    public let heapReleasedBytes: UInt64?
    public let heapLiveBytes: UInt64?
    public let heapGoalBytes: UInt64?
    public let goMemLimitBytes: UInt64
    public let gcCyclesTotal: UInt64
    public let gcCPUFraction: Double?
    public let caches: ServerCacheMetrics?

    public enum CodingKeys: String, CodingKey {
        case collectedAt = "collected_at"
        case numGoroutine = "num_goroutine"
        case heapObjectsBytes = "heap_objects_bytes"
        case heapUnusedBytes = "heap_unused_bytes"
        case heapFreeBytes = "heap_free_bytes"
        case heapReleasedBytes = "heap_released_bytes"
        case heapLiveBytes = "heap_live_bytes"
        case heapGoalBytes = "heap_goal_bytes"
        case goMemLimitBytes = "gomemlimit_bytes"
        case gcCyclesTotal = "gc_cycles_total"
        case gcCPUFraction = "gc_cpu_fraction"
        case caches
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        collectedAt = try c.decodeIfPresent(String.self, forKey: .collectedAt)
        numGoroutine = try c.decodeIfPresent(Int.self, forKey: .numGoroutine) ?? 0
        heapObjectsBytes = try c.decodeIfPresent(UInt64.self, forKey: .heapObjectsBytes) ?? 0
        heapUnusedBytes = try c.decodeIfPresent(UInt64.self, forKey: .heapUnusedBytes)
        heapFreeBytes = try c.decodeIfPresent(UInt64.self, forKey: .heapFreeBytes)
        heapReleasedBytes = try c.decodeIfPresent(UInt64.self, forKey: .heapReleasedBytes)
        heapLiveBytes = try c.decodeIfPresent(UInt64.self, forKey: .heapLiveBytes)
        heapGoalBytes = try c.decodeIfPresent(UInt64.self, forKey: .heapGoalBytes)
        goMemLimitBytes = try c.decodeIfPresent(UInt64.self, forKey: .goMemLimitBytes) ?? 0
        gcCyclesTotal = try c.decodeIfPresent(UInt64.self, forKey: .gcCyclesTotal) ?? 0
        gcCPUFraction = try c.decodeIfPresent(Double.self, forKey: .gcCPUFraction)
        caches = try c.decodeIfPresent(ServerCacheMetrics.self, forKey: .caches)
    }

    /// True if `GOMEMLIMIT` is configured to a finite limit (not `math.MaxInt64`).
    public var effectiveLimitBytes: UInt64? {
        guard goMemLimitBytes > 0, goMemLimitBytes < (1 << 50) else { return nil }
        return goMemLimitBytes
    }

    public var heapFraction: Double? {
        guard let limit = effectiveLimitBytes, limit > 0 else { return nil }
        return min(1.0, max(0.0, Double(heapObjectsBytes) / Double(limit)))
    }
}

public struct WorktreeInfo: Codable, Sendable, Equatable {
    public let path: String?
    public let branch: String?
    public let repoRoot: String?

    public enum CodingKeys: String, CodingKey {
        case path, branch
        case repoRoot = "repo_root"
    }
}

public struct WorktreeEntry: Codable, Sendable, Equatable, Identifiable {
    public let info: WorktreeInfo?
    public let swarmID: String?
    public let memberName: String?
    public let exists: Bool
    public let tracked: Bool
    public let dirty: Bool
    public let merged: Bool
    public let orphan: Bool
    public let modTime: String?
    public let inspectErr: String?

    public enum CodingKeys: String, CodingKey {
        case info, exists, tracked, dirty, merged, orphan
        case swarmID = "swarm_id"
        case memberName = "member_name"
        case modTime = "mod_time"
        case inspectErr = "inspect_err"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        info = try c.decodeIfPresent(WorktreeInfo.self, forKey: .info)
        swarmID = try c.decodeIfPresent(String.self, forKey: .swarmID)
        memberName = try c.decodeIfPresent(String.self, forKey: .memberName)
        exists = try c.decodeIfPresent(Bool.self, forKey: .exists) ?? false
        tracked = try c.decodeIfPresent(Bool.self, forKey: .tracked) ?? false
        dirty = try c.decodeIfPresent(Bool.self, forKey: .dirty) ?? false
        merged = try c.decodeIfPresent(Bool.self, forKey: .merged) ?? false
        orphan = try c.decodeIfPresent(Bool.self, forKey: .orphan) ?? false
        modTime = try c.decodeIfPresent(String.self, forKey: .modTime)
        inspectErr = try c.decodeIfPresent(String.self, forKey: .inspectErr)
    }

    public var id: String {
        info?.path ?? "\(swarmID ?? "wt")-\(memberName ?? "unknown")"
    }
}

public struct WorktreesSnapshot: Codable, Sendable, Equatable {
    public let count: Int
    public let activeSwarmIDs: [String]
    public let worktrees: [WorktreeEntry]

    public enum CodingKeys: String, CodingKey {
        case count, worktrees
        case activeSwarmIDs = "active_swarm_ids"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 0
        activeSwarmIDs = try c.decodeIfPresent([String].self, forKey: .activeSwarmIDs) ?? []
        worktrees = try c.decodeIfPresent([WorktreeEntry].self, forKey: .worktrees) ?? []
    }

    public var staleCount: Int {
        let activeSet = Set(activeSwarmIDs)
        return worktrees.filter { wt in
            if wt.orphan { return true }
            if let sid = wt.swarmID, !sid.isEmpty, !activeSet.contains(sid) {
                return true
            }
            return false
        }.count
    }
}

public struct WorktreePruneResult: Codable, Sendable, Equatable {
    public let pruned: [String]
    public let skippedActive: [String]
    public let skippedRecent: [String]
    public let skippedDirty: [String]
    public let skippedUnmerged: [String]
    public let skippedErrors: [String]
    public let emptyDirsRemoved: [String]
    public let staleMetaRemoved: [String]

    public enum CodingKeys: String, CodingKey {
        case pruned
        case skippedActive = "skipped_active"
        case skippedRecent = "skipped_recent"
        case skippedDirty = "skipped_dirty"
        case skippedUnmerged = "skipped_unmerged"
        case skippedErrors = "skipped_errors"
        case emptyDirsRemoved = "empty_dirs_removed"
        case staleMetaRemoved = "stale_meta_removed"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pruned = try c.decodeIfPresent([String].self, forKey: .pruned) ?? []
        skippedActive = try c.decodeIfPresent([String].self, forKey: .skippedActive) ?? []
        skippedRecent = try c.decodeIfPresent([String].self, forKey: .skippedRecent) ?? []
        skippedDirty = try c.decodeIfPresent([String].self, forKey: .skippedDirty) ?? []
        skippedUnmerged = try c.decodeIfPresent([String].self, forKey: .skippedUnmerged) ?? []
        skippedErrors = try c.decodeIfPresent([String].self, forKey: .skippedErrors) ?? []
        emptyDirsRemoved = try c.decodeIfPresent([String].self, forKey: .emptyDirsRemoved) ?? []
        staleMetaRemoved = try c.decodeIfPresent([String].self, forKey: .staleMetaRemoved) ?? []
    }

    public var totalRemoved: Int {
        pruned.count + emptyDirsRemoved.count + staleMetaRemoved.count
    }
}

public struct LocalDiskUsage: Sendable, Equatable {
    public let volumeName: String
    public let mountPath: String
    public let totalBytes: UInt64
    public let availableBytes: UInt64
    public let rawFreeBytes: UInt64

    public init(
        volumeName: String,
        mountPath: String,
        totalBytes: UInt64,
        availableBytes: UInt64,
        rawFreeBytes: UInt64
    ) {
        self.volumeName = volumeName
        self.mountPath = mountPath
        self.totalBytes = totalBytes
        self.availableBytes = min(totalBytes, availableBytes)
        self.rawFreeBytes = min(totalBytes, rawFreeBytes)
    }

    public var usedBytes: UInt64 {
        totalBytes > availableBytes ? (totalBytes - availableBytes) : 0
    }

    public var purgeableBytes: UInt64 {
        availableBytes > rawFreeBytes ? (availableBytes - rawFreeBytes) : 0
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }

    public var usedPercent: Int {
        Int((usedFraction * 100.0).rounded())
    }

    /// True when available capacity drops below 20 GiB or usage reaches >= 90%.
    public var isLowSpace: Bool {
        availableBytes < 21_474_836_480 || usedFraction >= 0.90
    }

    /// True when available capacity drops below 40 GiB or usage reaches >= 80%.
    public var isWarningSpace: Bool {
        availableBytes < 42_949_672_960 || usedFraction >= 0.80
    }
}

public enum LocalDiskInspector {
    /// Inspects APFS/volume capacity for `url` (defaults to the current user's home directory).
    /// Reports macOS "important usage" availability (matching Finder) alongside raw unallocated bytes (`df`).
    public static func inspect(
        at url: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> LocalDiskUsage? {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
        ]
        guard let values = try? url.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity,
              total > 0 else {
            return nil
        }
        let totalU64 = UInt64(total)
        let rawFree = UInt64(max(0, values.volumeAvailableCapacity ?? 0))
        let importantFree: UInt64
        if let imp = values.volumeAvailableCapacityForImportantUsage, imp > 0 {
            importantFree = min(totalU64, UInt64(imp))
        } else {
            importantFree = min(totalU64, rawFree)
        }
        let name = values.volumeName?.trimmingCharacters(in: .whitespacesAndNewlines)
        return LocalDiskUsage(
            volumeName: (name?.isEmpty == false ? name! : "Macintosh HD"),
            mountPath: url.path,
            totalBytes: totalU64,
            availableBytes: importantFree,
            rawFreeBytes: min(totalU64, rawFree)
        )
    }
}

public struct SystemHygieneSnapshot: Sendable, Equatable {
    public let fetchedAt: Date
    public let memory: RuntimeMemorySnapshot?
    public let worktrees: WorktreesSnapshot?
    public let localDisk: LocalDiskUsage?

    public init(
        fetchedAt: Date = Date(),
        memory: RuntimeMemorySnapshot?,
        worktrees: WorktreesSnapshot?,
        localDisk: LocalDiskUsage? = nil
    ) {
        self.fetchedAt = fetchedAt
        self.memory = memory
        self.worktrees = worktrees
        self.localDisk = localDisk
    }
}

// MARK: - Experiments, JEV & Graph Telemetry Models

public struct RuntimeEpoch: Codable, Sendable, Equatable {
    public let epoch: Int64
    public let runtimeVersion: String?
    public let gitSHA: String?
    public let reason: String?
    public let graduatedExperimentID: String?
    public let actor: String?
    public let createdAtNs: Int64?

    public enum CodingKeys: String, CodingKey {
        case epoch, reason, actor
        case runtimeVersion = "runtime_version"
        case gitSHA = "git_sha"
        case graduatedExperimentID = "graduated_experiment_id"
        case createdAtNs = "created_at_ns"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        epoch = try c.decodeIfPresent(Int64.self, forKey: .epoch) ?? 1
        runtimeVersion = try c.decodeIfPresent(String.self, forKey: .runtimeVersion)
        gitSHA = try c.decodeIfPresent(String.self, forKey: .gitSHA)
        reason = try c.decodeIfPresent(String.self, forKey: .reason)
        graduatedExperimentID = try c.decodeIfPresent(String.self, forKey: .graduatedExperimentID)
        actor = try c.decodeIfPresent(String.self, forKey: .actor)
        createdAtNs = try c.decodeIfPresent(Int64.self, forKey: .createdAtNs)
    }
}

public struct ExperimentSpec: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let flagKey: String
    public let layer: String
    public let layerMode: String
    public let state: String
    public let description: String?
    public let owner: String?
    public let primaryMetric: String?
    public let runtimeEpoch: Int64
    public let bucketStart: Int
    public let bucketEnd: Int
    public let treatmentPct: Int
    public let updatedAtNs: Int64?

    public enum CodingKeys: String, CodingKey {
        case id = "experiment_id"
        case flagKey = "flag_key"
        case layer
        case layerMode = "layer_mode"
        case state, description, owner
        case primaryMetric = "primary_metric"
        case runtimeEpoch = "runtime_epoch"
        case bucketStart = "bucket_start"
        case bucketEnd = "bucket_end"
        case treatmentPct = "treatment_pct"
        case updatedAtNs = "updated_at_ns"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        flagKey = try c.decodeIfPresent(String.self, forKey: .flagKey) ?? ""
        layer = try c.decodeIfPresent(String.self, forKey: .layer) ?? ""
        layerMode = try c.decodeIfPresent(String.self, forKey: .layerMode) ?? ""
        state = try c.decodeIfPresent(String.self, forKey: .state) ?? "draft"
        description = try c.decodeIfPresent(String.self, forKey: .description)
        owner = try c.decodeIfPresent(String.self, forKey: .owner)
        primaryMetric = try c.decodeIfPresent(String.self, forKey: .primaryMetric)
        runtimeEpoch = try c.decodeIfPresent(Int64.self, forKey: .runtimeEpoch) ?? 1
        bucketStart = try c.decodeIfPresent(Int.self, forKey: .bucketStart) ?? 0
        bucketEnd = try c.decodeIfPresent(Int.self, forKey: .bucketEnd) ?? 100
        treatmentPct = try c.decodeIfPresent(Int.self, forKey: .treatmentPct) ?? 0
        updatedAtNs = try c.decodeIfPresent(Int64.self, forKey: .updatedAtNs)
    }

    public var normalizedState: String {
        state.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public var isRunningLike: Bool {
        normalizedState == "running" || normalizedState == "baking"
    }

    public var isTerminal: Bool {
        ["graduated", "rolled_back", "killed"].contains(normalizedState)
    }

    public var isAwaitingGraduation: Bool {
        normalizedState == "awaiting_graduation_approval"
    }

    public var stateDisplayLabel: String {
        switch normalizedState {
        case "awaiting_graduation_approval": return "review"
        case "rolled_back": return "rolled back"
        default: return normalizedState
        }
    }
}

public struct ExperimentsListResponse: Codable, Sendable, Equatable {
    public let experiments: [ExperimentSpec]
    public let currentEpoch: RuntimeEpoch

    public enum CodingKeys: String, CodingKey {
        case experiments
        case currentEpoch = "current_epoch"
    }
}

public struct JevABArmStats: Codable, Sendable, Equatable {
    public let model: String?
    public let n: Int
    public let errorCount: Int
    public let p50LatencyMs: Double
    public let p95LatencyMs: Double
    public let agreementPct: Double
    public let outcomeAccuracyPct: Double
    public let brier: Double
    public let ece: Double

    public enum CodingKeys: String, CodingKey {
        case model, n, brier, ece
        case errorCount = "error_count"
        case p50LatencyMs = "p50_latency_ms"
        case p95LatencyMs = "p95_latency_ms"
        case agreementPct = "agreement_pct"
        case outcomeAccuracyPct = "outcome_accuracy_pct"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = try c.decodeIfPresent(String.self, forKey: .model)
        n = try c.decodeIfPresent(Int.self, forKey: .n) ?? 0
        errorCount = try c.decodeIfPresent(Int.self, forKey: .errorCount) ?? 0
        p50LatencyMs = try c.decodeIfPresent(Double.self, forKey: .p50LatencyMs) ?? 0
        p95LatencyMs = try c.decodeIfPresent(Double.self, forKey: .p95LatencyMs) ?? 0
        agreementPct = try c.decodeIfPresent(Double.self, forKey: .agreementPct) ?? 0
        outcomeAccuracyPct = try c.decodeIfPresent(Double.self, forKey: .outcomeAccuracyPct) ?? 0
        brier = try c.decodeIfPresent(Double.self, forKey: .brier) ?? 0
        ece = try c.decodeIfPresent(Double.self, forKey: .ece) ?? 0
    }
}

public struct JevABComparison: Codable, Sendable, Equatable {
    public let v5xs: JevABArmStats?
    public let v4xs: JevABArmStats?
}

public struct JevScorecard: Codable, Sendable, Equatable {
    public let hook: String?
    public let verdict: String
    public let verdictReason: String?
    public let ab: JevABComparison?
    public let n: Int
    public let errorCount: Int
    public let blockedCount: Int
    public let p50LatencyMs: Double
    public let p95LatencyMs: Double
    public let agreementPct: Double
    public let outcomeAccuracyPct: Double

    public enum CodingKeys: String, CodingKey {
        case hook, verdict, ab, n
        case verdictReason = "verdict_reason"
        case errorCount = "error_count"
        case blockedCount = "blocked_count"
        case p50LatencyMs = "p50_latency_ms"
        case p95LatencyMs = "p95_latency_ms"
        case agreementPct = "agreement_pct"
        case outcomeAccuracyPct = "outcome_accuracy_pct"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hook = try c.decodeIfPresent(String.self, forKey: .hook)
        verdict = try c.decodeIfPresent(String.self, forKey: .verdict) ?? "UNKNOWN"
        verdictReason = try c.decodeIfPresent(String.self, forKey: .verdictReason)
        ab = try c.decodeIfPresent(JevABComparison.self, forKey: .ab)
        n = try c.decodeIfPresent(Int.self, forKey: .n) ?? 0
        errorCount = try c.decodeIfPresent(Int.self, forKey: .errorCount) ?? 0
        blockedCount = try c.decodeIfPresent(Int.self, forKey: .blockedCount) ?? 0
        p50LatencyMs = try c.decodeIfPresent(Double.self, forKey: .p50LatencyMs) ?? 0
        p95LatencyMs = try c.decodeIfPresent(Double.self, forKey: .p95LatencyMs) ?? 0
        agreementPct = try c.decodeIfPresent(Double.self, forKey: .agreementPct) ?? 0
        outcomeAccuracyPct = try c.decodeIfPresent(Double.self, forKey: .outcomeAccuracyPct) ?? 0
    }
}

public struct JevReportResponse: Codable, Sendable, Equatable {
    public let source: String?
    public let experiment: String?
    public let scorecard: JevScorecard
    public let experiments: [JevScorecard]

    public enum CodingKeys: String, CodingKey {
        case source, experiment, scorecard, experiments
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        experiment = try c.decodeIfPresent(String.self, forKey: .experiment)
        scorecard = try c.decode(JevScorecard.self, forKey: .scorecard)
        experiments = try c.decodeIfPresent([JevScorecard].self, forKey: .experiments) ?? []
    }
}

public struct GraphTelemetrySummary: Codable, Sendable, Equatable {
    public let swarmCount: Int
    public let mutatedSwarmCount: Int
    public let totalSurgeryActions: Int
    public let totalBoardEntries: Int

    public enum CodingKeys: String, CodingKey {
        case swarmCount = "swarm_count"
        case mutatedSwarmCount = "mutated_swarm_count"
        case totalSurgeryActions = "total_surgery_actions"
        case totalBoardEntries = "total_board_entries"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        swarmCount = try c.decodeIfPresent(Int.self, forKey: .swarmCount) ?? 0
        mutatedSwarmCount = try c.decodeIfPresent(Int.self, forKey: .mutatedSwarmCount) ?? 0
        totalSurgeryActions = try c.decodeIfPresent(Int.self, forKey: .totalSurgeryActions) ?? 0
        totalBoardEntries = try c.decodeIfPresent(Int.self, forKey: .totalBoardEntries) ?? 0
    }
}

public struct ExperimentsSnapshot: Sendable, Equatable {
    public let fetchedAt: Date
    public let experiments: [ExperimentSpec]
    public let currentEpoch: RuntimeEpoch?
    public let jev: JevReportResponse?
    public let graphs: GraphTelemetrySummary?

    public init(
        fetchedAt: Date = Date(),
        experiments: [ExperimentSpec],
        currentEpoch: RuntimeEpoch?,
        jev: JevReportResponse?,
        graphs: GraphTelemetrySummary?
    ) {
        self.fetchedAt = fetchedAt
        self.experiments = experiments
        self.currentEpoch = currentEpoch
        self.jev = jev
        self.graphs = graphs
    }

    public var runningCount: Int {
        experiments.filter(\.isRunningLike).count
    }

    public var awaitingGraduationCount: Int {
        experiments.filter(\.isAwaitingGraduation).count
    }
}

// MARK: - Safe Maintenance Pipeline Models

public enum MaintenanceAction: String, Sendable, CaseIterable, Identifiable {
    case update
    case restartDaemon

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .update: return "Drain→Update"
        case .restartDaemon: return "Drain→Restart"
        }
    }

    public var step3Label: String {
        switch self {
        case .update: return "3.Build"
        case .restartDaemon: return "3.Restart"
        }
    }
}

public enum MaintenancePipelineStep: Int, Sendable, Equatable, Comparable {
    case tainting = 1
    case draining = 2
    case maintaining = 3
    case verifying = 4
    case completed = 5

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

public struct MaintenancePipelineState: Sendable, Equatable {
    public let peerID: String
    public let peerName: String
    public let sshHost: String
    public let action: MaintenanceAction
    public let step: MaintenancePipelineStep
    public let previousMode: NodeSchedulingMode
    public let activeWorkersRemaining: Int
    public let statusLine: String
    public let logURL: URL?
    public let openedInTerminal: Bool
    public let errorMessage: String?

    public init(
        peerID: String,
        peerName: String,
        sshHost: String,
        action: MaintenanceAction,
        step: MaintenancePipelineStep,
        previousMode: NodeSchedulingMode,
        activeWorkersRemaining: Int = 0,
        statusLine: String,
        logURL: URL? = nil,
        openedInTerminal: Bool = false,
        errorMessage: String? = nil
    ) {
        self.peerID = peerID
        self.peerName = peerName
        self.sshHost = sshHost
        self.action = action
        self.step = step
        self.previousMode = previousMode
        self.activeWorkersRemaining = activeWorkersRemaining
        self.statusLine = statusLine
        self.logURL = logURL
        self.openedInTerminal = openedInTerminal
        self.errorMessage = errorMessage
    }

    public var isActive: Bool {
        step != .completed && errorMessage == nil
    }
}

// MARK: - Local Repo Fingerprint Resolver (matches `worktree.RepoIdentity`)

public struct LocalRepoIdentity: Sendable, Equatable {
    public let name: String
    public let path: String
    public let fingerprint: String
    public let shortFP: String

    public init(name: String, path: String, fingerprint: String) {
        self.name = name
        self.path = path
        self.fingerprint = fingerprint
        self.shortFP = String(fingerprint.prefix(8))
    }
}

public enum LocalRepoScanner {
    /// Computes the exact Nectere repo fingerprint:
    /// `sha256("nectere-repo-fp/v1:" + sortedRootCommits.joined(","))`.
    public static func computeFingerprint(sortedRootCommits: [String]) -> String {
        let payload = "nectere-repo-fp/v1:" + sortedRootCommits.sorted().joined(separator: ",")
        let digest = SHA256.hash(data: Data(payload.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Scans `~/repos/*` (and any paths listed in `NECTERE_COMLINK_REPO_ROOTS`)
    /// to resolve peer `warm_repo_fps` hashes to friendly local repo names.
    public static func scan(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load(),
        maxRepos: Int = 24
    ) async -> [String: LocalRepoIdentity] {
        let fm = FileManager.default
        var dirs: [URL] = []
        var seenPaths = Set<String>()

        func addCandidate(_ url: URL) {
            let std = url.standardizedFileURL.path
            guard seenPaths.insert(std).inserted else { return }
            if fm.fileExists(atPath: url.appendingPathComponent(".git").path) {
                dirs.append(url)
            }
        }

        // Check repos configured in dag-runner-env.sh (`NECTERE_COMLINK_REPO_ROOTS`).
        let envURL = NodeLabelsStore.defaultEnvScriptURL(home: home, config: config)
        if let content = try? String(contentsOf: envURL, encoding: .utf8) {
            for raw in content.split(separator: "\n") {
                let line = raw.trimmingCharacters(in: .whitespaces)
                guard !line.hasPrefix("#") else { continue }
                var body = line
                if body.hasPrefix("export ") {
                    body = String(body.dropFirst("export ".count)).trimmingCharacters(in: .whitespaces)
                }
                guard body.hasPrefix("NECTERE_COMLINK_REPO_ROOTS=") else { continue }
                var val = String(body.dropFirst("NECTERE_COMLINK_REPO_ROOTS=".count)).trimmingCharacters(in: .whitespaces)
                if (val.hasPrefix("\"") && val.hasSuffix("\"")) || (val.hasPrefix("'") && val.hasSuffix("'")) {
                    val = String(val.dropFirst().dropLast())
                }
                for part in val.split(whereSeparator: { $0 == "," || $0 == ":" }) {
                    let p = part.trimmingCharacters(in: .whitespaces)
                    if !p.isEmpty {
                        addCandidate(URL(fileURLWithPath: p, isDirectory: true))
                    }
                }
            }
        }

        let reposRoot = home.appendingPathComponent("repos", isDirectory: true)
        if let entries = try? fm.contentsOfDirectory(
            at: reposRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                if dirs.count >= maxRepos { break }
                addCandidate(entry)
            }
        }

        let boundedDirs = Array(dirs.prefix(maxRepos))
        return await withTaskGroup(of: LocalRepoIdentity?.self) { group in
            for dir in boundedDirs {
                group.addTask {
                    await fingerprintRepo(at: dir)
                }
            }
            var map: [String: LocalRepoIdentity] = [:]
            for await ident in group {
                if let ident {
                    map[ident.fingerprint] = ident
                }
            }
            return map
        }
    }

    private final class CaptureBox: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private var resumed = false
        private let continuation: CheckedContinuation<LocalRepoIdentity?, Never>

        init(_ continuation: CheckedContinuation<LocalRepoIdentity?, Never>) {
            self.continuation = continuation
        }

        func append(_ chunk: Data) {
            guard !chunk.isEmpty else { return }
            lock.lock()
            data.append(chunk)
            lock.unlock()
        }

        func drainData(appending tail: Data) -> Data {
            lock.lock()
            if !tail.isEmpty { data.append(tail) }
            let copy = data
            lock.unlock()
            return copy
        }

        func finish(_ ident: LocalRepoIdentity?) {
            lock.lock()
            if resumed {
                lock.unlock()
                return
            }
            resumed = true
            lock.unlock()
            continuation.resume(returning: ident)
        }
    }

    private static func fingerprintRepo(at dir: URL) async -> LocalRepoIdentity? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        proc.arguments = [
            "-C", dir.path,
            "rev-list", "--max-parents=0",
            "--exclude=refs/stash",
            "--exclude=refs/nectere/*",
            "--exclude=refs/notes/*",
            "--exclude=refs/original/*",
            "--all", "HEAD", "--",
        ]
        proc.standardInput = FileHandle.nullDevice
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        return await withCheckedContinuation { cont in
            let box = CaptureBox(cont)

            outPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    box.append(chunk)
                }
            }

            proc.terminationHandler = { p in
                outPipe.fileHandleForReading.readabilityHandler = nil
                let tail = outPipe.fileHandleForReading.readDataToEndOfFile()
                let copy = box.drainData(appending: tail)
                guard p.terminationStatus == 0,
                      let text = String(data: copy, encoding: .utf8) else {
                    box.finish(nil)
                    return
                }
                let roots = Array(Set(
                    text.split(whereSeparator: \.isNewline)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { $0.count == 40 || $0.count == 64 }
                ))
                guard !roots.isEmpty else {
                    box.finish(nil)
                    return
                }
                let fp = computeFingerprint(sortedRootCommits: roots)
                box.finish(LocalRepoIdentity(name: dir.lastPathComponent, path: dir.path, fingerprint: fp))
            }

            do {
                try proc.run()
                try? outPipe.fileHandleForWriting.close()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) {
                    if proc.isRunning { proc.terminate() }
                }
            } catch {
                outPipe.fileHandleForReading.readabilityHandler = nil
                box.finish(nil)
            }
        }
    }
}
