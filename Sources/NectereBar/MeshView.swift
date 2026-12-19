import Foundation
import NectereKit
import SwiftUI

enum MeshColor {
    static func forTone(_ tone: FariAppState.AlertTone) -> Color {
        switch tone {
        case .positive: return .green
        case .warning: return .orange
        case .critical: return .red
        case .accent: return .indigo
        case .info: return .teal
        case .muted: return .secondary
        }
    }

    static func forPeer(_ kind: PeerHealthKind) -> Color {
        let tone = (try? FariAppState.peerHealthTone(kind: kind.fariHealth)) ?? .muted
        return forTone(tone)
    }

    static func forStatus(_ status: MeshOverallStatus) -> Color {
        let tone = (try? FariAppState.meshStatusTone(status: status.fariStatus)) ?? .muted
        return forTone(tone)
    }
}

enum MeshSubView: String, CaseIterable, Identifiable {
    case nodes
    case caches

    var id: String { rawValue }

    var fariSubView: FariAppState.MeshSubView {
        switch self {
        case .nodes: return .nodes
        case .caches: return .caches
        }
    }

    var label: String {
        switch self {
        case .nodes: return "Nodes"
        case .caches: return "Caches"
        }
    }
}

struct MeshTabView: View {
    @ObservedObject var store: MeshStore
    let now: Date
    @AppStorage("selectedMeshSubView") private var subViewRaw: String = MeshSubView.nodes.rawValue

    private var subView: MeshSubView {
        MeshSubView(rawValue: subViewRaw) ?? .nodes
    }

    var body: some View {
        if let snapshot = store.snapshot {
            VStack(spacing: 0) {
                if let error = store.lastError {
                    banner(
                        color: .orange,
                        message: error,
                        hint: NectereRecoveryHints.watchdogDryRun(ignoredPeers: store.ignoredPeers, config: store.config),
                        showReconnect: false,
                        showRetry: true
                    )
                } else if !snapshot.federation.configured {
                    banner(
                        color: .secondary,
                        message: "Comlink federation is not configured on this daemon.",
                        hint: nil,
                        showReconnect: false,
                        showRetry: false
                    )
                } else if let issue = bridgeOrPeerBannerMessage(snapshot: snapshot) {
                    banner(
                        color: MeshColor.forStatus(snapshot.overallStatus(ignoring: store.ignoredPeers)),
                        message: issue,
                        hint: NectereRecoveryHints.primaryHint(
                            for: snapshot,
                            ignoring: store.ignoredPeers,
                            config: store.config
                        ),
                        showReconnect: !snapshot.isBridgeConnected,
                        showRetry: false
                    )
                }

                ScrollView(.vertical, showsIndicators: true) {
                    meshBody(snapshot: snapshot)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else if store.isRefreshing {
            VStack(spacing: 10) {
                ProgressView()
                    .controlSize(.regular)
                Text("Querying local Nectere daemon…")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = store.lastError {
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(.orange)
                Text(error)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    Button("Retry") { store.refresh() }
                        .controlSize(.small)
                    if let hint = NectereRecoveryHints.watchdogDryRun(ignoredPeers: store.ignoredPeers, config: store.config) {
                        Button(hint.label) {
                            withAnimation { store.copyCommand(hint.command) }
                        }
                        .controlSize(.small)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 18)
        } else {
            Text("No mesh data yet.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func bridgeOrPeerBannerMessage(snapshot: MeshSnapshot) -> String? {
        if !snapshot.isBridgeConnected {
            var parts = ["Bridge \(snapshot.effectiveBridgeState)"]
            if let attempt = snapshot.federation.reconnectAttempt, attempt > 0 {
                parts.append("attempt \(attempt)")
            }
            if let retry = snapshot.federation.nextRetryDate {
                parts.append("retry in \(NectereFormatters.relativeFuture(retry, relativeTo: now))")
            }
            var msg = parts.joined(separator: " · ")
            if let err = snapshot.federation.lastError, !err.isEmpty {
                msg += " — \(err)"
            }
            return msg
        }
        let offline = store.visiblePeers.filter { !$0.online }
        if !offline.isEmpty {
            let names = offline.map(\.displayName).joined(separator: ", ")
            return "\(offline.count) peer\(offline.count == 1 ? "" : "s") reconnecting: \(names)"
        }
        return nil
    }

    private func banner(
        color: Color,
        message: String,
        hint: NectereRecoveryHints.Hint?,
        showReconnect: Bool,
        showRetry: Bool
    ) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(color)
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 10.5))
                .foregroundStyle(.primary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 4) {
                if showReconnect {
                    Button(store.isReconnecting ? "Reconnecting…" : "Reconnect") {
                        store.triggerReconnect()
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(color)
                    .disabled(store.isReconnecting)
                    .help("Skip Comlink backoff and retry immediately")
                }
                if let hint {
                    Button(hint.label) {
                        withAnimation { store.copyCommand(hint.command) }
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(color)
                }
                if showRetry {
                    Button("Retry") { store.refresh() }
                        .buttonStyle(.borderless)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(color)
                        .disabled(store.isRefreshing)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(color.opacity(0.12))
    }

    private func meshBody(snapshot: MeshSnapshot) -> some View {
        let peers = store.visiblePeers
        return VStack(alignment: .leading, spacing: 12) {
            summaryStrip(snapshot: snapshot)

            if snapshot.federation.configured {
                placementPolicyControl(snapshot: snapshot)
            }

            if subView == .nodes {
                localNodeSection(snapshot: snapshot)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(subView == .nodes ? "PEERS" : "REPO & CACHE WARMTH")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .tracking(0.6)
                    Spacer()
                    if subView == .nodes {
                        if store.isProbingVersions {
                            Text("Checking…")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        } else {
                            Button {
                                store.refreshVersions(force: true)
                            } label: {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Re-check local binary, upstream branch, and peers with live SSH muxes (never prompts for SSH auth)")
                        }
                    }

                    HStack(spacing: 2) {
                        ForEach(MeshSubView.allCases) { mode in
                            let selected = subView == mode
                            Button {
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    subViewRaw = mode.rawValue
                                }
                                if mode == .caches && store.localRepoMap.isEmpty {
                                    store.refreshLocalRepos()
                                }
                            } label: {
                                Text(mode.label)
                                    .font(.system(size: 9.5, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        selected ? Color.accentColor.opacity(0.16) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .padding(.horizontal, 4)

                if peers.isEmpty {
                    Text("No peers reported.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                } else if subView == .caches {
                    MeshCacheMatrixView(store: store, peers: peers)
                } else {
                    VStack(spacing: 6) {
                        ForEach(peers) { peer in
                            MeshPeerRow(
                                peer: peer,
                                config: store.config,
                                terminalLabel: store.terminalDisplayName,
                                now: now,
                                schedulingMode: store.schedulingMode(for: peer),
                                isPendingReload: store.isPendingTaintReload(for: peer),
                                nodeLabelsConfigured: store.nodeLabelsStatus.configuredInEnvScript,
                                needsDaemonRestart: store.nodeLabelsStatus.needsDaemonRestart,
                                versionInfo: store.versionInfo(for: peer),
                                drift: store.drift(for: peer),
                                isProbingVersion: store.isProbingVersions && store.versionInfo(for: peer) == nil,
                                updateState: store.updateState(for: peer.id),
                                pipelineState: store.pipelineState(for: peer.id),
                                existingLogURL: store.existingLogURL(for: peer.sshHost(using: store.config)),
                                isExpanded: store.expandedPeerIDs.contains(peer.id),
                                onToggle: {
                                    withAnimation(.easeInOut(duration: 0.14)) {
                                        store.toggleExpanded(peer.id)
                                    }
                                },
                                onSetScheduling: { mode in
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        store.setSchedulingMode(mode, for: peer)
                                    }
                                },
                                onUpdate: {
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        store.requestPeerUpdate(peer)
                                    }
                                },
                                onConfirmUpdate: {
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        store.confirmPeerUpdate(peer)
                                    }
                                },
                                onCancelUpdate: {
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        store.cancelUpdate(for: peer.id)
                                    }
                                },
                                onDismissUpdate: {
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        store.dismissUpdateState(for: peer.id)
                                    }
                                },
                                onStartPipeline: { action in
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        store.startMaintenancePipeline(for: peer, action: action)
                                    }
                                },
                                onCompleteTerminalPipeline: {
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        store.completeTerminalMaintenance(for: peer)
                                    }
                                },
                                onAbortPipeline: {
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        store.abortMaintenancePipeline(for: peer)
                                    }
                                },
                                onDismissPipeline: {
                                    withAnimation(.easeInOut(duration: 0.12)) {
                                        store.dismissMaintenancePipeline(for: peer.id)
                                    }
                                },
                                onOpenInTerminal: {
                                    store.openUpdateInTerminal(for: peer)
                                },
                                onOpenLog: { url in
                                    store.openUpdateLog(at: url)
                                },
                                onCopyUpdate: {
                                    withAnimation { store.copyUpdateCommand(for: peer) }
                                },
                                onCopy: { cmd, label in
                                    withAnimation { store.copyCommand(cmd, feedback: label) }
                                }
                            )
                        }
                    }
                }
            }

            if let wd = snapshot.watchdog, let updated = wd.updatedAt {
                HStack(spacing: 6) {
                    Text("Watchdog: \(wd.lastStatus ?? "unknown")")
                    Text("·")
                    Text(updated)
                    Spacer()
                    Text("pid \(snapshot.runtimePID)")
                }
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    private func summaryStrip(snapshot: MeshSnapshot) -> some View {
        let online = snapshot.onlineCount(ignoring: store.ignoredPeers)
        let total = snapshot.totalCount(ignoring: store.ignoredPeers)
        let eligible = snapshot.eligibleCount(ignoring: store.ignoredPeers)
        let free = snapshot.remoteFreeSlots(ignoring: store.ignoredPeers)
        let maxS = snapshot.remoteMaxSlots(ignoring: store.ignoredPeers)
        let active = snapshot.remoteActiveWorkers(ignoring: store.ignoredPeers)
        let swarms = snapshot.health?.activeSwarms ?? 0
        let status = snapshot.overallStatus(ignoring: store.ignoredPeers)

        let drained = store.drainedCount
        let peerSubtitle = drained > 0 ? "\(eligible) elig · \(drained) drained" : "\(eligible) eligible"

        return HStack(spacing: 8) {
            summaryCard(
                title: "PEERS",
                value: "\(online)/\(total)",
                subtitle: peerSubtitle,
                dotColor: MeshColor.forStatus(status)
            )
            summaryCard(
                title: "FREE SLOTS",
                value: "\(free)/\(maxS)",
                subtitle: swarms > 0 ? "\(active) busy · \(swarms) swarm\(swarms == 1 ? "" : "s")" : "\(active) busy",
                dotColor: nil
            )
            summaryCard(
                title: "BRIDGE",
                value: snapshot.isBridgeConnected ? "Connected" : snapshot.effectiveBridgeState.capitalized,
                subtitle: snapshot.federation.dualLaneEnabled ? "dual-lane" : "single-lane",
                dotColor: snapshot.isBridgeConnected ? .green : .orange
            )
        }
    }

    private func placementPolicyControl(snapshot: MeshSnapshot) -> some View {
        let host = snapshot.federation.hostLabel ?? "local"
        let navModel = FariNavigation.NavigationModel(
            tabQuotas: false,
            tabMesh: true,
            tabSystem: false,
            tabExperiments: false,
            quotaAlert: false,
            meshAlert: store.hasIssue,
            systemAlert: store.hasSystemAlert,
            experimentsAlert: store.hasExperimentsAlert,
            showPolicyPicker: true,
            savingPolicy: store.isSavingPolicy,
            policyAuto: store.placementPolicy == .autoResource,
            policyPreferMesh: store.placementPolicy == .preferMesh,
            policyLocalOnly: store.placementPolicy == .localOnly,
            policyMeshOnly: store.placementPolicy == .meshOnly
        )
        let navFrame = (try? FariNavigation.render(navModel)) ?? FariNavigation.Frame()
        let policyNodes = navFrame.nodes
            .first(where: { $0.classes.contains("policy-picker") })?
            .children ?? []

        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("PLACEMENT POLICY")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
                Spacer()
                if store.isSavingPolicy {
                    Text("Saving…")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                } else {
                    Text(host)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 4)

            HStack(spacing: 4) {
                ForEach(Array(policyNodes.enumerated()), id: \.offset) { _, node in
                    let isSelected = node.pressed == true
                    let binding = (!node.disabled) ? node.bindingSlot.flatMap { navFrame.binding(for: $0) } : nil
                    Button {
                        if let intent = binding?.intent {
                            switch intent {
                            case .selectPolicyAuto:
                                store.setPlacementPolicy(.autoResource)
                            case .selectPolicyPreferMesh:
                                store.setPlacementPolicy(.preferMesh)
                            case .selectPolicyLocalOnly:
                                store.setPlacementPolicy(.localOnly)
                            case .selectPolicyMeshOnly:
                                store.setPlacementPolicy(.meshOnly)
                            case .selectQuotas, .selectMesh, .selectSystem, .selectExperiments:
                                break
                            }
                        }
                    } label: {
                        Text(node.text ?? node.label ?? "")
                            .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4.5)
                            .background(
                                isSelected ? Color.accentColor.opacity(0.18) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                            .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(node.disabled || binding == nil)
                    .help(node.title ?? "")
                }
            }
            .padding(3)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func localNodeSection(snapshot: MeshSnapshot) -> some View {
        let host = snapshot.federation.hostLabel ?? snapshot.health?.hostLabel ?? "this-mac"
        let free = snapshot.federation.localFreeSlots
        let maxW = snapshot.federation.localMaxWorkers ?? free
        let localInfo = store.localVersion
        let drift = store.localDrift
        let state = store.updateState(for: MeshStore.localNodeKey)
        let lsOK = snapshot.health?.lsConnected ?? true

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("THIS MAC")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
                if store.outdatedNodeCount > 0 {
                    Text("\(store.outdatedNodeCount) update\(store.outdatedNodeCount == 1 ? "" : "s")")
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                }
                Spacer()
                if let up = store.upstreamRef {
                    Text("origin/\(store.config.resolvedUpstreamBranch()) · \(up.sha)")
                        .font(.system(size: 9.5).monospaced())
                        .foregroundStyle(.tertiary)
                        .help("Latest upstream \(store.config.resolvedUpstreamBranch()) commit")
                }
            }
            .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center, spacing: 6) {
                    Circle()
                        .fill(lsOK ? Color.green : Color.orange)
                        .frame(width: 7, height: 7)

                    Text(host)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text("local")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.secondary.opacity(0.12), in: Capsule())

                    if localInfo?.gitDirty == true {
                        versionPill("dirty", tint: .orange)
                    } else {
                        driftPill(drift)
                    }

                    Spacer(minLength: 4)

                    NodeUpdateActionControl(
                        state: state,
                        isHighlighted: drift.isUpdateAvailable,
                        needsTerminal: false,
                        helpText: "Pull latest Nectere into local repo, rebuild, and atomically swap plugin (preserving dag-runner-env.sh & sidecar.json)",
                        onUpdate: {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                store.requestLocalUpdate()
                            }
                        },
                        onConfirm: {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                store.confirmLocalUpdate()
                            }
                        },
                        onCancel: {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                store.cancelUpdate(for: MeshStore.localNodeKey)
                            }
                        }
                    )
                }

                HStack(spacing: 5) {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                    if let label = localInfo?.displayLabel {
                        Text(label)
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.primary.opacity(0.85))
                            .textSelection(.enabled)
                    } else if store.isProbingVersions {
                        Text("checking…")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    } else {
                        Text("version unavailable")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                    Text("·")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                    Text("\(free)/\(maxW) free")
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    if let logURL = store.existingLogURL(for: MeshStore.localNodeKey), state == .idle {
                        Button("Log") {
                            store.openUpdateLog(at: logURL)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.tertiary)
                        .help("Open last local update log")
                    }
                    Button {
                        withAnimation { store.copyLocalUpdateCommand() }
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 9.5))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("Copy local update command")
                }

                if state != .idle && !isConfirming(state) {
                    NodeUpdateStatusStrip(
                        state: state,
                        showTerminalFallback: false,
                        onOpenLog: { store.openUpdateLog(at: $0) },
                        onOpenInTerminal: {},
                        onRetry: { store.requestLocalUpdate() },
                        onDismiss: {
                            withAnimation { store.dismissUpdateState(for: MeshStore.localNodeKey) }
                        }
                    )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func isConfirming(_ state: NodeUpdatePhase) -> Bool {
        if case .confirmingBusy = state { return true }
        return false
    }

    private func summaryCard(title: String, value: String, subtitle: String, dotColor: Color?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.5)
            HStack(spacing: 5) {
                if let dotColor {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 6.5, height: 6.5)
                }
                Text(value)
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(subtitle)
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct MeshPeerRow: View {
    let peer: FederationPeerInfo
    let config: NectereBarConfig
    let terminalLabel: String
    let now: Date
    let schedulingMode: NodeSchedulingMode
    let isPendingReload: Bool
    let nodeLabelsConfigured: Bool
    let needsDaemonRestart: Bool
    let versionInfo: NodeVersionInfo?
    let drift: VersionDrift
    let isProbingVersion: Bool
    let updateState: NodeUpdatePhase
    let pipelineState: MaintenancePipelineState?
    let existingLogURL: URL?
    let isExpanded: Bool
    let onToggle: () -> Void
    let onSetScheduling: (NodeSchedulingMode) -> Void
    let onUpdate: () -> Void
    let onConfirmUpdate: () -> Void
    let onCancelUpdate: () -> Void
    let onDismissUpdate: () -> Void
    let onStartPipeline: (MaintenanceAction) -> Void
    let onCompleteTerminalPipeline: () -> Void
    let onAbortPipeline: () -> Void
    let onDismissPipeline: () -> Void
    let onOpenInTerminal: () -> Void
    let onOpenLog: (URL) -> Void
    let onCopyUpdate: () -> Void
    let onCopy: (String, String) -> Void

    private var sshHost: String {
        peer.sshHost(using: config)
    }

    private var canUpdate: Bool {
        (peer.hostLabel != nil || peer.profileName != nil)
            && NectereVersionInspector.isValidSSHHost(sshHost)
    }

    private var needsTerminalForUpdate: Bool {
        versionInfo?.hasLiveMux == false
    }

    private var effectiveHealthKind: PeerHealthKind {
        if peer.online && !peer.isExpectedEdgeReject && schedulingMode == .drained {
            return .drained
        }
        return peer.healthKind
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onToggle) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .center, spacing: 6) {
                        Circle()
                            .fill(MeshColor.forPeer(effectiveHealthKind))
                            .frame(width: 7, height: 7)

                        Text(peer.displayName)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        if let role = peer.roleHint, !role.isEmpty {
                            capsuleBadge(role)
                        }

                        if peer.isExpectedEdgeReject {
                            capsuleBadge("no-self", tint: .teal)
                        } else if effectiveHealthKind == .drained {
                            let active = peer.activeWorkers ?? 0
                            capsuleBadge(active > 0 ? "draining (\(active))" : "drained", tint: .indigo)
                        } else if schedulingMode == .deprioritized && peer.online {
                            capsuleBadge("avoid", tint: .orange)
                        } else if !peer.online {
                            capsuleBadge(peer.healthKind.label, tint: MeshColor.forPeer(peer.healthKind))
                        }

                        Spacer(minLength: 4)

                        if peer.online, let rtt = peer.rttMs, rtt > 0 {
                            Text("\(rtt)ms")
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }

                        if peer.maxSlots > 0 {
                            Text("\(peer.freeSlots)/\(peer.maxSlots)")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(peer.online ? .primary : .secondary)
                        } else {
                            Text("--")
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }

                    if peer.online, let fraction = peer.freeSlotFraction {
                        slotBar(fraction: fraction)
                    }

                    HStack(spacing: 4) {
                        Text(compactMetricsLine)
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            versionActionRow

            if case .idle = updateState {
                EmptyView()
            } else if case .confirmingBusy = updateState {
                EmptyView()
            } else {
                NodeUpdateStatusStrip(
                    state: updateState,
                    showTerminalFallback: canUpdate,
                    onOpenLog: onOpenLog,
                    onOpenInTerminal: onOpenInTerminal,
                    onRetry: onUpdate,
                    onDismiss: onDismissUpdate
                )
            }

            if isExpanded {
                expandedDetails
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var compactMetricsLine: String {
        if !peer.online {
            if let reason = peer.ineligibleReason, !reason.isEmpty {
                return "\(peer.state) · \(reason)"
            }
            return peer.state
        }
        var parts: [String] = []
        if let cores = peer.cpuCores, cores > 0 {
            parts.append("\(cores)c")
        }
        if let idle = peer.cpuIdlePct {
            parts.append("\(idle)% idle")
        }
        if let load = peer.load1m {
            parts.append(String(format: "load %.2f", load))
        }
        if let mem = NectereFormatters.memorySummary(avail: peer.memAvailBytes, total: peer.memTotalBytes) {
            parts.append(mem)
        }
        if let active = peer.activeWorkers, active > 0 {
            parts.append("\(active) active")
        }
        return parts.isEmpty ? peer.peerShortID : parts.joined(separator: " · ")
    }

    private var capabilityFlags: [String] {
        var flags: [String] = []
        if peer.dualLaneReady == true { flags.append(peer.dualLaneActive == true ? "dual-lane active" : "dual-lane ready") }
        if peer.goCacheWarm == true { flags.append("gocache warm") }
        if let repos = peer.warmRepoFingerprints, !repos.isEmpty { flags.append("\(repos.count) warm repos") }
        if peer.supportsGitRefRemote == true { flags.append("git_ref") }
        return flags
    }

    private var expandedDetails: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider().padding(.vertical, 2)

            if !peer.isExpectedEdgeReject && (peer.hostLabel != nil || peer.profileName != nil) {
                schedulingRow
                    .padding(.bottom, 3)
                maintenancePipelineBox
                    .padding(.bottom, 4)
            }

            detailLine("ID", peer.peerShortID)
            detailLine("Version", versionDetailText)
            if let reason = peer.ineligibleReason, !reason.isEmpty {
                detailLine("Ineligible", reason)
            }
            if let score = peer.score, score > 0 {
                detailLine("Score", "\(score)")
            }
            if let disk = peer.diskFreeBytes, disk > 0 {
                let swapStr = (peer.swapUsedBytes ?? 0) > 0
                    ? " · swap \(NectereFormatters.bytesCompact(peer.swapUsedBytes!))"
                    : ""
                detailLine("Storage", "\(NectereFormatters.bytesCompact(disk)) free\(swapStr)")
            }
            if let psi = peer.cpuPressurePct, psi > 0 {
                detailLine("CPU PSI", String(format: "%.1f%%", psi))
            }
            if !capabilityFlags.isEmpty {
                detailLine("Capabilities", capabilityFlags.joined(separator: " · "))
            }
            if let tools = peer.availableTools, !tools.isEmpty {
                detailLine("Tools", tools.joined(separator: ", "))
            }
            if let fam = peer.familyQuotaPct, !fam.isEmpty {
                let formatted = fam.keys.sorted().map { "\($0) \(fam[$0] ?? 0)%" }.joined(separator: " · ")
                detailLine("Family quota", formatted)
            }
            if let taints = peer.nodeTaints, !taints.isEmpty {
                detailLine("Taints", taints.joined(separator: ", "))
            }
            if let labels = peer.nodeLabels, !labels.isEmpty {
                let formatted = labels.keys.sorted().map { "\($0)=\(labels[$0] ?? "")" }.joined(separator: ", ")
                detailLine("Labels", formatted)
            }
            if let updated = peer.capacityUpdatedDate {
                detailLine("Telemetry", NectereFormatters.relativePast(updated, relativeTo: now))
            }

            if !peer.online || canUpdate {
                HStack(spacing: 6) {
                    if canUpdate {
                        Button("Copy update") {
                            onCopyUpdate()
                        }
                        .controlSize(.mini)

                        if versionInfo?.hasLiveMux != true {
                            Button("Run in \(terminalLabel)") {
                                onOpenInTerminal()
                            }
                            .controlSize(.mini)
                        }

                        if let logURL = existingLogURL {
                            Button("View log") {
                                onOpenLog(logURL)
                            }
                            .controlSize(.mini)
                        }
                    }
                    if !peer.online {
                        if peer.hostLabel != nil || peer.profileName != nil {
                            let peerFix = NectereRecoveryHints.peerHint(host: sshHost, config: config)
                            Button(peerFix.label) {
                                onCopy(peerFix.command, "Copied \(peerFix.label)")
                            }
                            .controlSize(.mini)
                        }
                        if let multiFix = NectereRecoveryHints.multiPeerHint(config: config) {
                            Button(multiFix.label) {
                                onCopy(multiFix.command, "Copied \(multiFix.label)")
                            }
                            .controlSize(.mini)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private var versionActionRow: some View {
        HStack(alignment: .center, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 8.5))
                    .foregroundStyle(.tertiary)
                if let label = versionInfo?.displayLabel {
                    Text(label)
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.primary.opacity(0.82))
                        .lineLimit(1)
                    if versionInfo?.gitDirty == true {
                        versionPill("dirty", tint: .orange)
                    } else {
                        driftPill(drift)
                    }
                } else if isProbingVersion {
                    Text("checking…")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                } else {
                    Text(versionInfo?.hasLiveMux == false ? "no mux" : "unreported")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                        .help("Remote build version is not yet broadcast over Comlink; open an SSH ControlMaster for \(sshHost) to probe automatically.")
                    if let proto = versionInfo?.protoVersion ?? peer.protoVersion {
                        Text("· p\(proto)")
                            .font(.system(size: 9.5).monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture(perform: onToggle)

            if canUpdate {
                let helpText = needsTerminalForUpdate
                    ? "No live SSH mux for \(sshHost) — opens \(terminalLabel) for interactive SSH update"
                    : "Run remote update on \(sshHost) via existing SSH mux"
                NodeUpdateActionControl(
                    state: updateState,
                    isHighlighted: drift.isUpdateAvailable,
                    needsTerminal: needsTerminalForUpdate,
                    helpText: helpText,
                    onUpdate: onUpdate,
                    onConfirm: onConfirmUpdate,
                    onCancel: onCancelUpdate
                )
            }
        }
        .padding(.top, 1)
    }

    private var versionDetailText: String {
        var parts: [String] = []
        if let label = versionInfo?.displayLabel {
            parts.append(label)
            if let source = versionInfo?.source {
                parts.append("via \(source.label)")
            }
            if let built = versionInfo?.buildTime {
                parts.append("built \(NectereFormatters.relativePast(built, relativeTo: now))")
            }
        } else if versionInfo?.hasLiveMux == false {
            parts.append("not sent over Comlink yet · no live SSH mux for \(sshHost)")
        } else {
            parts.append("not sent over Comlink yet")
        }
        if let proto = versionInfo?.protoVersion ?? peer.protoVersion {
            parts.append("proto v\(proto)")
        }
        if let nexum = versionInfo?.nexumVersion ?? peer.effectiveNexumVersion {
            parts.append("nexum \(nexum)")
        }
        return parts.joined(separator: " · ")
    }

    private var maintenancePipelineBox: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("Safe Maintenance")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if let p = pipelineState, p.isActive {
                    if p.openedInTerminal {
                        Button("Done · Restore", action: onCompleteTerminalPipeline)
                            .buttonStyle(.plain)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    }
                    Button("Abort", action: onAbortPipeline)
                        .buttonStyle(.plain)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                } else {
                    HStack(spacing: 4) {
                        Button("Drain→Update") { onStartPipeline(.update) }
                            .buttonStyle(.plain)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                        Button("Restart") { onStartPipeline(.restartDaemon) }
                            .buttonStyle(.plain)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    }
                }
            }

            if let p = pipelineState {
                let labels: [(MaintenancePipelineStep, String)] = [
                    (.tainting, "1.Taint"),
                    (.draining, "2.Drain"),
                    (.maintaining, p.action.step3Label),
                    (.verifying, "4.Normal"),
                ]
                HStack(spacing: 3) {
                    ForEach(labels, id: \.0.rawValue) { step, label in
                        let isDone = p.step > step
                        let isCur = p.step == step && p.errorMessage == nil
                        let isErr = p.step == step && p.errorMessage != nil
                        let tint: Color = isErr ? .red : (isDone ? .green : (isCur ? .accentColor : .secondary))
                        Text(label)
                            .font(.system(size: 8.5, weight: (isCur || isDone) ? .semibold : .medium).monospaced())
                            .foregroundStyle(tint)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 2.5)
                            .background(
                                (isErr || isDone || isCur) ? tint.opacity(0.15) : Color.primary.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                            )
                    }
                }

                HStack(spacing: 5) {
                    Text(p.errorMessage ?? p.statusLine)
                        .font(.system(size: 9))
                        .foregroundStyle(p.errorMessage != nil ? Color.red : .secondary)
                        .lineLimit(2)
                    Spacer(minLength: 4)
                    if let logURL = p.logURL, FileManager.default.fileExists(atPath: logURL.path) {
                        Button("Log") { onOpenLog(logURL) }
                            .buttonStyle(.plain)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    if p.errorMessage != nil {
                        Button("Restore", action: onAbortPipeline)
                            .buttonStyle(.plain)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.orange)
                    } else if p.step == .completed {
                        Button(action: onDismissPipeline) {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Text("Drains active workers to 0, runs \(needsTerminalForUpdate ? "in \(terminalLabel) ↗" : "via SSH mux"), verifies online, restores Normal.")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var schedulingRow: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text("Scheduling")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 72, alignment: .leading)

                HStack(spacing: 2) {
                    ForEach(NodeSchedulingMode.allCases) { mode in
                        let isSelected = schedulingMode == mode
                        let tint: Color = switch mode {
                        case .schedulable: .green
                        case .deprioritized: .orange
                        case .drained: .indigo
                        }
                        Button {
                            onSetScheduling(mode)
                        } label: {
                            Text(mode.shortLabel)
                                .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(
                                    isSelected ? tint.opacity(0.18) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                )
                                .foregroundStyle(isSelected ? tint : .secondary)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                Spacer(minLength: 0)
            }

            if let note = schedulingNote {
                Text(note)
                    .font(.system(size: 9))
                    .foregroundStyle(needsDaemonRestart || !nodeLabelsConfigured ? Color.orange : Color.secondary)
                    .padding(.leading, 78)
            }
        }
    }

    private var schedulingNote: String? {
        if !nodeLabelsConfigured {
            return "Set NECTERE_NODE_LABELS_FILE in dag-runner-env.sh to activate."
        }
        if needsDaemonRestart {
            return "Restart Nectere daemon to load updated dag-runner-env.sh."
        }
        if isPendingReload {
            return "Saved · daemon hot-reloads within ~5s."
        }
        switch schedulingMode {
        case .drained:
            let active = peer.activeWorkers ?? 0
            if active > 0 {
                return "Local coordinator: waiting on \(active) active worker\(active == 1 ? "" : "s")."
            }
            return "Local coordinator: idle & safe to restart (coordinator-local file)."
        case .deprioritized:
            return "Local coordinator: −300 score penalty (PreferNoSchedule)."
        case .schedulable:
            return nil
        }
    }

    private func detailLine(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func capsuleBadge(_ text: String, tint: Color = .secondary) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(tint.opacity(0.12), in: Capsule())
    }

    private func slotBar(fraction: Double) -> some View {
        let clamped = min(1.0, max(0.0, fraction))
        let fillColor: Color
        if peer.isExpectedEdgeReject {
            fillColor = .teal
        } else if effectiveHealthKind == .drained {
            fillColor = .indigo
        } else {
            fillColor = QuotaColor.color(for: clamped)
        }
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.1))
                if clamped > 0 {
                    Capsule()
                        .fill(fillColor)
                        .frame(width: max(4, geo.size.width * clamped))
                }
            }
        }
        .frame(height: 4)
    }
}
