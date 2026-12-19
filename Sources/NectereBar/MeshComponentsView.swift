import Foundation
import NectereKit
import SwiftUI

// MARK: - Cache Matrix View (Repo & GoCache Warmth)

struct MeshCacheMatrixView: View {
    @ObservedObject var store: MeshStore
    let peers: [FederationPeerInfo]

    var body: some View {
        let allFPs = store.allWarmRepoFingerprints
        let activeFP = (store.selectedCacheRepoFP.flatMap { allFPs.contains($0) ? $0 : nil }) ?? allFPs.first

        return VStack(alignment: .leading, spacing: 8) {
            if allFPs.isEmpty {
                Text("No warm repo fingerprints reported by peers yet.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            } else if let activeFP {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(allFPs, id: \.self) { fp in
                            let selected = fp == activeFP
                            let name = store.repoDisplayName(for: fp)
                            Button {
                                withAnimation(.easeInOut(duration: 0.12)) {
                                    store.selectedCacheRepoFP = fp
                                }
                            } label: {
                                Text(name)
                                    .font(.system(size: 10, weight: selected ? .semibold : .medium).monospaced())
                                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                                    .padding(.horizontal, 7.5)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.055),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                            .help("Repo fingerprint: \(fp)")
                        }
                    }
                }

                let warmCount = peers.filter { store.isRepoWarm(activeFP, on: $0) }.count
                let isLocalMatched = store.localRepoMap[activeFP] != nil
                HStack(spacing: 5) {
                    Text("fp \(String(activeFP.prefix(8)))")
                        .font(.system(size: 9.5).monospaced())
                        .foregroundStyle(.tertiary)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text("\(warmCount)/\(peers.count) peers warm")
                        .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let local = store.localRepoMap[activeFP] {
                        Text(local.name)
                            .font(.system(size: 9.5).monospaced())
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 4)

                VStack(spacing: 6) {
                    ForEach(peers) { peer in
                        peerCacheRow(peer: peer, activeFP: activeFP, isLocalMatched: isLocalMatched)
                    }
                }
            }
        }
    }

    private func peerCacheRow(peer: FederationPeerInfo, activeFP: String, isLocalMatched: Bool) -> some View {
        let warm = store.isRepoWarm(activeFP, on: peer)
        let warmingKey = "\(peer.id):\(activeFP)"
        let isWarming = store.warmingRepoKeys.contains(warmingKey)
        let hasMux = store.versionInfo(for: peer)?.hasLiveMux == true
        let repoCount = (peer.warmRepoFingerprints ?? []).count

        var caps: [String] = ["\(repoCount) repos"]
        if peer.goCacheWarm == true { caps.append("gocache") }
        if peer.supportsGitRefRemote == true { caps.append("git_ref") }
        if let tools = peer.availableTools, tools.contains("fuse_overlayfs") {
            caps.append("overlayfs")
        }

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(warm ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 6.5, height: 6.5)
                    Text(peer.displayName)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                    versionPill(warm ? "warm" : "cold", tint: warm ? .green : .secondary)
                }
                Text(caps.joined(separator: " · "))
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if warm {
                Text("hit")
                    .font(.system(size: 10, weight: .medium).monospaced())
                    .foregroundStyle(.green)
            } else if isLocalMatched && (peer.hostLabel != nil || peer.profileName != nil) {
                Button {
                    store.warmRepo(fingerprint: activeFP, on: peer)
                } label: {
                    if isWarming {
                        ProgressView().controlSize(.mini).scaleEffect(0.7)
                    } else {
                        HStack(spacing: 2) {
                            Text("Warm")
                                .font(.system(size: 9.5, weight: .medium))
                            if !hasMux {
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 7.5, weight: .semibold))
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(.orange)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                .disabled(isWarming)
                .help(hasMux ? "Run git fetch via existing SSH mux" : "Open terminal to warm repo over interactive SSH")
            } else {
                Text("remote only")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7.5)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Shared Version & Update Controls

@ViewBuilder
func driftPill(_ drift: VersionDrift) -> some View {
    switch drift {
    case .updateAvailable(let target, let isUpstream):
        versionPill("update", tint: .orange)
            .help(isUpstream ? "Differs from origin/main (\(target))" : "Differs from local (\(target))")
    case .current(let target, let isUpstream):
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 9))
            .foregroundStyle(.green.opacity(0.85))
            .help(isUpstream ? "Matches origin/main (\(target))" : "Matches local (\(target))")
    case .unknown:
        EmptyView()
    }
}

func versionPill(_ text: String, tint: Color) -> some View {
    Text(text)
        .font(.system(size: 8.5, weight: .semibold))
        .foregroundStyle(tint)
        .padding(.horizontal, 4.5)
        .padding(.vertical, 1)
        .background(tint.opacity(0.14), in: Capsule())
}

struct NodeUpdateActionControl: View {
    let state: NodeUpdatePhase
    let isHighlighted: Bool
    let needsTerminal: Bool
    let helpText: String
    let onUpdate: () -> Void
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        switch state {
        case .confirmingBusy(let active):
            HStack(spacing: 4) {
                Button {
                    onConfirm()
                } label: {
                    Text("Busy (\(active)) · Run")
                        .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.16), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Node has \(active) active worker\(active == 1 ? "" : "s"); click again to update anyway")

                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(3)
                }
                .buttonStyle(.plain)
                .help("Cancel")
            }

        case .running:
            HStack(spacing: 4) {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.75)
                    .frame(width: 11, height: 11)
                Text("Updating…")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(2)
                }
                .buttonStyle(.plain)
                .help("Cancel update")
            }

        default:
            Button(action: onUpdate) {
                HStack(spacing: 2.5) {
                    Text("Update")
                        .font(.system(size: 9.5, weight: .medium))
                    if needsTerminal {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 7.5, weight: .semibold))
                    }
                }
                .foregroundStyle(isHighlighted ? Color.orange : Color.secondary)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2)
                .background(
                    isHighlighted ? Color.orange.opacity(0.16) : Color.primary.opacity(0.07),
                    in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .help(helpText)
        }
    }
}

struct NodeUpdateStatusStrip: View {
    let state: NodeUpdatePhase
    let showTerminalFallback: Bool
    let onOpenLog: (URL) -> Void
    let onOpenInTerminal: () -> Void
    let onRetry: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        switch state {
        case .running(_, let line, let logURL):
            HStack(spacing: 5) {
                Text(line)
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Button("Log") { onOpenLog(logURL) }
                    .buttonStyle(.plain)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 5, style: .continuous))

        case .launchedInTerminal:
            HStack(spacing: 5) {
                Image(systemName: "terminal")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                Text("Opened in terminal — complete SSH auth if prompted, then refresh.")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 5, style: .continuous))

        case .succeeded(_, let summary, let logURL):
            HStack(spacing: 5) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.green)
                Text(summary)
                    .font(.system(size: 9).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Button("Log") { onOpenLog(logURL) }
                    .buttonStyle(.plain)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(.secondary)
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 5, style: .continuous))

        case .failed(_, let message, let logURL):
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(.red)
                    .padding(.top, 1)
                Text(message)
                    .font(.system(size: 9))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    Button("Log") { onOpenLog(logURL) }
                        .buttonStyle(.plain)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.red)
                    if showTerminalFallback {
                        Button("Terminal ↗", action: onOpenInTerminal)
                            .buttonStyle(.plain)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.red)
                    }
                    Button("Retry", action: onRetry)
                        .buttonStyle(.plain)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.red)
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3.5)
            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 5, style: .continuous))

        case .idle, .confirmingBusy:
            EmptyView()
        }
    }
}
