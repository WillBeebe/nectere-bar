import AppKit
import Foundation
import NectereKit
import SwiftUI

enum PopoverTab: String, CaseIterable, Identifiable {
    case quotas
    case mesh
    case system
    case experiments

    var id: String { rawValue }

    var fariTab: FariAppState.PopoverTab {
        switch self {
        case .quotas: return .quotas
        case .mesh: return .mesh
        case .system: return .system
        case .experiments: return .experiments
        }
    }

    var fariNavState: FariNavigation.NavTabState {
        switch self {
        case .quotas: return .quotas
        case .mesh: return .mesh
        case .system: return .system
        case .experiments: return .experiments
        }
    }

    init(fariNavState: FariNavigation.NavTabState) {
        switch fariNavState {
        case .quotas: self = .quotas
        case .mesh: self = .mesh
        case .system: self = .system
        case .experiments: self = .experiments
        }
    }

    var label: String {
        switch self {
        case .quotas: return "Quotas"
        case .mesh: return "Mesh"
        case .system: return "System"
        case .experiments: return "Exp"
        }
    }
}

// MARK: - Fari Menu & Color Bridges

enum QuotaColor {
    static func color(for fraction: Double) -> Color {
        let clampedPct = UInt64(min(100, max(0, Int((fraction * 100.0).rounded()))))
        let tone = (try? FariAppState.quotaTone(pct: clampedPct)) ?? .positive
        return MeshColor.forTone(tone)
    }
}

@MainActor
enum NectereOptionsMenuBridge {
    static func buildModel(
        store: QuotaStore,
        meshStore: MeshStore,
        includeContextActions: Bool
    ) -> FariOptionsMenu.OptionsMenuModel {
        let hasDryRun = NectereRecoveryHints.watchdogDryRun(
            ignoredPeers: meshStore.ignoredPeers,
            config: meshStore.config
        ) != nil
        return FariOptionsMenu.OptionsMenuModel(
            includeContextActions: includeContextActions,
            includeFooterActions: !includeContextActions,
            isRefreshing: store.isRefreshing,
            canRefresh: !store.isRefreshing,
            noQuotaSnapshot: store.snapshot == nil,
            noMeshSnapshot: meshStore.snapshot == nil,
            isProbingVersions: meshStore.isProbingVersions,
            canProbeVersions: !meshStore.isProbingVersions,
            hasWatchdogDryRun: hasDryRun,
            launchAtLogin: store.launchAtLogin,
            styleProAndThirdParty: store.menuBarStyle == .proAndThirdParty,
            styleLowestGeminiThirdParty: store.menuBarStyle == .lowestGeminiAndThirdParty,
            styleAllGroups: store.menuBarStyle == .allGroups,
            styleLowestOverall: store.menuBarStyle == .lowestOverall,
            styleIconOnly: store.menuBarStyle == .iconOnly,
            badgeWhenDegraded: meshStore.menuBarBadge == .whenDegraded,
            badgeAlways: meshStore.menuBarBadge == .always,
            badgeOff: meshStore.menuBarBadge == .off,
            intervalOneMin: store.refreshInterval == .oneMin,
            intervalFiveMin: store.refreshInterval == .fiveMin,
            intervalTenMin: store.refreshInterval == .tenMin,
            intervalFifteenMin: store.refreshInterval == .fifteenMin,
            intervalThirtyMin: store.refreshInterval == .thirtyMin
        )
    }

    static func renderFrame(
        store: QuotaStore,
        meshStore: MeshStore,
        includeContextActions: Bool
    ) -> FariOptionsMenu.Frame {
        let model = buildModel(store: store, meshStore: meshStore, includeContextActions: includeContextActions)
        return (try? FariOptionsMenu.render(model)) ?? FariOptionsMenu.Frame()
    }

    static func handleIntent(
        _ intent: FariOptionsMenu.OptionsMenuIntent,
        store: QuotaStore,
        meshStore: MeshStore,
        showCopyFeedback: Bool,
        onQuit: () -> Void
    ) {
        switch intent {
        case .refreshNow:
            store.refresh()
            meshStore.refresh(forceVersions: true)
        case .selectStyleProAndThirdParty:
            store.menuBarStyle = .proAndThirdParty
        case .selectStyleLowestGeminiAndThirdParty:
            store.menuBarStyle = .lowestGeminiAndThirdParty
        case .selectStyleAllGroups:
            store.menuBarStyle = .allGroups
        case .selectStyleLowestOverall:
            store.menuBarStyle = .lowestOverall
        case .selectStyleIconOnly:
            store.menuBarStyle = .iconOnly
        case .selectBadgeWhenDegraded:
            meshStore.menuBarBadge = .whenDegraded
        case .selectBadgeAlways:
            meshStore.menuBarBadge = .always
        case .selectBadgeOff:
            meshStore.menuBarBadge = .off
        case .selectIntervalOneMin:
            store.refreshInterval = .oneMin
        case .selectIntervalFiveMin:
            store.refreshInterval = .fiveMin
        case .selectIntervalTenMin:
            store.refreshInterval = .tenMin
        case .selectIntervalFifteenMin:
            store.refreshInterval = .fifteenMin
        case .selectIntervalThirtyMin:
            store.refreshInterval = .thirtyMin
        case .copyQuotaSummary:
            withAnimation { store.copySummary(showFeedback: showCopyFeedback) }
        case .copyMeshSummary:
            withAnimation { meshStore.copySummary() }
        case .checkMeshVersions:
            meshStore.refreshVersions(force: true)
        case .copyWatchdogDryRun:
            if let hint = NectereRecoveryHints.watchdogDryRun(
                ignoredPeers: meshStore.ignoredPeers,
                config: meshStore.config
            ) {
                withAnimation { meshStore.copyCommand(hint.command, feedback: "Copied dry-run") }
            }
        case .openConfig:
            meshStore.openConfigFile()
        case .toggleLaunchAtLogin:
            store.toggleLaunchAtLogin()
        case .quitApp:
            onQuit()
        }
    }
}

struct QuotaPopoverView: View {
    @ObservedObject var store: QuotaStore
    @ObservedObject var meshStore: MeshStore
    @AppStorage("selectedPopoverTab") private var selectedTabRaw: String = PopoverTab.quotas.rawValue
    @AppStorage("selectedQuotaSubTab") private var quotaSubTabRaw: String = QuotaSubTab.local.rawValue
    let onQuit: () -> Void

    private var selectedTab: PopoverTab {
        PopoverTab(rawValue: selectedTabRaw) ?? .quotas
    }

    private var quotaSubTab: QuotaSubTab {
        QuotaSubTab(rawValue: quotaSubTabRaw) ?? .local
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            let now = context.date
            VStack(spacing: 0) {
                header(now: now)
                Divider()
                tabPicker
                Divider()
                Group {
                    switch selectedTab {
                    case .quotas:
                        content(now: now)
                    case .mesh:
                        MeshTabView(store: meshStore, now: now)
                    case .system:
                        SystemTabView(store: meshStore, now: now)
                    case .experiments:
                        ExperimentsTabView(store: meshStore, now: now)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .clipped()
                Divider()
                footer
            }
            .frame(width: 400, height: 540)
        }
    }

    private var tabPicker: some View {
        let lowestPct = UInt64(min(100, max(0, store.snapshot?.lowestOverallGroup?.roundedPercent ?? 100)))
        let quotaAlert = (try? FariAppState.quotaAlertActive(
            hasError: store.lastError != nil,
            lowestPct: lowestPct
        )) ?? false
        let navModel = FariNavigation.NavigationModel(
            tabQuotas: selectedTab == .quotas,
            tabMesh: selectedTab == .mesh,
            tabSystem: selectedTab == .system,
            tabExperiments: selectedTab == .experiments,
            quotaAlert: quotaAlert,
            meshAlert: meshStore.hasIssue,
            systemAlert: meshStore.hasSystemAlert,
            experimentsAlert: meshStore.hasExperimentsAlert,
            showPolicyPicker: false,
            savingPolicy: meshStore.isSavingPolicy,
            policyAuto: meshStore.placementPolicy == .autoResource,
            policyPreferMesh: meshStore.placementPolicy == .preferMesh,
            policyLocalOnly: meshStore.placementPolicy == .localOnly,
            policyMeshOnly: meshStore.placementPolicy == .meshOnly
        )
        let navFrame = (try? FariNavigation.render(navModel)) ?? FariNavigation.Frame()
        let tabNodes = navFrame.nodes
            .first(where: { $0.classes.contains("tab-bar") })?
            .children ?? []

        return HStack(spacing: 4) {
            ForEach(Array(tabNodes.enumerated()), id: \.offset) { _, node in
                tabButton(node: node, frame: navFrame)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.025))
    }

    private func tabButton(node: FariNavigation.Node, frame: FariNavigation.Frame) -> some View {
        let isSelected = node.pressed == true
        let showAlertDot = node.classes.contains("alert")
        let binding = (!node.disabled) ? node.bindingSlot.flatMap { frame.binding(for: $0) } : nil
        let targetTab: PopoverTab? = binding.flatMap { b in
            (try? FariNavigation.update(selectedTab.fariNavState, b.intent)).map(PopoverTab.init(fariNavState:))
        }
        return Button {
            guard let intent = binding?.intent,
                  let nextState = try? FariNavigation.update(selectedTab.fariNavState, intent) else {
                return
            }
            let tab = PopoverTab(fariNavState: nextState)
            withAnimation(.easeInOut(duration: 0.12)) {
                selectedTabRaw = tab.rawValue
            }
            switch tab {
            case .quotas:
                break
            case .mesh:
                meshStore.refreshIfStale(maxAge: 5)
            case .system:
                meshStore.refreshIfStale(maxAge: 10)
                meshStore.refreshSystem()
            case .experiments:
                meshStore.refreshExperiments()
            }
        } label: {
            HStack(spacing: 4) {
                Text(node.text ?? node.label ?? "")
                    .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
                if targetTab == .mesh, let snap = meshStore.snapshot, snap.federation.configured {
                    let online = snap.onlineCount(ignoring: meshStore.ignoredPeers)
                    let total = snap.totalCount(ignoring: meshStore.ignoredPeers)
                    Text("\(online)/\(total)")
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(isSelected ? .secondary : .tertiary)
                } else if targetTab == .experiments, let expCount = meshStore.experimentsSnapshot?.runningCount, expCount > 0 {
                    Text("\(expCount)")
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(isSelected ? .secondary : .tertiary)
                }
                if showAlertDot {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 5.5, height: 5.5)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4.5)
            .background(
                isSelected ? Color.primary.opacity(0.09) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .foregroundStyle(isSelected ? .primary : .secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(node.disabled || binding == nil)
    }

    private func header(now: Date) -> some View {
        let activeRefreshing: Bool = switch selectedTab {
        case .quotas: store.isRefreshing
        case .mesh: meshStore.isRefreshing
        case .system: meshStore.isRefreshingSystem
        case .experiments: meshStore.isRefreshingExperiments
        }
        let headerTitle: String = switch selectedTab {
        case .quotas: "Model Quotas"
        case .mesh: "Nectere Mesh"
        case .system: "System Hygiene"
        case .experiments: "Experiments & JEV"
        }
        let headerSubtitle: String = switch selectedTab {
        case .quotas: subtitleText(now: now)
        case .mesh: meshSubtitleText(now: now)
        case .system: systemSubtitleText(now: now)
        case .experiments: experimentsSubtitleText(now: now)
        }
        let refreshHelp: String = switch selectedTab {
        case .quotas: "Refresh quotas now"
        case .mesh: "Refresh mesh & versions now"
        case .system: "Refresh daemon memory & worktrees"
        case .experiments: "Refresh experiments & JEV scorecard"
        }

        return HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(headerTitle)
                    .font(.system(size: 13.5, weight: .semibold))
                Text(headerSubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            Button(action: {
                switch selectedTab {
                case .quotas:
                    store.refresh()
                    if quotaSubTab == .router { meshStore.refresh() }
                case .mesh:
                    meshStore.refresh(forceVersions: true)
                    meshStore.refreshLocalRepos()
                case .system:
                    meshStore.refreshSystem(force: true)
                    meshStore.refresh()
                case .experiments:
                    meshStore.refreshExperiments(force: true)
                }
            }) {
                Group {
                    if activeRefreshing {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12.5, weight: .medium))
                            .frame(width: 16, height: 16)
                    }
                }
                .padding(5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(activeRefreshing)
            .help(refreshHelp)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func systemSubtitleText(now: Date) -> String {
        let disk = meshStore.localDisk ?? meshStore.systemSnapshot?.localDisk
        var parts: [String] = []
        if let mem = meshStore.systemSnapshot?.memory {
            let mib = String(format: "%.1f MiB", Double(mem.heapObjectsBytes) / 1_048_576.0)
            parts.append("\(mib) heap")
        }
        if let disk {
            parts.append("\(NectereFormatters.bytesCompact(disk.availableBytes)) free")
        }
        if let sys = meshStore.systemSnapshot {
            let updated = NectereFormatters.relativePast(sys.fetchedAt, relativeTo: now)
            parts.append("Updated \(updated)")
            return parts.joined(separator: " · ")
        }
        if !parts.isEmpty {
            return parts.joined(separator: " · ")
        }
        return meshStore.isRefreshingSystem ? "Querying daemon memory & worktrees…" : "Not yet fetched"
    }

    private func experimentsSubtitleText(now: Date) -> String {
        if let exp = meshStore.experimentsSnapshot {
            let updated = NectereFormatters.relativePast(exp.fetchedAt, relativeTo: now)
            let ep = exp.currentEpoch?.epoch ?? 1
            return "Epoch \(ep) · Updated \(updated)"
        }
        return meshStore.isRefreshingExperiments ? "Querying experiments & JEV…" : "Not yet fetched"
    }

    private func meshSubtitleText(now: Date) -> String {
        if let snapshot = meshStore.snapshot {
            let updated = NectereFormatters.relativePast(snapshot.fetchedAt, relativeTo: now)
            if meshStore.isRefreshing {
                return "Updated \(updated) · Refreshing…"
            }
            let status = snapshot.overallStatus(ignoring: meshStore.ignoredPeers).label
            return "\(status) · Updated \(updated)"
        }
        return meshStore.isRefreshing ? "Querying local Nectere daemon…" : "Not yet fetched"
    }

    private func subtitleText(now: Date) -> String {
        if let snapshot = store.snapshot {
            let updated = QuotaFormatters.relativePast(snapshot.fetchedAt, relativeTo: now)
            if store.isRefreshing {
                return "Updated \(updated) · Refreshing…"
            }
            if let next = store.nextRefreshAt {
                return "Updated \(updated) · Next in \(QuotaFormatters.relativeFuture(next, relativeTo: now))"
            }
            return "Updated \(updated)"
        }
        return store.isRefreshing ? "Fetching via agy…" : "Not yet fetched"
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if let snapshot = store.snapshot {
            VStack(spacing: 0) {
                if let error = store.lastError {
                    errorBanner(error)
                }
                if snapshot.groups.isEmpty {
                    emptyState("No quota groups returned by `agy usage`.")
                } else {
                    ScrollView(.vertical, showsIndicators: true) {
                        groupsList(snapshot: snapshot, now: now)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else if store.isRefreshing {
            VStack(spacing: 10) {
                ProgressView()
                    .controlSize(.regular)
                Text("Fetching quotas via agy…")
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
                Button("Retry") { store.refresh() }
                    .controlSize(.small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 18)
        } else {
            emptyState("No quota data yet.")
        }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11.5))
                .foregroundStyle(.orange)
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.primary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry") { store.refresh() }
                .buttonStyle(.borderless)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange)
                .disabled(store.isRefreshing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    private func emptyState(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func groupsList(snapshot: QuotaSnapshot, now: Date) -> some View {
        let hasMeshPeers = !meshStore.visiblePeers.isEmpty
        let spillover = QuotaRouterHelper.topSpilloverOpportunity(
            local: snapshot,
            peers: meshStore.visiblePeers,
            policy: meshStore.placementPolicy,
            floorPct: meshStore.quotaRouterFloorPct
        )

        return VStack(alignment: .leading, spacing: 11) {
            if hasMeshPeers {
                HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        ForEach(QuotaSubTab.allCases) { sub in
                            let selected = quotaSubTab == sub
                            Button {
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    quotaSubTabRaw = sub.rawValue
                                }
                                if sub == .router {
                                    meshStore.refreshIfStale(maxAge: 10)
                                }
                            } label: {
                                Text(sub.label)
                                    .font(.system(size: 10, weight: selected ? .semibold : .medium))
                                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        selected ? Color.accentColor.opacity(0.16) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))

                    Spacer()

                    Text("policy: \(meshStore.placementPolicy.shortLabel)")
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }

            if quotaSubTab == .router && hasMeshPeers {
                QuotaRouterView(quotaStore: store, meshStore: meshStore)
            } else {
                if let opp = spillover {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Spillover available")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("\(opp.bucketLabel) is \(opp.localPct)% local vs \(opp.bestPeerPct)% on \(opp.bestPeerName).")
                                .font(.system(size: 10).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 4)
                        Button("Prefer Mesh") {
                            meshStore.setPlacementPolicy(.preferMesh)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .disabled(meshStore.isSavingPolicy)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7.5)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                if !snapshot.geminiGroups.isEmpty {
                    let title = (try? FariAppState.quotaSectionTitle(category: .gemini)) ?? "GEMINI"
                    sectionView(title: title, groups: snapshot.geminiGroups, now: now)
                }
                if !snapshot.thirdPartyGroups.isEmpty {
                    let title = (try? FariAppState.quotaSectionTitle(category: .thirdParty)) ?? "THIRD-PARTY"
                    sectionView(title: title, groups: snapshot.thirdPartyGroups, now: now)
                }
                if !snapshot.otherGroups.isEmpty {
                    let title = (try? FariAppState.quotaSectionTitle(category: .other)) ?? "OTHER"
                    sectionView(title: title, groups: snapshot.otherGroups, now: now)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    private func sectionView(title: String, groups: [QuotaGroup], now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
                .padding(.horizontal, 4)

            VStack(spacing: 6) {
                ForEach(groups) { group in
                    let bucketID = group.primaryBucket?.id
                    let meshBest = bucketID.flatMap {
                        QuotaRouterHelper.bestEligibleRemote(for: $0, peers: meshStore.visiblePeers)?.pct
                    }
                    let showMeshLink = meshBest.flatMap { best in
                        try? FariAppState.shouldShowMeshLink(
                            localPct: UInt64(min(100, max(0, group.roundedPercent))),
                            remotePct: UInt64(min(100, max(0, best)))
                        )
                    } ?? false

                    QuotaGroupRow(
                        group: group,
                        now: now,
                        isExpanded: store.expandedGroupIDs.contains(group.id),
                        meshBestPct: showMeshLink ? meshBest : nil,
                        onOpenRouter: bucketID.map { id in
                            {
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    meshStore.selectedRouterBucketID = id
                                    quotaSubTabRaw = QuotaSubTab.router.rawValue
                                }
                            }
                        },
                        onToggle: {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                store.toggleExpanded(group.id)
                            }
                        }
                    )
                }
            }
        }
    }

    private var footer: some View {
        let menuFrame = NectereOptionsMenuBridge.renderFrame(
            store: store,
            meshStore: meshStore,
            includeContextActions: false
        )
        return HStack(spacing: 8) {
            Menu {
                FariOptionsMenu.MenuContentView(frame: menuFrame) { intent in
                    NectereOptionsMenuBridge.handleIntent(
                        intent,
                        store: store,
                        meshStore: meshStore,
                        showCopyFeedback: true,
                        onQuit: onQuit
                    )
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 11.5))
                    Text("Options")
                        .font(.system(size: 11.5))
                }
                .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            if let msg = meshStore.copiedMessage {
                Text(msg)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            } else if store.copiedFeedback {
                Text("Copied")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            }

            Spacer()

            Button("Quit") { onQuit() }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

struct QuotaGroupRow: View {
    let group: QuotaGroup
    let now: Date
    let isExpanded: Bool
    let meshBestPct: Int?
    let onOpenRouter: (() -> Void)?
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(group.displayName)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let badge = group.subtitleBadge {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.primary.opacity(0.07), in: Capsule())
                    }

                    Spacer(minLength: 4)

                    if group.hasTraceRemaining {
                        Text("<1%")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }

                    Text("\(group.roundedPercent)%")
                        .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(
                            group.roundedPercent <= 15
                                ? QuotaColor.color(for: group.remainingFraction)
                                : .primary
                        )
                }

                if group.buckets.count <= 1 {
                    let bucket = group.primaryBucket
                    progressBar(fraction: bucket?.remainingFraction ?? 0)
                    HStack(spacing: 6) {
                        Text(QuotaFormatters.resetSummary(for: bucket?.resetTime, relativeTo: now))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer()
                        if let meshBestPct, let onOpenRouter {
                            Button("Mesh \(meshBestPct)% →", action: onOpenRouter)
                                .buttonStyle(.plain)
                                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(Color.accentColor)
                        } else if let window = bucket?.window, !window.isEmpty {
                            Text(window)
                                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if group.isExpandable {
                            chevron
                        }
                    }
                } else {
                    VStack(spacing: 5) {
                        ForEach(group.buckets) { bucket in
                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack {
                                    Text(bucket.window?.uppercased() ?? bucket.name)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(QuotaFormatters.resetSummary(for: bucket.resetTime, relativeTo: now))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                    Text(bucket.percentLabel)
                                        .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(.primary)
                                        .frame(width: 34, alignment: .trailing)
                                }
                                progressBar(fraction: bucket.remainingFraction, height: 4.5)
                            }
                        }
                    }
                }

                if !isExpanded && group.shouldShowFamiliesLine {
                    HStack(spacing: 4) {
                        Text(group.modelFamilies.joined(separator: " · "))
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                        if group.buckets.count > 1 && group.isExpandable {
                            chevron
                        }
                    }
                } else if group.buckets.count > 1 && group.isExpandable {
                    HStack {
                        Spacer()
                        chevron
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onToggle)

            if isExpanded {
                VStack(alignment: .leading, spacing: 3) {
                    Divider()
                        .padding(.vertical, 2)
                    if !group.rawModels.isEmpty {
                        Text("Included models")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(group.rawModels.joined(separator: ", "))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let desc = group.rawDescription, !desc.isEmpty {
                        Text(desc)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(group.buckets) { bucket in
                        let exact = String(format: "%.1f%% remaining", bucket.remainingFraction * 100.0)
                        Text("\(bucket.name) · \(exact) · \(bucket.id)")
                            .font(.system(size: 9.5).monospacedDigit())
                            .foregroundStyle(.tertiary)
                            .padding(.top, 1)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var chevron: some View {
        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
            .font(.system(size: 8.5, weight: .semibold))
            .foregroundStyle(.tertiary)
    }

    private func progressBar(fraction: Double, height: CGFloat = 5.5) -> some View {
        let clamped = min(1.0, max(0.0, fraction))
        let fillColor = QuotaColor.color(for: clamped)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.1))
                if clamped > 0 {
                    Capsule()
                        .fill(fillColor)
                        .frame(width: max(height, geo.size.width * clamped))
                }
            }
        }
        .frame(height: height)
    }
}

// MARK: - AppDelegate & Status Bar

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private let store = QuotaStore()
    private let meshStore = MeshStore()
    private var eventMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let popoverSize = NSSize(width: 400, height: 540)
        let hosting = NSHostingController(rootView: QuotaPopoverView(store: store, meshStore: meshStore) {
            NSApp.terminate(nil)
        })
        hosting.preferredContentSize = popoverSize

        popover = NSPopover()
        popover.contentSize = popoverSize
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        popover.contentViewController = hosting

        store.onStatusChanged = { [weak self] in
            self?.updateStatusButton()
        }
        meshStore.onStatusChanged = { [weak self] in
            self?.updateStatusButton()
        }

        updateStatusButton()
        store.start()
        meshStore.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        stopEventMonitor()
        store.stop()
        meshStore.stop()
    }

    func popoverDidClose(_ notification: Notification) {
        stopEventMonitor()
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.option) {
            if popover.isShown {
                closePopover()
            }
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            guard let button = statusItem.button else { return }
            NSApp.activate()
            meshStore.refreshIfStale(maxAge: 5)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            startEventMonitor()
        }
    }

    private func closePopover() {
        popover.performClose(nil)
        stopEventMonitor()
    }

    private func startEventMonitor() {
        stopEventMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                if self?.popover.isShown == true {
                    self?.closePopover()
                }
            }
        }
    }

    private func stopEventMonitor() {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
            self.eventMonitor = nil
        }
    }

    private func showContextMenu() {
        let frame = NectereOptionsMenuBridge.renderFrame(
            store: store,
            meshStore: meshStore,
            includeContextActions: true
        )
        let menu = FariOptionsMenu.buildNSMenu(from: frame, title: "NectereBar") { [weak self] intent in
            guard let self else { return }
            NectereOptionsMenuBridge.handleIntent(
                intent,
                store: self.store,
                meshStore: self.meshStore,
                showCopyFeedback: false,
                onQuit: { NSApp.terminate(nil) }
            )
        }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func updateStatusButton() {
        guard let button = statusItem.button else { return }

        guard let snapshot = store.snapshot else {
            // If `agy` isn't installed or hasn't reported yet, still render live Nectere mesh status cleanly.
            if let meshSnap = meshStore.snapshot, meshSnap.federation.configured {
                let online = meshSnap.onlineCount(ignoring: meshStore.ignoredPeers)
                let total = meshSnap.totalCount(ignoring: meshStore.ignoredPeers)
                let degraded = meshStore.hasIssue
                button.image = makeStatusIcon(fraction: nil, isError: degraded)
                button.title = meshSnap.isBridgeConnected ? " M \(online)/\(total)" : " M !"
                button.toolTip = "NectereBar\n\n" + NectereFormatters.oneLineTooltip(for: meshSnap, ignoring: meshStore.ignoredPeers)
                return
            }
            button.image = makeStatusIcon(fraction: nil, isError: store.lastError != nil)
            if store.isRefreshing {
                button.title = " …"
                button.toolTip = "NectereBar — fetching quotas…"
            } else if let error = store.lastError {
                button.title = " !"
                button.toolTip = "NectereBar — \(error)"
            } else {
                button.title = " --"
                button.toolTip = "NectereBar"
            }
            return
        }

        let headlineFraction: Double?
        var title: String

        switch store.menuBarStyle {
        case .proAndThirdParty:
            var parts: [String] = []
            if let g = snapshot.primaryGeminiGroup {
                parts.append("Pro \(g.roundedPercent)%")
            }
            if let tp = snapshot.primaryThirdPartyGroup {
                parts.append("\(tp.shortCode) \(tp.roundedPercent)%")
            }
            title = parts.isEmpty ? "--" : parts.joined(separator: " · ")
            headlineFraction = [snapshot.primaryGeminiGroup?.remainingFraction, snapshot.primaryThirdPartyGroup?.remainingFraction]
                .compactMap { $0 }.min()

        case .lowestGeminiAndThirdParty:
            var parts: [String] = []
            if let g = snapshot.lowestGeminiGroup {
                parts.append("G \(g.roundedPercent)%")
            }
            if let tp = snapshot.primaryThirdPartyGroup {
                parts.append("\(tp.shortCode) \(tp.roundedPercent)%")
            }
            title = parts.isEmpty ? "--" : parts.joined(separator: " · ")
            headlineFraction = [snapshot.lowestGeminiGroup?.remainingFraction, snapshot.primaryThirdPartyGroup?.remainingFraction]
                .compactMap { $0 }.min()

        case .allGroups:
            title = snapshot.orderedGroups.map { "\($0.shortCode) \($0.roundedPercent)" }.joined(separator: " · ")
            headlineFraction = snapshot.lowestOverallGroup?.remainingFraction

        case .lowestOverall:
            if let low = snapshot.lowestOverallGroup {
                title = "\(low.shortCode) \(low.roundedPercent)%"
                headlineFraction = low.remainingFraction
            } else {
                title = "--"
                headlineFraction = nil
            }

        case .iconOnly:
            title = ""
            headlineFraction = snapshot.lowestOverallGroup?.remainingFraction
        }

        let hasError = store.lastError != nil
        if hasError && !title.isEmpty {
            title += " !"
        }
        if let badge = meshStore.menuBarBadgeText() {
            title = title.isEmpty ? badge : "\(title) · \(badge)"
        }

        button.image = makeStatusIcon(fraction: headlineFraction, isError: hasError)
        button.title = title.isEmpty ? "" : " \(title)"

        var tooltip = QuotaFormatters.plainTextSummary(for: snapshot, useClockTime: true)
        if let meshSnap = meshStore.snapshot {
            tooltip += "\n\n" + NectereFormatters.oneLineTooltip(for: meshSnap, ignoring: meshStore.ignoredPeers)
        } else if let meshErr = meshStore.lastError {
            tooltip += "\n\nMesh: \(meshErr)"
        }
        if let error = store.lastError {
            tooltip += "\n\nLast refresh failed: \(error)"
        }
        button.toolTip = tooltip
    }

    private func makeStatusIcon(fraction: Double?, isError: Bool) -> NSImage? {
        let clampedPct = fraction.map { UInt64(min(100, max(0, Int(($0 * 100.0).rounded())))) }
        let symbolName: String
        if isError && fraction == nil {
            symbolName = "exclamationmark.triangle"
        } else if let pct = clampedPct {
            let level = (try? FariAppState.quotaGaugeLevel(pct: pct)) ?? .medium
            switch level {
            case .empty:
                symbolName = "gauge.with.dots.needle.0percent"
            case .low:
                symbolName = "gauge.with.dots.needle.33percent"
            case .medium:
                symbolName = "gauge.with.dots.needle.50percent"
            case .high:
                symbolName = "gauge.with.dots.needle.67percent"
            case .full:
                symbolName = "gauge.with.dots.needle.100percent"
            }
        } else {
            symbolName = "gauge.with.dots.needle.50percent"
        }

        let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: "NectereBar")
            ?? NSImage(systemSymbolName: "gauge.medium", accessibilityDescription: "NectereBar")
        guard let base else { return nil }

        let sizeConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        if isError {
            let colorConfig = NSImage.SymbolConfiguration(paletteColors: [.systemOrange])
            let img = base.withSymbolConfiguration(sizeConfig.applying(colorConfig)) ?? base
            img.isTemplate = false
            return img
        }
        if let pct = clampedPct, (try? FariAppState.quotaTone(pct: pct)) == .critical {
            let colorConfig = NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            let img = base.withSymbolConfiguration(sizeConfig.applying(colorConfig)) ?? base
            img.isTemplate = false
            return img
        }
        let img = base.withSymbolConfiguration(sizeConfig) ?? base
        img.isTemplate = true
        return img
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.run()
    }
}
