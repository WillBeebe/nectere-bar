import Foundation
import Testing
@testable import NectereKit

@Suite("NectereKit")
struct NectereKitTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("nectere-bar-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - NectereBarConfig

    @Test("Config defaults and missing file fallback")
    func configDefaultsAndMissingFileFallback() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let missing = tempDir.appendingPathComponent("does-not-exist.json")
        let cfg = NectereBarConfig.load(from: missing, home: tempDir)
        #expect(cfg == .default)
        #expect(cfg.resolvedUpstreamURL() == "https://github.com/WillBeebe/nectere.git")
        #expect(cfg.resolvedUpstreamBranch() == "main")
        #expect(cfg.resolvedWatchdogStateURL(home: tempDir) == nil)
        #expect(cfg.resolvedWatchdogPlistURL(home: tempDir) == nil)
        #expect(cfg.resolvedSSHHost(for: "worker-1") == "worker-1")
        #expect(!cfg.resolvedRemotePluginDirs().isEmpty)
        #expect(cfg.resolvedIgnoredPeers(home: tempDir).isEmpty)
    }

    @Test("Config JSON round-trip and path expansion")
    func configJSONRoundTripAndPathExpansion() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let rawJSON = """
        {
          "ssh_binary": "/usr/bin/ssh",
          "local_repo_dir": "~/code/nectere",
          "local_plugin_dir": "$HOME/.local/share/nectere-plugin",
          "upstream_branch": "release",
          "plugin_data_roots": ["~/custom/plugin_data"],
          "remote_plugin_dirs": ["$HOME/.nectere"],
          "host_aliases": {
            "edge-node": "edge-ssh"
          },
          "ignored_peers": ["dev-box", "staging-1"],
          "remote_update_command": "echo update",
          "remote_restart_command": "echo restart",
          "remote_disk_check_command": "df -h",
          "watchdog_state_path": "~/.local/state/mesh-watch.json",
          "watchdog_dry_run_command": "~/.local/bin/mesh-watch --dry-run",
          "bridge_recovery_label": "Check bridge",
          "bridge_recovery_command": "ssh hub true",
          "multi_peer_recovery_label": "Warmup mesh",
          "multi_peer_recovery_command": "ssh hub uptime",
          "peer_recovery_label": "Refresh auth",
          "peer_recovery_command": "refresh-auth {host}",
          "terminal_app": "terminal"
        }
        """
        let configURL = tempDir.appendingPathComponent("config.json")
        try Data(rawJSON.utf8).write(to: configURL)

        let cfg = NectereBarConfig.load(from: configURL, home: tempDir)
        #expect(cfg.resolvedSSHBinary() == "/usr/bin/ssh")
        #expect(cfg.resolvedLocalRepoURL(home: tempDir).path == tempDir.appendingPathComponent("code/nectere").path)
        #expect(cfg.resolvedLocalPluginURL(home: tempDir).path == tempDir.appendingPathComponent(".local/share/nectere-plugin").path)
        #expect(cfg.resolvedUpstreamBranch() == "release")
        #expect(cfg.resolvedExtraPluginDataRoots(home: tempDir).map(\.path) == [tempDir.appendingPathComponent("custom/plugin_data").path])
        #expect(cfg.resolvedRemotePluginDirs() == ["$HOME/.nectere"])
        #expect(cfg.resolvedSSHHost(for: "edge-node") == "edge-ssh")
        #expect(cfg.resolvedSSHHost(for: "worker-2") == "worker-2")
        #expect(cfg.resolvedIgnoredPeers(home: tempDir) == Set(["dev-box", "staging-1"]))
        #expect(cfg.resolvedWatchdogStateURL(home: tempDir)?.path == tempDir.appendingPathComponent(".local/state/mesh-watch.json").path)
        #expect(cfg.terminalApp == "terminal")
    }

    @Test("Path expansion edge cases")
    func expandPathEdgeCases() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        #expect(NectereBarConfig.expandPath("~", home: tempDir).path == tempDir.path)
        #expect(NectereBarConfig.expandPath("~/a/b", home: tempDir).path == tempDir.appendingPathComponent("a/b").path)
        #expect(NectereBarConfig.expandPath("$HOME/x", home: tempDir).path == tempDir.appendingPathComponent("x").path)
        #expect(NectereBarConfig.expandPath("/tmp/foo", home: tempDir).path == "/tmp/foo")
    }

    // MARK: - Federation Models & Telemetry Units

    @Test("Peer telemetry decoding and CPU pressure scaling (/1000)")
    func peerTelemetryDecodingAndCPUPressureScaling() throws {
        let json = """
        {
          "peer_number": "peer-0001",
          "peer_short_id": "p0001",
          "host_label": "worker-alpha",
          "state": "connected",
          "online": true,
          "eligible": true,
          "max_local_workers": 8,
          "active_workers": 2,
          "free_slots": 6,
          "load_1m_milli": 2350,
          "cpu_psi_avg10_milli": 1750,
          "mem_total_bytes": 68719476736,
          "mem_avail_bytes": 34359738368,
          "runtime_version": "0.9.4",
          "git_sha": "abcdef1234567890"
        }
        """
        let peer = try JSONDecoder().decode(FederationPeerInfo.self, from: Data(json.utf8))
        #expect(peer.displayName == "worker-alpha")
        #expect(peer.healthKind == .online)
        #expect(abs((peer.load1m ?? -1) - 2.35) < 0.001)
        #expect(abs((peer.cpuPressurePct ?? -1) - 1.75) < 0.001)
        #expect(peer.reportedVersion == "0.9.4")

        let cfg = NectereBarConfig(hostAliases: ["worker-alpha": "alpha.internal"])
        #expect(peer.sshHost(using: cfg) == "alpha.internal")
        #expect(peer.sshHost(using: .default) == "worker-alpha")
    }

    @Test("Peer health states and snapshot aggregates")
    func peerHealthStatesAndSnapshotAggregates() throws {
        let json = """
        {
          "configured": true,
          "bridge_state": "connected",
          "peer_count": 3,
          "online_count": 2,
          "eligible_count": 1,
          "peers": [
            {"peer_number": "p1", "host_label": "w1", "state": "connected", "online": true, "eligible": true, "max_local_workers": 6, "free_slots": 4, "active_workers": 2},
            {"peer_number": "p2", "host_label": "edge", "state": "connected", "online": true, "eligible": false, "ineligible_reason": "peer_rejects_self", "max_local_workers": 4, "free_slots": 4},
            {"peer_number": "p3", "host_label": "ignored-dev", "state": "reconnecting", "online": false, "eligible": false, "max_local_workers": 4, "free_slots": 0}
          ]
        }
        """
        let fed = try JSONDecoder().decode(FederationPeersSnapshot.self, from: Data(json.utf8))
        let snap = MeshSnapshot(runtimePID: 42, runtimePort: 8080, health: nil, federation: fed, watchdog: nil)

        #expect(snap.overallStatus(ignoring: []) == .degraded)
        #expect(snap.overallStatus(ignoring: ["ignored-dev"]) == .healthy)
        #expect(snap.overallStatus(ignoring: ["p3"]) == .healthy)
        #expect(snap.onlineCount(ignoring: ["ignored-dev"]) == 2)
        #expect(snap.eligibleCount(ignoring: ["ignored-dev"]) == 1)
        #expect(snap.remoteFreeSlots(ignoring: ["ignored-dev"]) == 8)
        #expect(snap.remoteMaxSlots(ignoring: ["ignored-dev"]) == 10)
    }

    // MARK: - Version Drift & Input Validation

    @Test("Version drift comparison")
    func versionDriftComparison() {
        let info = NodeVersionInfo(runtimeVersion: "0.8.1", gitSHA: "a1b2c3d49999", source: .comlink)
        #expect(info.shortSHA == "a1b2c3d4")
        #expect(info.displayLabel == "0.8.1 · a1b2c3d4")
        #expect(info.drift(against: "A1B2C3D4", isUpstream: true) == .current(target: "A1B2C3D4", isUpstream: true))
        #expect(info.drift(against: "deadbeef", isUpstream: true) == .updateAvailable(target: "deadbeef", isUpstream: true))
        #expect(info.drift(against: nil, isUpstream: true) == .unknown)
    }

    @Test("Host and repo name validation")
    func hostAndRepoNameValidation() {
        #expect(NectereVersionInspector.isValidSSHHost("worker-1.example.com"))
        #expect(NectereVersionInspector.isValidSSHHost("node_01"))
        #expect(!NectereVersionInspector.isValidSSHHost(""))
        #expect(!NectereVersionInspector.isValidSSHHost("-oProxyCommand=evil"))
        #expect(!NectereVersionInspector.isValidSSHHost("host;rm -rf /"))
        #expect(!NectereVersionInspector.isValidSSHHost("host name"))

        #expect(NectereVersionInspector.isValidRepoName("nectere-bar"))
        #expect(NectereVersionInspector.isValidRepoName("my_repo.v2"))
        #expect(!NectereVersionInspector.isValidRepoName(""))
        #expect(!NectereVersionInspector.isValidRepoName("../escape"))
        #expect(!NectereVersionInspector.isValidRepoName(".hidden"))
        #expect(!NectereVersionInspector.isValidRepoName("-bad"))
        #expect(!NectereVersionInspector.isValidRepoName("repo;evil"))
    }

    @Test("Remote path quoting preserves leading $HOME")
    func shellQuoteRemotePath() {
        #expect(NectereVersionInspector.shellQuoteRemotePath("$HOME/.gemini/plugins") == "\"$HOME/\"'.gemini/plugins'")
        #expect(NectereVersionInspector.shellQuoteRemotePath("~/my dir") == "\"$HOME/\"'my dir'")
        #expect(NectereVersionInspector.shellQuoteRemotePath("/opt/nectere") == "'/opt/nectere'")
    }

    @Test("Generated shell commands pass bash -n and have no # comments")
    func generatedShellCommandsPassBashSyntaxAndHaveNoComments() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cfg = NectereBarConfig(sshBinary: "/usr/bin/ssh")
        let scripts: [String] = [
            NectereVersionInspector.localUpdateScript(home: tempDir, config: cfg),
            NectereVersionInspector.remoteUpdateCommand(config: cfg),
            NectereVersionInspector.remoteRestartCommand(config: cfg),
            NectereVersionInspector.remoteWarmRepoCommand(repoName: "nectere"),
            NectereVersionInspector.interactiveSSHUpdateCommand(sshHost: "worker-1", config: cfg),
            NectereVersionInspector.interactiveLocalUpdateCommand(config: cfg),
            NectereVersionInspector.interactiveSSHRestartCommand(sshHost: "worker-1", config: cfg),
            NectereVersionInspector.interactiveSSHWarmRepoCommand(sshHost: "worker-1", repoName: "nectere", config: cfg),
            NectereVersionInspector.copyableDiskCheckCommand(sshHost: "worker-1", config: cfg),
        ]

        for script in scripts {
            for line in script.split(separator: "\n") {
                #expect(!line.trimmingCharacters(in: .whitespaces).hasPrefix("#"))
            }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/bash")
            proc.arguments = ["-n", "-c", script]
            let errPipe = Pipe()
            proc.standardError = errPipe
            try proc.run()
            proc.waitUntilExit()
            let errOut = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            #expect(proc.terminationStatus == 0, "bash -n failed: \(errOut)")
        }
    }

    // MARK: - Repo Fingerprint & Node Labels

    @Test("Repo fingerprint matches Nectere spec and is order-independent")
    func repoFingerprintMatchesNectereSpec() {
        let fp1 = LocalRepoScanner.computeFingerprint(sortedRootCommits: [
            "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
            "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
        ])
        let fp2 = LocalRepoScanner.computeFingerprint(sortedRootCommits: [
            "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
        ])
        #expect(fp1 == fp2)
        #expect(fp1.count == 64)
    }

    @Test("NodeLabelsStore preserves unrelated labels and taints")
    func nodeLabelsStorePreservesUnrelatedLabelsAndTaints() throws {
        let tempDir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let labelsURL = tempDir.appendingPathComponent("node-labels.json")
        let initial = NodeLabelsDocument(nodes: [
            "worker-1": NodeLabelOverride(
                labels: ["tier": "heavy"],
                taints: ["gpu=only:NoSchedule"]
            ),
        ])
        try JSONEncoder().encode(initial).write(to: labelsURL)

        let drained = try NodeLabelsStore.setMode(.drained, forNode: "worker-1", at: labelsURL)
        #expect(drained.nodes["worker-1"]?.labels == ["tier": "heavy"])
        #expect(Set(drained.nodes["worker-1"]?.taints ?? []) == Set(["gpu=only:NoSchedule", NodeLabelsStore.drainTaint]))
        #expect(NodeLabelsStore.mode(for: drained.nodes["worker-1"]?.taints) == .drained)

        let avoided = try NodeLabelsStore.setMode(.deprioritized, forNode: "worker-1", at: labelsURL)
        #expect(Set(avoided.nodes["worker-1"]?.taints ?? []) == Set(["gpu=only:NoSchedule", NodeLabelsStore.avoidTaint]))
        #expect(NodeLabelsStore.mode(for: avoided.nodes["worker-1"]?.taints) == .deprioritized)

        let restored = try NodeLabelsStore.setMode(.schedulable, forNode: "worker-1", at: labelsURL)
        #expect(restored.nodes["worker-1"]?.labels == ["tier": "heavy"])
        #expect(restored.nodes["worker-1"]?.taints == ["gpu=only:NoSchedule"])
        #expect(NodeLabelsStore.mode(for: restored.nodes["worker-1"]?.taints) == .schedulable)

        _ = try NodeLabelsStore.setMode(.drained, forNode: "worker-2", at: labelsURL)
        let cleaned = try NodeLabelsStore.setMode(.schedulable, forNode: "worker-2", at: labelsURL)
        #expect(cleaned.nodes["worker-2"] == nil)
    }

    // MARK: - Recovery Hints

    @Test("Recovery hints support both generic defaults and custom overrides")
    func recoveryHintsGenericAndCustom() {
        let generic = NectereBarConfig(sshBinary: "/usr/bin/ssh")
        #expect(NectereRecoveryHints.bridgeHint(config: generic).command == "dag-ctl daemon status")
        #expect(NectereRecoveryHints.multiPeerHint(config: generic) == nil)
        #expect(NectereRecoveryHints.watchdogDryRun(ignoredPeers: ["a"], config: generic) == nil)
        #expect(NectereRecoveryHints.peerHint(host: "worker-1", config: generic).command == "/usr/bin/ssh 'worker-1' true")

        let custom = NectereBarConfig(
            watchdogDryRunCommand: "mesh-watch --dry-run",
            bridgeRecoveryLabel: "Fix hub",
            bridgeRecoveryCommand: "ssh hub true",
            multiPeerRecoveryLabel: "Warmup all",
            multiPeerRecoveryCommand: "ssh hub warmup",
            peerRecoveryLabel: "Reauth",
            peerRecoveryCommand: "reauth {host}"
        )
        #expect(NectereRecoveryHints.bridgeHint(config: custom).label == "Fix hub")
        #expect(NectereRecoveryHints.multiPeerHint(config: custom)?.command == "ssh hub warmup")
        #expect(NectereRecoveryHints.peerHint(host: "w2", config: custom).command == "reauth w2")
        #expect(
            NectereRecoveryHints.watchdogDryRun(ignoredPeers: ["z", "a"], config: custom)?.command
                == "mesh-watch --dry-run --ignore-peers a,z"
        )
    }

    // MARK: - System & Experiment Telemetry Decoding

    @Test("Memory and worktrees telemetry decoding")
    func memoryAndWorktreesDecoding() throws {
        let memJSON = """
        {
          "num_goroutine": 88,
          "heap_objects_bytes": 104857600,
          "gomemlimit_bytes": 524288000,
          "gc_cycles_total": 12
        }
        """
        let mem = try JSONDecoder().decode(RuntimeMemorySnapshot.self, from: Data(memJSON.utf8))
        #expect(mem.effectiveLimitBytes == 524_288_000)
        #expect(abs((mem.heapFraction ?? 0) - 0.2) < 0.001)

        let unlimitedJSON = """
        {
          "num_goroutine": 10,
          "heap_objects_bytes": 1024,
          "gomemlimit_bytes": 9223372036854775807,
          "gc_cycles_total": 1
        }
        """
        let unlimited = try JSONDecoder().decode(RuntimeMemorySnapshot.self, from: Data(unlimitedJSON.utf8))
        #expect(unlimited.effectiveLimitBytes == nil)
        #expect(unlimited.heapFraction == nil)

        let wtJSON = """
        {
          "count": 2,
          "active_swarm_ids": ["swarm-live"],
          "worktrees": [
            {"swarm_id": "swarm-live", "orphan": false},
            {"swarm_id": "swarm-old", "orphan": false}
          ]
        }
        """
        let wt = try JSONDecoder().decode(WorktreesSnapshot.self, from: Data(wtJSON.utf8))
        #expect(wt.staleCount == 1)
    }

    @Test("LocalDiskUsage calculations, thresholds, and live inspection")
    func localDiskUsageAndFormatting() {
        let gib: UInt64 = 1_073_741_824
        let healthy = LocalDiskUsage(
            volumeName: "Macintosh HD",
            mountPath: "/Users/test",
            totalBytes: 1000 * gib,
            availableBytes: 700 * gib,
            rawFreeBytes: 650 * gib
        )
        #expect(healthy.usedBytes == 300 * gib)
        #expect(healthy.purgeableBytes == 50 * gib)
        #expect(healthy.usedPercent == 30)
        #expect(!healthy.isLowSpace)
        #expect(!healthy.isWarningSpace)

        let low = LocalDiskUsage(
            volumeName: "Macintosh HD",
            mountPath: "/Users/test",
            totalBytes: 500 * gib,
            availableBytes: 15 * gib,
            rawFreeBytes: 12 * gib
        )
        #expect(low.isLowSpace)
        #expect(low.isWarningSpace)
        #expect(low.usedPercent == 97)

        #expect(NectereFormatters.bytesCompact(2 * 1_099_511_627_776) == "2.0T")
        #expect(NectereFormatters.bytesCompact(926 * gib) == "926G")

        let live = LocalDiskInspector.inspect()
        #expect(live != nil)
        #expect((live?.totalBytes ?? 0) > 0)
        #expect((live?.availableBytes ?? 0) <= (live?.totalBytes ?? 0))
    }
}
