import Foundation

public enum NectereFormatters {
    public static func parseISO8601(_ string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: string) {
            return date
        }
        let basic = ISO8601DateFormatter()
        basic.formatOptions = [.withInternetDateTime]
        return basic.date(from: string)
    }

    public static func bytesCompact(_ bytes: UInt64) -> String {
        let tib = Double(bytes) / 1_099_511_627_776.0
        if tib >= 10.0 { return String(format: "%.0fT", tib) }
        if tib >= 1.0 { return String(format: "%.1fT", tib) }
        let gib = Double(bytes) / 1_073_741_824.0
        if gib >= 10.0 { return String(format: "%.0fG", gib) }
        if gib >= 1.0 { return String(format: "%.1fG", gib) }
        let mib = Double(bytes) / 1_048_576.0
        if mib >= 1.0 { return String(format: "%.0fM", mib) }
        return "\(bytes)B"
    }

    public static func memorySummary(avail: UInt64?, total: UInt64?) -> String? {
        guard let avail, let total, total > 0 else { return nil }
        return "\(bytesCompact(avail))/\(bytesCompact(total))"
    }

    public static func relativePast(_ date: Date, relativeTo now: Date) -> String {
        let delta = max(0, now.timeIntervalSince(date))
        if delta < 5 { return "just now" }
        if delta < 60 { return "\(Int(delta))s ago" }
        let minutes = Int(delta / 60.0)
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        let remMin = minutes % 60
        if hours < 24 { return remMin > 0 ? "\(hours)h \(remMin)m ago" : "\(hours)h ago" }
        return "\(hours / 24)d ago"
    }

    public static func relativeFuture(_ date: Date, relativeTo now: Date) -> String {
        let delta = date.timeIntervalSince(now)
        if delta <= 1 { return "now" }
        if delta < 60 { return "\(Int(delta.rounded(.up)))s" }
        let minutes = Int((delta / 60.0).rounded(.up))
        return "\(minutes)m"
    }

    public static func plainTextSummary(
        for snapshot: MeshSnapshot,
        ignoring ignored: Set<String> = [],
        relativeTo now: Date = Date()
    ) -> String {
        let peers = snapshot.visiblePeers(ignoring: ignored)
        let online = snapshot.onlineCount(ignoring: ignored)
        let eligible = snapshot.eligibleCount(ignoring: ignored)
        let free = snapshot.remoteFreeSlots(ignoring: ignored)
        let maxS = snapshot.remoteMaxSlots(ignoring: ignored)
        let updated = relativePast(snapshot.fetchedAt, relativeTo: now)

        var lines = [
            "Nectere Mesh: \(snapshot.overallStatus(ignoring: ignored).label) (\(online)/\(peers.count) online, \(eligible) eligible, \(free)/\(maxS) slots, bridge=\(snapshot.effectiveBridgeState), updated \(updated))",
        ]
        if let err = snapshot.federation.lastError, !err.isEmpty {
            lines.append("Bridge error: \(err)")
        }
        for peer in peers {
            var parts = ["\(peer.displayName): \(peer.healthKind.label)"]
            if peer.online {
                parts.append("slots \(peer.freeSlots)/\(peer.maxSlots)")
                if let rtt = peer.rttMs, rtt > 0 { parts.append("\(rtt)ms") }
                if let load = peer.load1m { parts.append(String(format: "load %.2f", load)) }
                if let mem = memorySummary(avail: peer.memAvailBytes, total: peer.memTotalBytes) {
                    parts.append("ram \(mem)")
                }
            } else if let reason = peer.ineligibleReason, !reason.isEmpty {
                parts.append(reason)
            }
            lines.append("- " + parts.joined(separator: " · "))
        }
        return lines.joined(separator: "\n")
    }

    public static func oneLineTooltip(
        for snapshot: MeshSnapshot,
        ignoring ignored: Set<String> = []
    ) -> String {
        let online = snapshot.onlineCount(ignoring: ignored)
        let total = snapshot.totalCount(ignoring: ignored)
        let eligible = snapshot.eligibleCount(ignoring: ignored)
        let free = snapshot.remoteFreeSlots(ignoring: ignored)
        let maxS = snapshot.remoteMaxSlots(ignoring: ignored)
        return "Mesh: \(online)/\(total) online (\(eligible) eligible) · \(free)/\(maxS) slots · \(snapshot.effectiveBridgeState)"
    }
}

/// Safe, copy-pasteable shell recovery commands (no `#` comments).
/// Site-specific commands can be supplied in `~/.config/nectere-bar/config.json`.
public enum NectereRecoveryHints {
    public struct Hint: Sendable, Equatable {
        public let label: String
        public let command: String
        public init(label: String, command: String) {
            self.label = label
            self.command = command
        }
    }

    public static func bridgeHint(config: NectereBarConfig = .load()) -> Hint {
        if let cmd = config.bridgeRecoveryCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
           !cmd.isEmpty {
            let label = config.bridgeRecoveryLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Hint(label: (label?.isEmpty == false ? label! : "Copy bridge fix"), command: cmd)
        }
        return Hint(label: "Copy daemon status", command: "dag-ctl daemon status")
    }

    public static func multiPeerHint(config: NectereBarConfig = .load()) -> Hint? {
        guard let cmd = config.multiPeerRecoveryCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cmd.isEmpty else {
            return nil
        }
        let label = config.multiPeerRecoveryLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
        return Hint(label: (label?.isEmpty == false ? label! : "Copy mesh warmup"), command: cmd)
    }

    public static func peerHint(host: String, config: NectereBarConfig = .load()) -> Hint {
        let safeHost = NectereVersionInspector.isValidSSHHost(host) ? host : "peer"
        if let tmpl = config.peerRecoveryCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
           !tmpl.isEmpty {
            let label = config.peerRecoveryLabel?.trimmingCharacters(in: .whitespacesAndNewlines)
            let cmd = tmpl.replacingOccurrences(of: "{host}", with: safeHost)
            return Hint(label: (label?.isEmpty == false ? label! : "Copy peer fix"), command: cmd)
        }
        let ssh = config.resolvedSSHBinary()
        return Hint(label: "Copy SSH check", command: "\(ssh) \(NectereVersionInspector.shellQuote(safeHost)) true")
    }

    public static func watchdogDryRun(
        ignoredPeers: Set<String>,
        config: NectereBarConfig = .load()
    ) -> Hint? {
        guard let base = config.watchdogDryRunCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
              !base.isEmpty else {
            return nil
        }
        let sorted = ignoredPeers.sorted().joined(separator: ",")
        let flag = sorted.isEmpty ? "" : " --ignore-peers \(sorted)"
        let cmd = base.contains("{ignore_peers}")
            ? base.replacingOccurrences(of: "{ignore_peers}", with: sorted)
            : base + flag
        return Hint(label: "Copy dry-run", command: cmd)
    }

    public static func primaryHint(
        for snapshot: MeshSnapshot,
        ignoring ignored: Set<String>,
        config: NectereBarConfig = .load()
    ) -> Hint? {
        if !snapshot.isBridgeConnected {
            return bridgeHint(config: config)
        }
        let offline = snapshot.visiblePeers(ignoring: ignored).filter { !$0.online }
        if offline.count >= 2, let multi = multiPeerHint(config: config) {
            return multi
        }
        if let only = offline.first, only.hostLabel != nil || only.profileName != nil {
            return peerHint(host: only.sshHost(using: config), config: config)
        }
        return nil
    }
}
