import Foundation
import NectereKit
import SwiftUI

struct SystemTabView: View {
    @ObservedObject var store: MeshStore
    let now: Date

    private var sortedPeersByRisk: [FederationPeerInfo] {
        store.visiblePeers.sorted { lhs, rhs in
            let lSwap = lhs.swapUsedBytes ?? 0
            let rSwap = rhs.swapUsedBytes ?? 0
            if lSwap != rSwap { return lSwap > rSwap }
            let lPsi = lhs.cpuPressurePct ?? 0
            let rPsi = rhs.cpuPressurePct ?? 0
            if lPsi != rPsi { return lPsi > rPsi }
            let lDisk = lhs.diskFreeBytes ?? UInt64.max
            let rDisk = rhs.diskFreeBytes ?? UInt64.max
            if lDisk != rDisk { return lDisk < rDisk }
            return lhs.displayName < rhs.displayName
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let err = store.lastSystemError {
                errorBanner(err)
            }
            if store.systemSnapshot != nil || store.localDisk != nil || store.snapshot != nil {
                ScrollView(.vertical, showsIndicators: true) {
                    bodyContent
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else if store.isRefreshingSystem {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.regular)
                    Text("Loading daemon memory & worktrees…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 10) {
                    Text("System telemetry not loaded yet.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Button("Load Now") { store.refreshSystem(force: true) }
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 10.5))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Retry") { store.refreshSystem(force: true) }
                .buttonStyle(.borderless)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.orange)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    private var bodyContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            localDaemonSection
            peerStorageSection
            if let snap = store.snapshot, let wd = snap.watchdog, let updated = wd.updatedAt {
                HStack(spacing: 6) {
                    Text("Watchdog: \(wd.lastStatus ?? "unknown")")
                    Text("·")
                    Text(updated)
                    Spacer()
                    Text("pid \(snap.runtimePID)")
                }
                .font(.system(size: 9.5).monospacedDigit())
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    private var localDaemonSection: some View {
        let host = store.snapshot?.federation.hostLabel ?? store.snapshot?.health?.hostLabel ?? "this-mac"
        let disk = store.localDisk ?? store.systemSnapshot?.localDisk
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("THIS MAC · \(host.uppercased())")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
                Spacer()
                if let up = store.snapshot?.health?.uptimeSeconds, up > 0 {
                    Text("up \(QuotaFormatters.durationShort(up))")
                        .font(.system(size: 9.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 4)

            if let mem = store.systemSnapshot?.memory {
                memoryCard(mem)
            }

            if let disk {
                localDiskCard(disk)
            }

            worktreesCard
        }
    }

    private func localDiskCard(_ disk: LocalDiskUsage) -> some View {
        let dotColor: Color = disk.isLowSpace ? .red : (disk.isWarningSpace ? .orange : .green)
        let barColor: Color = disk.isLowSpace ? .red : (disk.isWarningSpace ? .orange : .accentColor)
        let freeStr = NectereFormatters.bytesCompact(disk.availableBytes)
        let usedStr = NectereFormatters.bytesCompact(disk.usedBytes)
        let totalStr = NectereFormatters.bytesCompact(disk.totalBytes)
        let rawFreeStr = NectereFormatters.bytesCompact(disk.rawFreeBytes)

        var detailParts = ["\(usedStr) used / \(totalStr) total"]
        if disk.purgeableBytes >= 5_368_709_120 {
            detailParts.append("\(NectereFormatters.bytesCompact(disk.purgeableBytes)) purgeable")
        }

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 6.5, height: 6.5)
                Text("Local disk")
                    .font(.system(size: 11.5, weight: .medium))
                Text(disk.volumeName)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(freeStr) free (\(disk.usedPercent)%)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(disk.isLowSpace ? Color.red : (disk.isWarningSpace ? Color.orange : .primary))
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    if disk.usedFraction > 0 {
                        Capsule()
                            .fill(barColor)
                            .frame(width: max(5, geo.size.width * min(1.0, disk.usedFraction)))
                    }
                }
            }
            .frame(height: 5.5)

            Text(detailParts.joined(separator: " · "))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8.5)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .help("Volume: \(disk.volumeName) · Available (Finder): \(freeStr) · Unallocated (df): \(rawFreeStr) · Total: \(totalStr)")
    }

    private func memoryCard(_ mem: RuntimeMemorySnapshot) -> some View {
        let heapStr = formatMiB(mem.heapObjectsBytes)
        let limitStr = mem.effectiveLimitBytes.map(formatMiB)
        let fraction = mem.heapFraction ?? 0
        let pct = Int((fraction * 100.0).rounded())
        let barColor: Color = fraction >= 0.80 ? .red : (fraction >= 0.65 ? .orange : .accentColor)
        let snapCount = mem.caches?.snapshotCacheEntries ?? 0
        let usageCount = mem.caches?.usageCacheEntries ?? 0
        let sseSubs = mem.caches?.sseSubscribers ?? 0
        let staticBytes = UInt64(max(0, mem.caches?.staticAssetsBytes ?? 0))

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("dag-runner heap")
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                if let limitStr {
                    Text("\(heapStr) / \(limitStr) (\(pct)%)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(fraction >= 0.80 ? Color.red : .primary)
                } else {
                    Text(heapStr)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                }
            }

            if mem.effectiveLimitBytes != nil {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        if fraction > 0 {
                            Capsule()
                                .fill(barColor)
                                .frame(width: max(5, geo.size.width * min(1.0, fraction)))
                        }
                    }
                }
                .frame(height: 5.5)
            }

            HStack(spacing: 6) {
                statTile(title: "Goroutines", value: "\(mem.numGoroutine)")
                statTile(title: "GC Cycles", value: "\(mem.gcCyclesTotal)")
                statTile(
                    title: "Caches",
                    value: "\(snapCount) snap · \(usageCount) use"
                )
                .help("SSE subscribers: \(sseSubs) · Static assets: \(NectereFormatters.bytesCompact(staticBytes))")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func statTile(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 10.5, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7)
        .padding(.vertical, 5.5)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var worktreesCard: some View {
        let wt = store.systemSnapshot?.worktrees
        let total = wt?.count ?? 0
        let stale = wt?.staleCount ?? 0
        let activeSwarms = wt?.activeSwarmIDs.count ?? (store.snapshot?.health?.activeSwarms ?? 0)
        let hasStale = stale > 0

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(hasStale ? Color.orange : Color.green)
                        .frame(width: 6.5, height: 6.5)
                    Text("Managed git worktrees")
                        .font(.system(size: 11.5, weight: .medium))
                }
                Text("\(stale) stale (\(total) total) · \(activeSwarms) active swarm\(activeSwarms == 1 ? "" : "s")")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button {
                store.pruneWorktrees()
            } label: {
                if store.isPruningWorktrees {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini).scaleEffect(0.75)
                        Text("Pruning…").font(.system(size: 10, weight: .medium))
                    }
                } else {
                    Text(hasStale ? "Prune (\(stale))" : (total > 0 ? "Prune" : "Clean"))
                        .font(.system(size: 10, weight: .semibold))
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(hasStale ? Color.accentColor : .secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                hasStale ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.07),
                in: RoundedRectangle(cornerRadius: 5.5, style: .continuous)
            )
            .disabled(store.isPruningWorktrees)
            .help("Run POST /api/worktrees/prune to clean inactive orphan worktrees")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var peerStorageSection: some View {
        let peers = sortedPeersByRisk
        let topHost = peers.first?.sshHost(using: store.config) ?? "peer"

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("PEER STORAGE & PRESSURE")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
                Spacer()
                if !peers.isEmpty {
                    Button("Copy disk check") {
                        let cmd = NectereVersionInspector.copyableDiskCheckCommand(sshHost: topHost, config: store.config)
                        withAnimation { store.copyCommand(cmd, feedback: "Copied disk check (\(topHost))") }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .help("Copy disk & swap check command for \(topHost)")
                }
            }
            .padding(.horizontal, 4)

            if peers.isEmpty {
                Text("No peers reported.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            } else {
                VStack(spacing: 6) {
                    ForEach(peers) { peer in
                        peerStorageRow(peer)
                    }
                }
            }
        }
    }

    private func peerStorageRow(_ peer: FederationPeerInfo) -> some View {
        let swap = peer.swapUsedBytes ?? 0
        let swapWarn = swap >= 536_870_912 // >= 512 MiB
        let disk = peer.diskFreeBytes ?? 0
        let diskWarn = disk > 0 && disk < 21_474_836_480 // < 20 GiB
        let psi = peer.cpuPressurePct ?? 0
        let psiWarn = psi >= 1.0
        let mode = store.schedulingMode(for: peer)
        let avoided = mode == .deprioritized
        let canAvoid = peer.online && !peer.isExpectedEdgeReject && mode != .drained
        let showAvoidButton = canAvoid && (swap >= 104_857_600 || psiWarn || diskWarn || avoided)

        let dotColor: Color = !peer.online
            ? MeshColor.forPeer(peer.healthKind)
            : ((swapWarn || diskWarn || psiWarn) ? .orange : .green)

        var detailParts: [String] = []
        if disk > 0 { detailParts.append("\(NectereFormatters.bytesCompact(disk)) free") }
        detailParts.append(swap > 0 ? "\(NectereFormatters.bytesCompact(swap)) swap" : "0 swap")
        if let mem = NectereFormatters.memorySummary(avail: peer.memAvailBytes, total: peer.memTotalBytes) {
            detailParts.append("\(mem) RAM")
        }

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 5) {
                    Circle().fill(dotColor).frame(width: 6.5, height: 6.5)
                    Text(peer.displayName)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                    if psiWarn {
                        Text(String(format: "PSI %.1f%%", psi))
                            .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                    if peer.isExpectedEdgeReject {
                        Text("edge")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.teal)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1)
                            .background(Color.teal.opacity(0.12), in: Capsule())
                    }
                }
                Text(detailParts.joined(separator: " · "))
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle((swapWarn || diskWarn) ? Color.orange : .secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if showAvoidButton {
                Button(avoided ? "Avoided" : "Avoid") {
                    withAnimation(.easeInOut(duration: 0.12)) {
                        store.setSchedulingMode(avoided ? .schedulable : .deprioritized, for: peer)
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(avoided ? Color.orange : .secondary)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(
                    avoided ? Color.orange.opacity(0.16) : Color.primary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                )
            } else if disk > 0 {
                Text(NectereFormatters.bytesCompact(disk))
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func formatMiB(_ bytes: UInt64) -> String {
        let mib = Double(bytes) / 1_048_576.0
        if mib >= 100.0 { return String(format: "%.0f MiB", mib) }
        return String(format: "%.1f MiB", mib)
    }
}
