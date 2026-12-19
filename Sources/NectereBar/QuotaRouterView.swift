import Foundation
import NectereKit
import SwiftUI

enum QuotaSubTab: String, CaseIterable, Identifiable {
    case local
    case router

    var id: String { rawValue }

    var fariSubTab: FariAppState.QuotaSubTab {
        switch self {
        case .local: return .local
        case .router: return .router
        }
    }

    var label: String {
        switch self {
        case .local: return "Local"
        case .router: return "Mesh Router"
        }
    }
}

struct QuotaSpilloverOpportunity: Equatable {
    let bucketID: String
    let bucketLabel: String
    let localPct: Int
    let bestPeerName: String
    let bestPeerPct: Int
}

enum QuotaRouterHelper {
    static let preferredBucketOrder: [String] = [
        "3p-wtu-daily",
        "anthropic-3p",
        "openai-3p",
        "gemini-pro",
        "gemini-flash-next",
        "gemini-2.5-flash",
        "gemini-2.5-flash-lite",
    ]

    static func bucketKind(for bucketID: String) -> FariAppState.QuotaBucketKind {
        let lower = bucketID.lowercased()
        switch lower {
        case "3p-wtu-daily":
            return .thirdPartyWTU
        case "anthropic-3p", "claude-3p":
            return .anthropicThirdParty
        case "openai-3p", "gpt-3p":
            return .openAIThirdParty
        case "gemini-flash-next":
            return .geminiFlashNext
        case "gemini-2.5-flash":
            return .geminiFlash
        case "gemini-2.5-flash-lite":
            return .geminiFlashLite
        default:
            if lower.contains("claude") || lower.contains("anthropic") {
                return .anthropicThirdParty
            }
            if lower.contains("openai") || lower.contains("gpt") {
                return .openAIThirdParty
            }
            if lower.contains("3p-wtu") || lower.contains("third-party") || lower.contains("third_party") {
                return .thirdPartyWTU
            }
            if lower.contains("flash-lite") || lower.contains("flash_lite") {
                return .geminiFlashLite
            }
            if lower.contains("flash-next") || lower.contains("flash_next") {
                return .geminiFlashNext
            }
            if lower.contains("flash") {
                return .geminiFlash
            }
            if lower.contains("gemini") && (lower.contains("pro") || lower.contains("-next")) {
                return .geminiProNext
            }
            return .unknown
        }
    }

    static func shortLabel(for bucketID: String) -> String {
        let kind = bucketKind(for: bucketID)
        let label = (try? FariAppState.bucketShortLabel(kind: kind)) ?? ""
        return label.isEmpty ? bucketID : label
    }

    static func detailLabel(for bucketID: String) -> String {
        let kind = bucketKind(for: bucketID)
        let label = (try? FariAppState.bucketDetailLabel(kind: kind)) ?? ""
        return label.isEmpty ? bucketID : label
    }

    static func localBucketPercentages(from snapshot: QuotaSnapshot?) -> [String: Int] {
        guard let snapshot else { return [:] }
        var out: [String: Int] = [:]
        for group in snapshot.groups {
            for bucket in group.buckets {
                let pct = bucket.roundedPercent
                if let existing = out[bucket.id] {
                    out[bucket.id] = min(existing, pct)
                } else {
                    out[bucket.id] = pct
                }
            }
        }
        return out
    }

    static func availableBucketIDs(local: QuotaSnapshot?, peers: [FederationPeerInfo]) -> [String] {
        var seen = Set<String>()
        for key in localBucketPercentages(from: local).keys {
            seen.insert(key)
        }
        for peer in peers {
            for key in (peer.bucketQuotaPct ?? [:]).keys {
                seen.insert(key)
            }
        }
        return seen.sorted { lhs, rhs in
            let lr = (try? FariAppState.bucketSortRank(kind: bucketKind(for: lhs))) ?? 7
            let rr = (try? FariAppState.bucketSortRank(kind: bucketKind(for: rhs))) ?? 7
            if lr != rr { return lr < rr }
            let li = preferredBucketOrder.firstIndex(of: lhs) ?? Int.max
            let ri = preferredBucketOrder.firstIndex(of: rhs) ?? Int.max
            if li != ri { return li < ri }
            return lhs < rhs
        }
    }

    static func bestEligibleRemote(
        for bucketID: String,
        peers: [FederationPeerInfo]
    ) -> (name: String, pct: Int)? {
        peers
            .filter { $0.online && $0.eligible }
            .compactMap { peer -> (String, Int)? in
                guard let pct = peer.bucketQuotaPct?[bucketID] else { return nil }
                return (peer.displayName, pct)
            }
            .max(by: { $0.1 < $1.1 })
    }

    /// Returns the most actionable spillover opportunity when local trails eligible
    /// remote peers by >= 12% (or drops below `floorPct` with a higher-headroom peer).
    static func topSpilloverOpportunity(
        local: QuotaSnapshot?,
        peers: [FederationPeerInfo],
        policy: MeshPlacementPolicy,
        floorPct: Int
    ) -> QuotaSpilloverOpportunity? {
        let allows = (try? FariAppState.policyAllowsSpillover(policy: policy.fariPolicy)) ?? false
        guard allows else { return nil }
        let clampedFloor = UInt64(min(95, max(20, floorPct)))
        let localMap = localBucketPercentages(from: local)
        var best: (opp: QuotaSpilloverOpportunity, score: Int)?
        for bucketID in availableBucketIDs(local: local, peers: peers) {
            guard let localPct = localMap[bucketID],
                  let remote = bestEligibleRemote(for: bucketID, peers: peers) else {
                continue
            }
            let localClamped = UInt64(min(100, max(0, localPct)))
            let remoteClamped = UInt64(min(100, max(0, remote.pct)))
            let recommended = (try? FariAppState.spilloverRecommended(
                policy: policy.fariPolicy,
                localPct: localClamped,
                remotePct: remoteClamped,
                floorPct: clampedFloor
            )) ?? false
            guard recommended else { continue }
            let delta = remote.pct - localPct
            let score = delta + (localPct < floorPct ? 25 : 0)
            let opp = QuotaSpilloverOpportunity(
                bucketID: bucketID,
                bucketLabel: shortLabel(for: bucketID),
                localPct: localPct,
                bestPeerName: remote.name,
                bestPeerPct: remote.pct
            )
            if best == nil || score > best!.score {
                best = (opp, score)
            }
        }
        return best?.opp
    }
}

struct QuotaRouterView: View {
    @ObservedObject var quotaStore: QuotaStore
    @ObservedObject var meshStore: MeshStore

    private var bucketIDs: [String] {
        QuotaRouterHelper.availableBucketIDs(local: quotaStore.snapshot, peers: meshStore.visiblePeers)
    }

    private var activeBucketID: String {
        if bucketIDs.contains(meshStore.selectedRouterBucketID) {
            return meshStore.selectedRouterBucketID
        }
        return bucketIDs.first ?? "3p-wtu-daily"
    }

    private var localPct: Int? {
        QuotaRouterHelper.localBucketPercentages(from: quotaStore.snapshot)[activeBucketID]
    }

    private var bestRemote: (name: String, pct: Int)? {
        QuotaRouterHelper.bestEligibleRemote(for: activeBucketID, peers: meshStore.visiblePeers)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if bucketIDs.isEmpty {
                Text("No per-bucket quota telemetry available from peers yet.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
            } else {
                bucketPicker
                floorControl
                if let local = localPct,
                   let remote = bestRemote,
                   local < meshStore.quotaRouterFloorPct,
                   remote.pct > local,
                   (try? FariAppState.policyAllowsSpillover(policy: meshStore.placementPolicy.fariPolicy)) == true {
                    spilloverBanner(localPct: local, remoteName: remote.name, remotePct: remote.pct)
                }
                rowsList
            }
        }
    }

    private var bucketPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 5) {
                ForEach(bucketIDs, id: \.self) { bucketID in
                    let selected = activeBucketID == bucketID
                    Button {
                        withAnimation(.easeInOut(duration: 0.12)) {
                            meshStore.selectedRouterBucketID = bucketID
                        }
                    } label: {
                        Text(QuotaRouterHelper.shortLabel(for: bucketID))
                            .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Color.accentColor : .secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.055),
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(QuotaRouterHelper.detailLabel(for: bucketID))
                }
            }
        }
    }

    private var floorControl: some View {
        HStack(spacing: 10) {
            Text("Floor \(meshStore.quotaRouterFloorPct)%")
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 66, alignment: .leading)
            Slider(
                value: Binding(
                    get: { Double(meshStore.quotaRouterFloorPct) },
                    set: { meshStore.quotaRouterFloorPct = Int(($0 / 5.0).rounded()) * 5 }
                ),
                in: 20...95,
                step: 5
            )
            .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func spilloverBanner(localPct: Int, remoteName: String, remotePct: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
            Text("Local \(localPct)% < \(meshStore.quotaRouterFloorPct)% · \(remoteName) has \(remotePct)%")
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(.primary)
                .lineLimit(2)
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
        .padding(.vertical, 7)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var rowsList: some View {
        let localLabel = meshStore.snapshot?.federation.hostLabel ?? "this-mac"
        let peerRows = meshStore.visiblePeers.compactMap { peer -> (peer: FederationPeerInfo, pct: Int)? in
            guard let pct = peer.bucketQuotaPct?[activeBucketID] else { return nil }
            return (peer, pct)
        }.sorted { lhs, rhs in
            if lhs.pct != rhs.pct { return lhs.pct > rhs.pct }
            return lhs.peer.displayName < rhs.peer.displayName
        }

        return VStack(spacing: 6) {
            if let local = localPct {
                routerRow(
                    title: "\(localLabel) (self)",
                    subtitle: meshStore.placementPolicy.shortLabel,
                    pct: local,
                    canAvoid: false,
                    isAvoided: false,
                    onToggleAvoid: {}
                )
            }
            ForEach(peerRows, id: \.peer.id) { item in
                let mode = meshStore.schedulingMode(for: item.peer)
                let avoided = mode == .deprioritized
                let canAvoid = (try? FariAppState.canAvoidPeer(
                    online: item.peer.online,
                    isEdge: item.peer.isExpectedEdgeReject,
                    mode: mode.fariMode
                )) ?? false
                routerRow(
                    title: item.peer.displayName,
                    subtitle: item.peer.isExpectedEdgeReject ? "edge" : (mode == .drained ? "drained" : item.peer.roleHint),
                    pct: item.pct,
                    canAvoid: canAvoid,
                    isAvoided: avoided,
                    onToggleAvoid: {
                        withAnimation(.easeInOut(duration: 0.12)) {
                            meshStore.setSchedulingMode(avoided ? .schedulable : .deprioritized, for: item.peer)
                        }
                    }
                )
            }
        }
    }

    private func routerRow(
        title: String,
        subtitle: String?,
        pct: Int,
        canAvoid: Bool,
        isAvoided: Bool,
        onToggleAvoid: @escaping () -> Void
    ) -> some View {
        let fraction = Double(pct) / 100.0
        let belowFloor = pct < meshStore.quotaRouterFloorPct
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                }
                Spacer(minLength: 4)
                Text("\(pct)%")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(belowFloor ? Color.orange : .primary)
                if canAvoid {
                    Button(isAvoided ? "Avoided" : "Avoid", action: onToggleAvoid)
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(isAvoided ? Color.orange : .secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isAvoided ? Color.orange.opacity(0.16) : Color.primary.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        )
                        .help(isAvoided ? "Restore normal scheduling" : "Apply −300 PreferNoSchedule taint")
                }
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    if fraction > 0 {
                        Capsule()
                            .fill(QuotaColor.color(for: fraction))
                            .frame(width: max(4, geo.size.width * min(1.0, fraction)))
                    }
                }
            }
            .frame(height: 4.5)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
