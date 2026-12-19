import AppKit
import Foundation
import NectereKit

enum MenuBarMeshBadge: String, CaseIterable, Identifiable {
    case whenDegraded
    case always
    case off

    var id: String { rawValue }

    var fariMode: FariAppState.MeshBadgeMode {
        switch self {
        case .whenDegraded: return .whenDegraded
        case .always: return .always
        case .off: return .off
        }
    }

    init(fariMode: FariAppState.MeshBadgeMode) {
        switch fariMode {
        case .whenDegraded: self = .whenDegraded
        case .always: self = .always
        case .off: self = .off
        }
    }

    var label: String {
        switch self {
        case .whenDegraded: return "When Degraded"
        case .always: return "Always"
        case .off: return "Off"
        }
    }
}

extension MeshPlacementPolicy {
    var fariPolicy: FariAppState.PlacementPolicy {
        switch self {
        case .autoResource: return .autoResource
        case .preferMesh: return .preferMesh
        case .localOnly: return .localOnly
        case .meshOnly: return .meshOnly
        }
    }
}

extension NodeSchedulingMode {
    var fariMode: FariAppState.SchedulingMode {
        switch self {
        case .schedulable: return .schedulable
        case .deprioritized: return .deprioritized
        case .drained: return .drained
        }
    }
}

extension PeerHealthKind {
    var fariHealth: FariAppState.PeerHealth {
        switch self {
        case .online: return .online
        case .drained: return .drained
        case .edgeOnly: return .edgeOnly
        case .reconnecting: return .reconnecting
        case .offline: return .offline
        }
    }
}

extension MeshOverallStatus {
    var fariStatus: FariAppState.MeshStatus {
        switch self {
        case .healthy: return .healthy
        case .degraded: return .degraded
        case .reconnecting: return .reconnecting
        case .unconfigured: return .unconfigured
        }
    }
}

extension NodeUpdatePhase {
    var fariStage: FariAppState.UpdateStage {
        switch self {
        case .idle: return .idle
        case .confirmingBusy: return .confirmingBusy
        case .running: return .running
        case .launchedInTerminal: return .launchedInTerminal
        case .succeeded: return .succeeded
        case .failed: return .failed
        }
    }

    func canTransition(via event: FariAppState.UpdateEvent, to expected: FariAppState.UpdateStage) -> Bool {
        (try? FariAppState.nextUpdateStage(stage: fariStage, event: event)) == expected
    }
}

extension MaintenancePipelineStep {
    var fariStep: FariAppState.MaintenanceStep {
        switch self {
        case .tainting: return .draining
        case .draining: return .waitingActive
        case .maintaining: return .executing
        case .verifying: return .verifying
        case .completed: return .done
        }
    }

    func nextStep(via event: FariAppState.MaintenanceEvent) -> FariAppState.MaintenanceStep {
        (try? FariAppState.nextMaintenanceStep(step: fariStep, event: event)) ?? fariStep
    }
}

enum MeshSnapshotCache {
    static var cacheURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/NectereBar/mesh-snapshot.json")
    }

    static func load() -> MeshSnapshot? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(MeshSnapshot.self, from: data)
    }

    static func save(_ snapshot: MeshSnapshot) {
        let url = cacheURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }
}

@MainActor
final class MeshStore: ObservableObject {
    private enum DefaultsKey {
        static let menuBarMeshBadge = "menuBarMeshBadge"
        static let quotaRouterFloorPct = "quotaRouterFloorPct"
    }

    static let pollIntervalSeconds: TimeInterval = 30
    static let versionProbeTTLSeconds: TimeInterval = 120
    static let secondaryTabTTLSeconds: TimeInterval = 15
    static let localNodeKey = "__local__"

    @Published var config: NectereBarConfig
    @Published var snapshot: MeshSnapshot?
    @Published var ignoredPeers: Set<String>
    @Published var placementPolicy: MeshPlacementPolicy = .autoResource
    @Published var isSavingPolicy = false
    @Published var isReconnecting = false
    @Published var nodeLabelsStatus: NodeLabelsConfigStatus
    @Published var isRefreshing = false
    @Published var isProbingVersions = false
    @Published var localVersion: NodeVersionInfo?
    @Published var upstreamRef: UpstreamRefInfo?
    @Published var peerVersions: [String: NodeVersionInfo] = [:]
    @Published var updateStates: [String: NodeUpdatePhase] = [:]
    @Published var maintenancePipelines: [String: MaintenancePipelineState] = [:]
    @Published var localRepoMap: [String: LocalRepoIdentity] = [:]
    @Published var selectedCacheRepoFP: String?
    @Published var warmingRepoKeys: Set<String> = []
    @Published var warmedRepoKeys: Set<String> = []
    @Published var selectedRouterBucketID: String = "3p-wtu-daily"
    @Published var quotaRouterFloorPct: Int {
        didSet {
            let clamped = min(95, max(20, quotaRouterFloorPct))
            if clamped != quotaRouterFloorPct {
                quotaRouterFloorPct = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: DefaultsKey.quotaRouterFloorPct)
        }
    }
    @Published var systemSnapshot: SystemHygieneSnapshot?
    @Published var localDisk: LocalDiskUsage?
    @Published var isRefreshingSystem = false
    @Published var isPruningWorktrees = false
    @Published var lastSystemError: String?
    @Published var experimentsSnapshot: ExperimentsSnapshot?
    @Published var isRefreshingExperiments = false
    @Published var isMutatingExperiment = false
    @Published var lastExperimentsError: String?
    @Published var draftExperimentPcts: [String: Int] = [:]
    @Published var showingEpochBump = false
    @Published var epochBumpReason = ""
    @Published var lastError: String?
    @Published var expandedPeerIDs: Set<String> = []
    @Published var copiedMessage: String?
    @Published var menuBarBadge: MenuBarMeshBadge {
        didSet {
            UserDefaults.standard.set(menuBarBadge.rawValue, forKey: DefaultsKey.menuBarMeshBadge)
            onStatusChanged?()
        }
    }

    var onStatusChanged: (() -> Void)?

    private let client = NectereClient(timeoutSeconds: 5.0)
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var refreshTask: Task<Void, Never>?
    private var delayedRefreshTask: Task<Void, Never>?
    private var versionProbeTask: Task<Void, Never>?
    private var repoScanTask: Task<Void, Never>?
    private var systemRefreshTask: Task<Void, Never>?
    private var experimentsRefreshTask: Task<Void, Never>?
    private var lastVersionProbeAt: Date?
    private var updateTasks: [String: Task<Void, Never>] = [:]
    private var pipelineTasks: [String: Task<Void, Never>] = [:]
    private var copiedTask: Task<Void, Never>?

    init() {
        let loadedConfig = NectereBarConfig.load()
        self.config = loadedConfig
        let savedBadge = UserDefaults.standard.string(forKey: DefaultsKey.menuBarMeshBadge)
            .flatMap(MenuBarMeshBadge.init(rawValue:)) ?? .whenDegraded
        self.menuBarBadge = savedBadge
        let savedFloor = UserDefaults.standard.object(forKey: DefaultsKey.quotaRouterFloorPct) as? Int ?? 85
        self.quotaRouterFloorPct = min(95, max(20, savedFloor))
        self.ignoredPeers = loadedConfig.resolvedIgnoredPeers()
        let cached = MeshSnapshotCache.load()
        self.snapshot = cached
        self.placementPolicy = cached?.effectivePlacementPolicy ?? .autoResource
        self.nodeLabelsStatus = NodeLabelsStore.loadStatus(
            runtimeStartedAt: cached?.runtimeStartedAt,
            config: loadedConfig
        )
        self.localDisk = LocalDiskInspector.inspect()
    }

    var terminalDisplayName: String {
        let pref = (config.terminalApp ?? "auto").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if pref == "terminal" { return "Terminal" }
        if pref == "kitty" { return "Kitty" }
        return FileManager.default.fileExists(atPath: "/Applications/kitty.app") ? "Kitty" : "Terminal"
    }

    func openConfigFile() {
        let url = NectereBarConfig.defaultConfigURL()
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let starter = Data("{\n}\n".utf8)
            try? starter.write(to: url, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        NSWorkspace.shared.open(url)
    }

    var visiblePeers: [FederationPeerInfo] {
        snapshot?.visiblePeers(ignoring: ignoredPeers) ?? []
    }

    var overallStatus: MeshOverallStatus {
        snapshot?.overallStatus(ignoring: ignoredPeers) ?? .reconnecting
    }

    var drainedCount: Int {
        visiblePeers.filter { schedulingMode(for: $0) == .drained || $0.isDrainedByTaint }.count
    }

    func schedulingMode(for peer: FederationPeerInfo) -> NodeSchedulingMode {
        if let local = nodeLabelsStatus.modes[peer.displayName] ?? nodeLabelsStatus.modes[peer.peerNumber] {
            return local
        }
        return NodeLabelsStore.mode(for: peer.nodeTaints)
    }

    func isPendingTaintReload(for peer: FederationPeerInfo) -> Bool {
        guard peer.online,
              nodeLabelsStatus.configuredInEnvScript,
              !nodeLabelsStatus.needsDaemonRestart else {
            return false
        }
        let desired = schedulingMode(for: peer)
        let observed = NodeLabelsStore.mode(for: peer.nodeTaints)
        return desired != observed
    }

    func setPlacementPolicy(_ policy: MeshPlacementPolicy) {
        guard !isSavingPolicy, policy != placementPolicy else { return }
        let previous = placementPolicy
        placementPolicy = policy
        isSavingPolicy = true
        let cfg = config
        Task { [weak self] in
            guard let self else { return }
            do {
                let prefs = try await self.client.setPlacementPolicy(policy, config: cfg)
                self.placementPolicy = prefs.effectivePlacementPolicy
                self.lastError = nil
                self.showFeedback("Policy: \(self.placementPolicy.shortLabel)")
                self.onStatusChanged?()
            } catch {
                self.placementPolicy = previous
                self.lastError = "Failed to update policy: \(error.localizedDescription)"
            }
            self.isSavingPolicy = false
        }
    }

    func setSchedulingMode(_ mode: NodeSchedulingMode, for peer: FederationPeerInfo) {
        guard mode != schedulingMode(for: peer) else { return }
        do {
            try NodeLabelsStore.setMode(
                mode,
                forNode: peer.displayName,
                peerNumber: peer.peerNumber,
                at: nodeLabelsStatus.fileURL
            )
            nodeLabelsStatus = NodeLabelsStore.loadStatus(runtimeStartedAt: snapshot?.runtimeStartedAt, config: config)
            lastError = nil
            switch mode {
            case .drained:
                showFeedback("Draining \(peer.displayName)")
            case .deprioritized:
                showFeedback("Avoiding \(peer.displayName)")
            case .schedulable:
                showFeedback("Restored \(peer.displayName)")
            }
            scheduleDelayedRefresh(afterSeconds: 6)
        } catch {
            lastError = "Failed to update node-labels.json: \(error.localizedDescription)"
        }
    }

    func triggerReconnect() {
        guard !isReconnecting else { return }
        isReconnecting = true
        let cfg = config
        Task { [weak self] in
            guard let self else { return }
            do {
                let triggered = try await self.client.triggerComlinkReconnect(config: cfg)
                self.lastError = nil
                self.showFeedback(triggered ? "Reconnect triggered" : "Bridge already active")
                self.scheduleDelayedRefresh(afterSeconds: 3)
            } catch {
                self.lastError = "Reconnect failed: \(error.localizedDescription)"
            }
            self.isReconnecting = false
        }
    }

    private func scheduleDelayedRefresh(afterSeconds seconds: UInt64) {
        delayedRefreshTask?.cancel()
        delayedRefreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    var hasIssue: Bool {
        if lastError != nil { return true }
        guard let snapshot else { return false }
        let status = snapshot.overallStatus(ignoring: ignoredPeers)
        return status == .degraded || status == .reconnecting
    }

    func menuBarBadgeText() -> String? {
        let configured = snapshot?.federation.configured ?? false
        let show = (try? FariAppState.showMeshBadge(
            mode: menuBarBadge.fariMode,
            hasIssue: hasIssue,
            configured: configured
        )) ?? false
        guard show else { return nil }

        if let snapshot {
            if !snapshot.isBridgeConnected {
                return "M !"
            }
            if !snapshot.federation.configured {
                return nil
            }
            let online = snapshot.onlineCount(ignoring: ignoredPeers)
            let total = snapshot.totalCount(ignoring: ignoredPeers)
            return "M \(online)/\(total)"
        }
        return lastError != nil ? "M !" : nil
    }

    func start() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                self?.refresh()
            }
        }
        scheduleTimer()
        refresh()
        refreshLocalRepos()
        refreshSystem(force: true)
        refreshExperiments(force: true)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        refreshTask?.cancel()
        refreshTask = nil
        delayedRefreshTask?.cancel()
        delayedRefreshTask = nil
        versionProbeTask?.cancel()
        versionProbeTask = nil
        repoScanTask?.cancel()
        repoScanTask = nil
        systemRefreshTask?.cancel()
        systemRefreshTask = nil
        experimentsRefreshTask?.cancel()
        experimentsRefreshTask = nil
        for task in updateTasks.values { task.cancel() }
        updateTasks.removeAll()
        for task in pipelineTasks.values { task.cancel() }
        pipelineTasks.removeAll()
        copiedTask?.cancel()
        copiedTask = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    func refreshIfStale(maxAge: TimeInterval = 5) {
        if let snapshot, Date().timeIntervalSince(snapshot.fetchedAt) < maxAge, lastError == nil {
            refreshVersionsIfStale()
            return
        }
        refresh()
    }

    func refresh(forceVersions: Bool = false) {
        guard !isRefreshing else {
            if forceVersions { refreshVersions(force: true) }
            return
        }
        isRefreshing = true
        let freshConfig = NectereBarConfig.load()
        config = freshConfig
        ignoredPeers = freshConfig.resolvedIgnoredPeers()
        onStatusChanged?()

        refreshTask = Task { [weak self] in
            guard let self else { return }
            do {
                let fresh = try await self.client.fetchMeshSnapshot(includeOffline: true, config: freshConfig)
                if !Task.isCancelled {
                    self.snapshot = fresh
                    if let policy = fresh.placementPolicy {
                        self.placementPolicy = policy
                    }
                    self.nodeLabelsStatus = NodeLabelsStore.loadStatus(
                        runtimeStartedAt: fresh.runtimeStartedAt,
                        config: freshConfig
                    )
                    self.lastError = nil
                    MeshSnapshotCache.save(fresh)
                    if forceVersions {
                        self.refreshVersions(force: true)
                    } else {
                        self.refreshVersionsIfStale()
                    }
                }
            } catch {
                if !Task.isCancelled {
                    self.lastError = error.localizedDescription
                }
            }
            self.isRefreshing = false
            self.scheduleTimer()
            self.onStatusChanged?()
        }
    }

    // MARK: - Versions & Node Updates

    var localPluginURL: URL {
        config.resolvedLocalPluginURL(healthPluginRoot: snapshot?.health?.pluginRoot)
    }

    var localDrift: VersionDrift {
        guard let localVersion else { return .unknown }
        return localVersion.drift(against: upstreamRef?.sha, isUpstream: true)
    }

    var peerReferenceSHA: String? {
        upstreamRef?.sha ?? localVersion?.shortSHA
    }

    var peerReferenceIsUpstream: Bool {
        upstreamRef != nil
    }

    func versionInfo(for peer: FederationPeerInfo) -> NodeVersionInfo? {
        peerVersions[peer.id]
    }

    func drift(for peer: FederationPeerInfo) -> VersionDrift {
        guard let info = peerVersions[peer.id] else { return .unknown }
        return info.drift(against: peerReferenceSHA, isUpstream: peerReferenceIsUpstream)
    }

    var outdatedNodeCount: Int {
        var count = localDrift.isUpdateAvailable ? 1 : 0
        for peer in visiblePeers where drift(for: peer).isUpdateAvailable {
            count += 1
        }
        return count
    }

    func updateState(for key: String) -> NodeUpdatePhase {
        updateStates[key] ?? .idle
    }

    func existingLogURL(for key: String) -> URL? {
        let logKey = key == Self.localNodeKey ? "local" : key
        let url = NectereVersionInspector.updateLogURL(for: logKey)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func refreshVersionsIfStale() {
        let hasUnseenPeer = visiblePeers.contains { peerVersions[$0.id] == nil }
        if localVersion == nil || hasUnseenPeer {
            refreshVersions(force: true)
            return
        }
        if let last = lastVersionProbeAt,
           Date().timeIntervalSince(last) < Self.versionProbeTTLSeconds {
            return
        }
        refreshVersions(force: true)
    }

    func refreshVersions(force: Bool = true) {
        if !force, let last = lastVersionProbeAt,
           Date().timeIntervalSince(last) < Self.versionProbeTTLSeconds {
            return
        }
        versionProbeTask?.cancel()
        isProbingVersions = true
        let health = snapshot?.health
        let peers = visiblePeers
        let cfg = config

        versionProbeTask = Task { [weak self] in
            guard let self else { return }
            async let localTask = NectereVersionInspector.inspectLocal(health: health, config: cfg)
            async let upstreamTask = NectereVersionInspector.fetchUpstreamMainSHA(config: cfg)
            let probedPeers: [(String, NodeVersionInfo)] = await withTaskGroup(
                of: (String, NodeVersionInfo).self
            ) { group in
                for peer in peers {
                    group.addTask {
                        let info = await NectereVersionInspector.inspectPeer(peer, config: cfg)
                        return (peer.id, info)
                    }
                }
                var results: [(String, NodeVersionInfo)] = []
                for await pair in group {
                    results.append(pair)
                }
                return results
            }

            let local = await localTask
            let upstream = await upstreamTask
            guard !Task.isCancelled else { return }
            self.localVersion = local
            if let upstream {
                self.upstreamRef = upstream
            }
            var map = self.peerVersions
            for (id, info) in probedPeers {
                map[id] = info
            }
            self.peerVersions = map
            self.lastVersionProbeAt = Date()
            self.isProbingVersions = false
            self.onStatusChanged?()
        }
    }

    func requestLocalUpdate() {
        let key = Self.localNodeKey
        if updateState(for: key).isRunning { return }
        let active = snapshot?.federation.localActiveWorkers ?? 0
        if active > 0 {
            if case .confirmingBusy = updateState(for: key) {
                confirmLocalUpdate()
            } else {
                updateStates[key] = .confirmingBusy(activeWorkers: active)
            }
            return
        }
        confirmLocalUpdate()
    }

    func confirmLocalUpdate() {
        let key = Self.localNodeKey
        guard !updateState(for: key).isRunning else { return }
        let logURL = NectereVersionInspector.updateLogURL(for: "local")
        let pluginURL = localPluginURL
        let cfg = config
        updateStates[key] = .running(startedAt: Date(), statusLine: "Starting local update…", logURL: logURL)
        showFeedback("Updating local Nectere…")

        updateTasks[key]?.cancel()
        updateTasks[key] = Task { [weak self] in
            guard let self else { return }
            do {
                let summary = try await NectereVersionInspector.runLocalUpdate(
                    pluginURL: pluginURL,
                    logURL: logURL,
                    config: cfg
                ) { [weak self] line in
                    Task { @MainActor [weak self] in
                        guard let self, case .running(let started, _, let url) = self.updateStates[key] else { return }
                        self.updateStates[key] = .running(startedAt: started, statusLine: line, logURL: url)
                    }
                }
                self.updateStates[key] = .succeeded(finishedAt: Date(), summary: summary, logURL: logURL)
                self.showFeedback(summary)
                self.refreshVersions(force: true)
                self.scheduleDelayedRefresh(afterSeconds: 18)
            } catch NodeUpdateError.cancelled {
                self.updateStates[key] = .idle
                self.showFeedback("Update cancelled")
            } catch {
                self.updateStates[key] = .failed(
                    finishedAt: Date(),
                    message: error.localizedDescription,
                    logURL: logURL
                )
            }
            self.updateTasks.removeValue(forKey: key)
        }
    }

    func requestPeerUpdate(_ peer: FederationPeerInfo) {
        let key = peer.id
        if updateState(for: key).isRunning { return }
        guard peer.hostLabel != nil || peer.profileName != nil,
              NectereVersionInspector.isValidSSHHost(peer.sshHost(using: config)) else {
            showFeedback("Unknown SSH host")
            return
        }
        let active = peer.activeWorkers ?? 0
        if active > 0 {
            if case .confirmingBusy = updateState(for: key) {
                confirmPeerUpdate(peer)
            } else {
                updateStates[key] = .confirmingBusy(activeWorkers: active)
            }
            return
        }
        confirmPeerUpdate(peer)
    }

    func confirmPeerUpdate(_ peer: FederationPeerInfo) {
        let key = peer.id
        guard !updateState(for: key).isRunning else { return }
        let cfg = config
        let host = peer.sshHost(using: cfg)
        let display = peer.displayName
        let logURL = NectereVersionInspector.updateLogURL(for: host)

        updateStates[key] = .running(startedAt: Date(), statusLine: "Checking SSH mux…", logURL: logURL)
        updateTasks[key]?.cancel()
        updateTasks[key] = Task { [weak self] in
            guard let self else { return }
            let hasMux = await NectereVersionInspector.hasLiveControlMaster(sshHost: host, config: cfg)
            guard !Task.isCancelled else {
                self.updateStates[key] = .idle
                self.updateTasks.removeValue(forKey: key)
                return
            }
            if !hasMux {
                self.updateTasks.removeValue(forKey: key)
                self.openUpdateInTerminal(for: peer)
                return
            }
            self.updateStates[key] = .running(startedAt: Date(), statusLine: "Connecting to \(host)…", logURL: logURL)
            self.showFeedback("Updating \(display)…")
            do {
                let summary = try await NectereVersionInspector.runRemoteUpdateViaMux(
                    sshHost: host,
                    logURL: logURL,
                    config: cfg
                ) { [weak self] line in
                    Task { @MainActor [weak self] in
                        guard let self, case .running(let started, _, let url) = self.updateStates[key] else { return }
                        self.updateStates[key] = .running(startedAt: started, statusLine: line, logURL: url)
                    }
                }
                self.updateStates[key] = .succeeded(finishedAt: Date(), summary: summary, logURL: logURL)
                self.showFeedback("\(display): \(summary)")
                self.refreshVersions(force: true)
                self.scheduleDelayedRefresh(afterSeconds: 18)
            } catch NodeUpdateError.cancelled {
                self.updateStates[key] = .idle
                self.showFeedback("Cancelled \(display)")
            } catch {
                self.updateStates[key] = .failed(
                    finishedAt: Date(),
                    message: error.localizedDescription,
                    logURL: logURL
                )
            }
            self.updateTasks.removeValue(forKey: key)
        }
    }

    func cancelUpdate(for key: String) {
        updateTasks[key]?.cancel()
        updateTasks.removeValue(forKey: key)
        updateStates[key] = .idle
    }

    func dismissUpdateState(for key: String) {
        if !updateState(for: key).isRunning {
            updateStates[key] = .idle
        }
    }

    func openUpdateInTerminal(for peer: FederationPeerInfo) {
        let host = peer.sshHost(using: config)
        guard NectereVersionInspector.isValidSSHHost(host) else {
            showFeedback("Invalid SSH host")
            return
        }
        let cmd = NectereVersionInspector.interactiveSSHUpdateCommand(sshHost: host, config: config)
        let title = "Update \(peer.displayName)"
        if launchInTerminal(title: title, shellCommand: cmd) {
            updateStates[peer.id] = .launchedInTerminal(launchedAt: Date())
            showFeedback("Opened \(host) in \(terminalDisplayName)")
        } else {
            updateStates[peer.id] = .idle
            copyToPasteboard(cmd, feedback: "Copied update cmd")
        }
    }

    func openUpdateLog(at url: URL) {
        NSWorkspace.shared.open(url)
    }

    func copyLocalUpdateCommand() {
        let cmd = NectereVersionInspector.interactiveLocalUpdateCommand(pluginURL: localPluginURL, config: config)
        copyToPasteboard(cmd, feedback: "Copied local update")
    }

    func copyUpdateCommand(for peer: FederationPeerInfo) {
        let cmd = NectereVersionInspector.interactiveSSHUpdateCommand(
            sshHost: peer.sshHost(using: config),
            config: config
        )
        copyToPasteboard(cmd, feedback: "Copied update cmd")
    }

    // MARK: - Cache Matrix (Repo Warmth)

    var allWarmRepoFingerprints: [String] {
        var counts: [String: Int] = [:]
        for peer in visiblePeers {
            for fp in peer.warmRepoFingerprints ?? [] {
                counts[fp, default: 0] += 1
            }
        }
        return counts.keys.sorted { lhs, rhs in
            let lc = counts[lhs] ?? 0
            let rc = counts[rhs] ?? 0
            if lc != rc { return lc > rc }
            let ln = repoDisplayName(for: lhs)
            let rn = repoDisplayName(for: rhs)
            return ln.localizedCaseInsensitiveCompare(rn) == .orderedAscending
        }
    }

    func repoDisplayName(for fingerprint: String) -> String {
        if let local = localRepoMap[fingerprint] {
            return local.name
        }
        return String(fingerprint.prefix(8))
    }

    func isRepoWarm(_ fingerprint: String, on peer: FederationPeerInfo) -> Bool {
        if warmedRepoKeys.contains("\(peer.id):\(fingerprint)") { return true }
        return (peer.warmRepoFingerprints ?? []).contains(fingerprint)
    }

    func refreshLocalRepos() {
        repoScanTask?.cancel()
        let cfg = config
        repoScanTask = Task { [weak self] in
            let scanned = await LocalRepoScanner.scan(config: cfg)
            guard !Task.isCancelled, let self else { return }
            self.localRepoMap = scanned
            if self.selectedCacheRepoFP == nil {
                self.selectedCacheRepoFP = self.allWarmRepoFingerprints.first
            }
        }
    }

    func warmRepo(fingerprint: String, on peer: FederationPeerInfo) {
        let key = "\(peer.id):\(fingerprint)"
        guard !warmingRepoKeys.contains(key) else { return }
        let cfg = config
        let host = peer.sshHost(using: cfg)
        guard let local = localRepoMap[fingerprint],
              NectereVersionInspector.isValidRepoName(local.name),
              NectereVersionInspector.isValidSSHHost(host) else {
            showFeedback("Repo not matched locally")
            return
        }
        warmingRepoKeys.insert(key)
        let repoName = local.name
        let peerDisplay = peer.displayName
        Task { [weak self] in
            guard let self else { return }
            let hasMux = await NectereVersionInspector.hasLiveControlMaster(sshHost: host, config: cfg)
            if !hasMux {
                self.warmingRepoKeys.remove(key)
                let cmd = NectereVersionInspector.interactiveSSHWarmRepoCommand(
                    sshHost: host,
                    repoName: repoName,
                    config: cfg
                )
                if self.launchInTerminal(title: "Warm \(repoName) on \(peerDisplay)", shellCommand: cmd) {
                    self.showFeedback("Opened \(self.terminalDisplayName) for \(host)")
                } else {
                    self.copyToPasteboard(cmd, feedback: "Copied warm cmd")
                }
                return
            }
            do {
                let summary = try await NectereVersionInspector.runRemoteWarmRepoViaMux(
                    sshHost: host,
                    repoName: repoName,
                    config: cfg
                )
                self.warmedRepoKeys.insert(key)
                self.showFeedback("\(peerDisplay): \(summary)")
                self.scheduleDelayedRefresh(afterSeconds: 5)
            } catch {
                self.showFeedback("Warm failed: \(error.localizedDescription)")
            }
            self.warmingRepoKeys.remove(key)
        }
    }

    // MARK: - Safe Drain -> Maintain -> Restore Pipeline

    func pipelineState(for peerID: String) -> MaintenancePipelineState? {
        maintenancePipelines[peerID]
    }

    func startMaintenancePipeline(for peer: FederationPeerInfo, action: MaintenanceAction) {
        let peerID = peer.id
        guard maintenancePipelines[peerID]?.isActive != true else { return }
        let host = peer.sshHost(using: config)
        guard peer.hostLabel != nil || peer.profileName != nil,
              NectereVersionInspector.isValidSSHHost(host) else {
            showFeedback("Unknown SSH host")
            return
        }

        updateTasks[peerID]?.cancel()
        updateTasks.removeValue(forKey: peerID)
        updateStates[peerID] = .idle

        let prevMode = schedulingMode(for: peer)
        let display = peer.displayName
        let peerNumber = peer.peerNumber
        let logURL = NectereVersionInspector.updateLogURL(for: "maint-\(host)")

        maintenancePipelines[peerID] = MaintenancePipelineState(
            peerID: peerID,
            peerName: display,
            sshHost: host,
            action: action,
            step: .tainting,
            previousMode: prevMode,
            activeWorkersRemaining: peer.activeWorkers ?? 0,
            statusLine: "Writing NoSchedule drain taint…",
            logURL: logURL
        )

        pipelineTasks[peerID]?.cancel()
        pipelineTasks[peerID] = Task { [weak self] in
            guard let self else { return }
            await self.runMaintenancePipeline(
                peerID: peerID,
                peerName: display,
                peerNumber: peerNumber,
                sshHost: host,
                action: action,
                previousMode: prevMode,
                logURL: logURL
            )
            self.pipelineTasks.removeValue(forKey: peerID)
        }
    }

    private func runMaintenancePipeline(
        peerID: String,
        peerName: String,
        peerNumber: String,
        sshHost: String,
        action: MaintenanceAction,
        previousMode: NodeSchedulingMode,
        logURL: URL
    ) async {
        let cfg = config
        // Step 1: Taint NoSchedule
        do {
            try NodeLabelsStore.setMode(.drained, forNode: peerName, peerNumber: peerNumber, at: nodeLabelsStatus.fileURL)
            nodeLabelsStatus = NodeLabelsStore.loadStatus(runtimeStartedAt: snapshot?.runtimeStartedAt, config: cfg)
        } catch {
            maintenancePipelines[peerID] = MaintenancePipelineState(
                peerID: peerID, peerName: peerName, sshHost: sshHost, action: action,
                step: .tainting, previousMode: previousMode, statusLine: "Failed to write drain taint",
                logURL: logURL, errorMessage: error.localizedDescription
            )
            return
        }

        // Step 2: Drain active workers to 0
        maintenancePipelines[peerID] = MaintenancePipelineState(
            peerID: peerID, peerName: peerName, sshHost: sshHost, action: action,
            step: .draining, previousMode: previousMode,
            activeWorkersRemaining: visiblePeers.first(where: { $0.id == peerID })?.activeWorkers ?? 0,
            statusLine: "Waiting for daemon reload & 0 active workers…",
            logURL: logURL
        )

        let expectTaint = nodeLabelsStatus.configuredInEnvScript && !nodeLabelsStatus.needsDaemonRestart
        var sawIdleWithoutTaintCount = 0
        for _ in 0..<60 {
            if Task.isCancelled { return }
            if let fresh = try? await client.fetchMeshSnapshot(includeOffline: true, config: cfg) {
                self.snapshot = fresh
                self.nodeLabelsStatus = NodeLabelsStore.loadStatus(runtimeStartedAt: fresh.runtimeStartedAt, config: cfg)
                if let live = fresh.federation.peers.first(where: { $0.id == peerID }) {
                    let active = live.activeWorkers ?? 0
                    let tainted = live.isDrainedByTaint
                    maintenancePipelines[peerID] = MaintenancePipelineState(
                        peerID: peerID, peerName: peerName, sshHost: sshHost, action: action,
                        step: .draining, previousMode: previousMode, activeWorkersRemaining: active,
                        statusLine: active > 0
                            ? "Draining \(active) active worker\(active == 1 ? "" : "s")…"
                            : (expectTaint && !tainted ? "Waiting for drain taint hot-reload…" : "Idle & drained"),
                        logURL: logURL
                    )
                    if active == 0 {
                        if !expectTaint || tainted || sawIdleWithoutTaintCount >= 2 {
                            break
                        }
                        sawIdleWithoutTaintCount += 1
                    }
                }
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
        if Task.isCancelled { return }

        // Step 3: Maintain (via live SSH mux or explicit terminal handoff)
        let hasMux = await NectereVersionInspector.hasLiveControlMaster(sshHost: sshHost, config: cfg)
        if Task.isCancelled { return }

        if !hasMux {
            let cmd = action == .update
                ? NectereVersionInspector.interactiveSSHUpdateCommand(sshHost: sshHost, config: cfg)
                : NectereVersionInspector.interactiveSSHRestartCommand(sshHost: sshHost, config: cfg)
            let launched = launchInTerminal(title: "\(action.shortLabel) \(peerName)", shellCommand: cmd)
            if !launched {
                copyToPasteboard(cmd, feedback: "Copied maintenance cmd")
            }
            maintenancePipelines[peerID] = MaintenancePipelineState(
                peerID: peerID, peerName: peerName, sshHost: sshHost, action: action,
                step: .maintaining, previousMode: previousMode, activeWorkersRemaining: 0,
                statusLine: launched
                    ? "Node drained. Finish in \(terminalDisplayName), then click Done · Restore."
                    : "Node drained. Command copied — run it, then click Done · Restore.",
                logURL: logURL, openedInTerminal: true
            )
            return
        }

        maintenancePipelines[peerID] = MaintenancePipelineState(
            peerID: peerID, peerName: peerName, sshHost: sshHost, action: action,
            step: .maintaining, previousMode: previousMode, activeWorkersRemaining: 0,
            statusLine: action == .update ? "Running remote update…" : "Restarting remote daemon…",
            logURL: logURL
        )

        do {
            let summary: String
            switch action {
            case .update:
                summary = try await NectereVersionInspector.runRemoteUpdateViaMux(
                    sshHost: sshHost,
                    logURL: logURL,
                    config: cfg
                ) { [weak self] line in
                    Task { @MainActor [weak self] in
                        guard let self, let cur = self.maintenancePipelines[peerID], cur.step == .maintaining else { return }
                        self.maintenancePipelines[peerID] = MaintenancePipelineState(
                            peerID: cur.peerID, peerName: cur.peerName, sshHost: cur.sshHost,
                            action: cur.action, step: .maintaining, previousMode: cur.previousMode,
                            activeWorkersRemaining: 0, statusLine: line, logURL: cur.logURL
                        )
                    }
                }
            case .restartDaemon:
                summary = try await NectereVersionInspector.runRemoteRestartViaMux(
                    sshHost: sshHost,
                    logURL: logURL,
                    config: cfg
                ) { [weak self] line in
                    Task { @MainActor [weak self] in
                        guard let self, let cur = self.maintenancePipelines[peerID], cur.step == .maintaining else { return }
                        self.maintenancePipelines[peerID] = MaintenancePipelineState(
                            peerID: cur.peerID, peerName: cur.peerName, sshHost: cur.sshHost,
                            action: cur.action, step: .maintaining, previousMode: cur.previousMode,
                            activeWorkersRemaining: 0, statusLine: line, logURL: cur.logURL
                        )
                    }
                }
            }
            if Task.isCancelled { return }
            await finishPipelineVerifyAndRestore(
                peerID: peerID, peerName: peerName, peerNumber: peerNumber, sshHost: sshHost,
                action: action, previousMode: previousMode, logURL: logURL, summary: summary
            )
        } catch NodeUpdateError.cancelled {
            return
        } catch {
            maintenancePipelines[peerID] = MaintenancePipelineState(
                peerID: peerID, peerName: peerName, sshHost: sshHost, action: action,
                step: .maintaining, previousMode: previousMode, activeWorkersRemaining: 0,
                statusLine: "Failed (node kept drained for safety)",
                logURL: logURL, errorMessage: error.localizedDescription
            )
        }
    }

    func completeTerminalMaintenance(for peer: FederationPeerInfo) {
        let peerID = peer.id
        guard let cur = maintenancePipelines[peerID], cur.openedInTerminal else { return }
        pipelineTasks[peerID]?.cancel()
        pipelineTasks[peerID] = Task { [weak self] in
            guard let self else { return }
            await self.finishPipelineVerifyAndRestore(
                peerID: peerID,
                peerName: cur.peerName,
                peerNumber: peer.peerNumber,
                sshHost: cur.sshHost,
                action: cur.action,
                previousMode: cur.previousMode,
                logURL: cur.logURL,
                summary: "Terminal step completed"
            )
            self.pipelineTasks.removeValue(forKey: peerID)
        }
    }

    private func finishPipelineVerifyAndRestore(
        peerID: String,
        peerName: String,
        peerNumber: String,
        sshHost: String,
        action: MaintenanceAction,
        previousMode: NodeSchedulingMode,
        logURL: URL?,
        summary: String
    ) async {
        // Step 4: Verify peer online & helloVerified
        maintenancePipelines[peerID] = MaintenancePipelineState(
            peerID: peerID, peerName: peerName, sshHost: sshHost, action: action,
            step: .verifying, previousMode: previousMode, activeWorkersRemaining: 0,
            statusLine: "Verifying peer online & handshake…",
            logURL: logURL
        )

        let cfg = config
        // Allow a brief grace window for restart/reload to take effect.
        try? await Task.sleep(nanoseconds: 5_000_000_000)
        var verifiedOnline = false
        for _ in 0..<15 {
            if Task.isCancelled { return }
            if let fresh = try? await client.fetchMeshSnapshot(includeOffline: true, config: cfg) {
                self.snapshot = fresh
                if let live = fresh.federation.peers.first(where: { $0.id == peerID }),
                   live.online && (live.helloVerified ?? true) {
                    verifiedOnline = true
                    break
                }
            }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
        if Task.isCancelled { return }

        guard verifiedOnline else {
            maintenancePipelines[peerID] = MaintenancePipelineState(
                peerID: peerID, peerName: peerName, sshHost: sshHost, action: action,
                step: .verifying, previousMode: previousMode, activeWorkersRemaining: 0,
                statusLine: "Peer did not return online (kept drained)",
                logURL: logURL, errorMessage: "Timed out waiting for \(peerName) online handshake."
            )
            return
        }

        // Step 5: Restore previous scheduling mode (typically Normal)
        do {
            try NodeLabelsStore.setMode(previousMode, forNode: peerName, peerNumber: peerNumber, at: nodeLabelsStatus.fileURL)
            nodeLabelsStatus = NodeLabelsStore.loadStatus(runtimeStartedAt: snapshot?.runtimeStartedAt, config: cfg)
        } catch {
            maintenancePipelines[peerID] = MaintenancePipelineState(
                peerID: peerID, peerName: peerName, sshHost: sshHost, action: action,
                step: .verifying, previousMode: previousMode, activeWorkersRemaining: 0,
                statusLine: "Failed to restore scheduling",
                logURL: logURL, errorMessage: error.localizedDescription
            )
            return
        }

        maintenancePipelines[peerID] = MaintenancePipelineState(
            peerID: peerID, peerName: peerName, sshHost: sshHost, action: action,
            step: .completed, previousMode: previousMode, activeWorkersRemaining: 0,
            statusLine: "\(summary) · restored \(previousMode.shortLabel)",
            logURL: logURL
        )
        showFeedback("\(peerName) restored")
        refreshVersions(force: true)
        scheduleDelayedRefresh(afterSeconds: 12)
    }

    func abortMaintenancePipeline(for peer: FederationPeerInfo) {
        let peerID = peer.id
        pipelineTasks[peerID]?.cancel()
        pipelineTasks.removeValue(forKey: peerID)
        let restoreMode = maintenancePipelines[peerID]?.previousMode ?? .schedulable
        _ = try? NodeLabelsStore.setMode(restoreMode, forNode: peer.displayName, peerNumber: peer.peerNumber, at: nodeLabelsStatus.fileURL)
        nodeLabelsStatus = NodeLabelsStore.loadStatus(runtimeStartedAt: snapshot?.runtimeStartedAt, config: config)
        maintenancePipelines.removeValue(forKey: peerID)
        showFeedback("Restored \(peer.displayName) to \(restoreMode.shortLabel)")
        scheduleDelayedRefresh(afterSeconds: 6)
    }

    func dismissMaintenancePipeline(for peerID: String) {
        if maintenancePipelines[peerID]?.isActive != true {
            maintenancePipelines.removeValue(forKey: peerID)
        }
    }

    // MARK: - System Hygiene (`GET /api/debug/memory`, `GET/POST /api/worktrees`)

    var hasSystemAlert: Bool {
        if let frac = systemSnapshot?.memory?.heapFraction, frac >= 0.80 {
            return true
        }
        if (localDisk ?? systemSnapshot?.localDisk)?.isLowSpace == true {
            return true
        }
        if (systemSnapshot?.worktrees?.staleCount ?? 0) > 0 {
            return true
        }
        if visiblePeers.contains(where: { ($0.swapUsedBytes ?? 0) >= 1_073_741_824 }) {
            return true
        }
        return false
    }

    func refreshSystem(force: Bool = false) {
        localDisk = LocalDiskInspector.inspect()
        if !force, let snap = systemSnapshot,
           Date().timeIntervalSince(snap.fetchedAt) < Self.secondaryTabTTLSeconds,
           lastSystemError == nil {
            return
        }
        guard !isRefreshingSystem else { return }
        isRefreshingSystem = true
        systemRefreshTask?.cancel()
        let cfg = config
        systemRefreshTask = Task { [weak self] in
            guard let self else { return }
            do {
                let fresh = try await self.client.fetchSystemHygieneSnapshot(config: cfg)
                if !Task.isCancelled {
                    self.systemSnapshot = fresh
                    if let disk = fresh.localDisk {
                        self.localDisk = disk
                    }
                    self.lastSystemError = nil
                }
            } catch {
                if !Task.isCancelled {
                    self.lastSystemError = error.localizedDescription
                }
            }
            self.isRefreshingSystem = false
            self.onStatusChanged?()
        }
    }

    func pruneWorktrees() {
        guard !isPruningWorktrees else { return }
        isPruningWorktrees = true
        let cfg = config
        Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await self.client.pruneWorktrees(config: cfg)
                self.lastSystemError = nil
                if res.totalRemoved > 0 {
                    self.showFeedback("Pruned \(res.totalRemoved) worktree item\(res.totalRemoved == 1 ? "" : "s")")
                } else {
                    self.showFeedback("Worktrees clean (0 pruned)")
                }
                self.refreshSystem(force: true)
            } catch {
                self.lastSystemError = "Worktree prune failed: \(error.localizedDescription)"
            }
            self.isPruningWorktrees = false
        }
    }

    // MARK: - Experiments & JEV (`GET/POST /api/telemetry/experiments*`, `jev`, `graphs`)

    var hasExperimentsAlert: Bool {
        if lastExperimentsError != nil { return true }
        return (experimentsSnapshot?.awaitingGraduationCount ?? 0) > 0
    }

    func refreshExperiments(force: Bool = false) {
        if !force, let snap = experimentsSnapshot,
           Date().timeIntervalSince(snap.fetchedAt) < Self.secondaryTabTTLSeconds,
           lastExperimentsError == nil {
            return
        }
        guard !isRefreshingExperiments else { return }
        isRefreshingExperiments = true
        experimentsRefreshTask?.cancel()
        let cfg = config
        experimentsRefreshTask = Task { [weak self] in
            guard let self else { return }
            do {
                let fresh = try await self.client.fetchExperimentsSnapshot(config: cfg)
                if !Task.isCancelled {
                    self.experimentsSnapshot = fresh
                    for exp in fresh.experiments {
                        if self.draftExperimentPcts[exp.id] == nil {
                            self.draftExperimentPcts[exp.id] = exp.treatmentPct
                        }
                    }
                    self.lastExperimentsError = nil
                }
            } catch {
                if !Task.isCancelled {
                    self.lastExperimentsError = error.localizedDescription
                }
            }
            self.isRefreshingExperiments = false
            self.onStatusChanged?()
        }
    }

    func draftPct(for spec: ExperimentSpec) -> Int {
        draftExperimentPcts[spec.id] ?? spec.treatmentPct
    }

    func setDraftPct(_ pct: Int, for experimentID: String) {
        draftExperimentPcts[experimentID] = min(100, max(0, pct))
    }

    func saveExperimentPct(for spec: ExperimentSpec) {
        guard !isMutatingExperiment else { return }
        let targetPct = draftPct(for: spec)
        isMutatingExperiment = true
        let cfg = config
        Task { [weak self] in
            guard let self else { return }
            do {
                let updated = try await self.client.setExperimentPercentage(id: spec.id, treatmentPct: targetPct, config: cfg)
                self.draftExperimentPcts[spec.id] = updated.treatmentPct
                self.lastExperimentsError = nil
                self.showFeedback("\(spec.id): \(updated.treatmentPct)%")
                self.refreshExperiments(force: true)
            } catch {
                self.lastExperimentsError = "Failed to set %: \(error.localizedDescription)"
            }
            self.isMutatingExperiment = false
        }
    }

    func toggleExperimentState(for spec: ExperimentSpec) {
        guard !isMutatingExperiment, !spec.isTerminal else { return }
        let targetState = spec.isRunningLike ? "paused" : "running"
        isMutatingExperiment = true
        let cfg = config
        Task { [weak self] in
            guard let self else { return }
            do {
                let updated = try await self.client.setExperimentState(id: spec.id, state: targetState, config: cfg)
                self.draftExperimentPcts[spec.id] = updated.treatmentPct
                self.lastExperimentsError = nil
                self.showFeedback("\(spec.id): \(updated.state)")
                self.refreshExperiments(force: true)
            } catch {
                self.lastExperimentsError = "State change failed: \(error.localizedDescription)"
            }
            self.isMutatingExperiment = false
        }
    }

    func bumpRuntimeEpoch(reason: String) {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isMutatingExperiment, !trimmed.isEmpty else { return }
        isMutatingExperiment = true
        let ver = localVersion?.runtimeVersion
        let sha = localVersion?.shortSHA
        let cfg = config
        Task { [weak self] in
            guard let self else { return }
            do {
                let ep = try await self.client.bumpRuntimeEpoch(reason: trimmed, runtimeVersion: ver, gitSHA: sha, config: cfg)
                self.lastExperimentsError = nil
                self.showFeedback("Bumped to Epoch \(ep.epoch)")
                self.refreshExperiments(force: true)
            } catch {
                self.lastExperimentsError = "Epoch bump failed: \(error.localizedDescription)"
            }
            self.isMutatingExperiment = false
        }
    }

    private func launchInTerminal(title: String, shellCommand: String) -> Bool {
        let fm = FileManager.default
        let pref = (config.terminalApp ?? "auto").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let envPrefix = "export PATH=\(NectereVersionInspector.shellQuote(NectereVersionInspector.enrichedPATH())); "
        let fullCmd = envPrefix + shellCommand

        if pref != "terminal" {
            let kittenPath = "/Applications/kitty.app/Contents/MacOS/kitten"
            let kittyApp = "/Applications/kitty.app"

            if fm.isExecutableFile(atPath: kittenPath) {
                let tempDir = fm.temporaryDirectory
                if let entries = try? fm.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: [.contentModificationDateKey]) {
                    let sockets = entries
                        .filter { $0.lastPathComponent.hasPrefix("kitty.sock") }
                        .sorted { lhs, rhs in
                            let ld = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                            let rd = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                            return ld > rd
                        }
                    for sock in sockets {
                        let proc = Process()
                        proc.executableURL = URL(fileURLWithPath: kittenPath)
                        proc.arguments = [
                            "@", "--to", "unix:\(sock.path)",
                            "launch", "--type=tab", "--hold", "--title", title,
                            "/bin/zsh", "-lc", fullCmd,
                        ]
                        proc.standardOutput = FileHandle.nullDevice
                        proc.standardError = FileHandle.nullDevice
                        if (try? proc.run()) != nil {
                            proc.waitUntilExit()
                            if proc.terminationStatus == 0 {
                                if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "net.kovidgoyal.kitty").first {
                                    app.activate()
                                }
                                return true
                            }
                        }
                    }
                }
            }

            if fm.fileExists(atPath: kittyApp) {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                proc.arguments = [
                    "-na", kittyApp, "--args",
                    "--hold", "--title", title,
                    "/bin/zsh", "-lc", fullCmd,
                ]
                proc.standardOutput = FileHandle.nullDevice
                proc.standardError = FileHandle.nullDevice
                if (try? proc.run()) != nil {
                    proc.waitUntilExit()
                    if proc.terminationStatus == 0 {
                        return true
                    }
                }
            }

            if pref == "kitty" {
                return false
            }
        }

        // Generic macOS Terminal.app fallback (passes command via argv to avoid AppleScript escaping issues).
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = [
            "-e", "on run argv",
            "-e", "tell application \"Terminal\"",
            "-e", "activate",
            "-e", "do script (item 1 of argv)",
            "-e", "end tell",
            "-e", "end run",
            "--", fullCmd,
        ]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        if (try? proc.run()) != nil {
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        }
        return false
    }

    func toggleExpanded(_ peerID: String) {
        if expandedPeerIDs.contains(peerID) {
            expandedPeerIDs.remove(peerID)
        } else {
            expandedPeerIDs.insert(peerID)
        }
    }

    func copySummary() {
        guard let snapshot else { return }
        let text = NectereFormatters.plainTextSummary(for: snapshot, ignoring: ignoredPeers)
        copyToPasteboard(text, feedback: "Copied mesh summary")
    }

    func copyCommand(_ command: String, feedback: String = "Copied command") {
        copyToPasteboard(command, feedback: feedback)
    }

    private func copyToPasteboard(_ text: String, feedback: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        showFeedback(feedback)
    }

    private func showFeedback(_ message: String) {
        copiedTask?.cancel()
        copiedMessage = message
        copiedTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            self?.copiedMessage = nil
        }
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let interval = Self.pollIntervalSeconds
        let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        t.tolerance = 5.0
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}
