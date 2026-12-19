import Foundation
import NectereKit
import SwiftUI

struct ExperimentsTabView: View {
    @ObservedObject var store: MeshStore
    let now: Date

    var body: some View {
        VStack(spacing: 0) {
            if let err = store.lastExperimentsError {
                errorBanner(err)
            }
            if let snap = store.experimentsSnapshot {
                ScrollView(.vertical, showsIndicators: true) {
                    bodyContent(snap: snap)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else if store.isRefreshingExperiments {
                VStack(spacing: 10) {
                    ProgressView().controlSize(.regular)
                    Text("Loading experiments & JEV scorecard…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 10) {
                    Text("Experiment telemetry not loaded yet.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Button("Load Now") { store.refreshExperiments(force: true) }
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
            Button("Retry") { store.refreshExperiments(force: true) }
                .buttonStyle(.borderless)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.orange)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
    }

    private func bodyContent(snap: ExperimentsSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            experimentsSection(snap: snap)
            jevSection(snap: snap)
            historyAndEpochSection(snap: snap)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    private func experimentsSection(snap: ExperimentsSnapshot) -> some View {
        let running = snap.runningCount
        let epochNum = snap.currentEpoch?.epoch ?? 1

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("A/B ROLLOUTS")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .tracking(0.6)
                Text("\(running) running")
                    .font(.system(size: 9, weight: .semibold).monospacedDigit())
                    .foregroundStyle(running > 0 ? Color.accentColor : .secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(
                        running > 0 ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.12),
                        in: Capsule()
                    )
                Spacer()
                Text("Epoch \(epochNum)")
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 4)

            if snap.experiments.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("No experiments registered on local daemon")
                        .font(.system(size: 11.5, weight: .medium))
                    Text("`/api/telemetry/experiments` returned an empty list. Staged or active experiments registered via `dag-ctl exp` will appear here with rollout sliders.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                VStack(spacing: 6) {
                    ForEach(snap.experiments) { spec in
                        experimentCard(spec)
                    }
                }
            }
        }
    }

    private func experimentCard(_ spec: ExperimentSpec) -> some View {
        let draft = store.draftPct(for: spec)
        let isDirty = draft != spec.treatmentPct
        let stateTint: Color = switch spec.normalizedState {
        case "running", "baking": .accentColor
        case "paused", "awaiting_graduation_approval": .orange
        case "graduated": .green
        case "rolled_back", "killed": .red
        default: .secondary
        }

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(spec.id)
                    .font(.system(size: 11, weight: .semibold).monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Text(spec.stateDisplayLabel)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(stateTint)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(stateTint.opacity(0.14), in: Capsule())
            }

            if let desc = spec.description, !desc.isEmpty {
                Text(desc)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else if !spec.flagKey.isEmpty {
                Text("\(spec.flagKey) · layer \(spec.layer.isEmpty ? "default" : spec.layer)")
                    .font(.system(size: 10).monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            HStack(spacing: 8) {
                Slider(
                    value: Binding(
                        get: { Double(store.draftPct(for: spec)) },
                        set: { store.setDraftPct(Int(($0 / 5.0).rounded()) * 5, for: spec.id) }
                    ),
                    in: 0...100,
                    step: 5
                )
                .controlSize(.small)
                .disabled(spec.isTerminal || store.isMutatingExperiment)

                Text("\(draft)%")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .frame(width: 34, alignment: .trailing)
            }

            HStack(spacing: 6) {
                Text("[\(spec.bucketStart),\(spec.bucketEnd)) · ep \(spec.runtimeEpoch)")
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 4)
                if !spec.isTerminal {
                    Button(spec.isRunningLike ? "Pause" : "Activate") {
                        store.toggleExperimentState(for: spec)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    .disabled(store.isMutatingExperiment)
                }
                if isDirty && !spec.isTerminal {
                    Button("Save %") {
                        store.saveExperimentPct(for: spec)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    .disabled(store.isMutatingExperiment)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func jevSection(snap: ExperimentsSnapshot) -> some View {
        let sc = snap.jev?.scorecard
        let verdict = sc?.verdict ?? "UNAVAILABLE"
        let n = sc?.n ?? 0
        let v5 = sc?.ab?.v5xs
        let badgeTint: Color = switch verdict.uppercased() {
        case "PASS", "PROMOTE", "HEALTHY": .green
        case "FAIL", "REGRESS", "BLOCKED": .red
        case "HOLD", "WARN": .orange
        default: .secondary
        }

        return VStack(alignment: .leading, spacing: 6) {
            Text("JEV SHADOW SCORECARD")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text("v5xs vs v4xs")
                        .font(.system(size: 11.5, weight: .medium))
                    Spacer()
                    Text(n > 0 ? String(format: "%.1f%% agree · n=%d", sc?.agreementPct ?? 0, n) : verdict)
                        .font(.system(size: 9, weight: .semibold).monospacedDigit())
                        .foregroundStyle(badgeTint)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(badgeTint.opacity(0.14), in: Capsule())
                }

                if let sc, n > 0 {
                    let brier = v5?.brier ?? 0
                    Text(String(format: "p50 %.0fms · p95 %.0fms · Brier %.2f · %d err", sc.p50LatencyMs, sc.p95LatencyMs, brier, sc.errorCount))
                        .font(.system(size: 10).monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    let reason = sc?.verdictReason ?? "shadow runner/store disabled"
                    Text("n=0 · \(reason)")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    private func historyAndEpochSection(snap: ExperimentsSnapshot) -> some View {
        let hist = store.snapshot?.health?.history
        let graphs = snap.graphs
        let epochNum = snap.currentEpoch?.epoch ?? 1
        let localSwarms = graphs?.swarmCount ?? (store.snapshot?.health?.totalSwarms ?? 0)
        let mutated = graphs?.mutatedSwarmCount ?? 0
        let surgery = graphs?.totalSurgeryActions ?? 0
        let boardEntries = graphs?.totalBoardEntries ?? 0
        let remoteCount = hist?.remoteCount ?? 0
        let registryHost = hist?.registryHost ?? "hub"
        let registryOnline = hist?.registryOnline ?? false

        return VStack(alignment: .leading, spacing: 6) {
            Text("SHARED HISTORY & EPOCH")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.6)
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shared History & Graphs")
                            .font(.system(size: 11.5, weight: .medium))
                        Text("\(localSwarms) local (\(mutated) mutated, \(surgery) surgery) · \(remoteCount) remote via \(registryHost)")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    if hist?.configured == true {
                        Circle()
                            .fill(registryOnline ? Color.green : Color.orange)
                            .frame(width: 7, height: 7)
                            .help(registryOnline ? "History registry online (\(registryHost))" : "History registry offline")
                    }
                }

                Divider()

                if store.showingEpochBump {
                    HStack(spacing: 5) {
                        TextField("Reason for epoch bump…", text: $store.epochBumpReason)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 10.5))
                        Button("Bump → \(epochNum + 1)") {
                            let reason = store.epochBumpReason.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !reason.isEmpty else { return }
                            store.bumpRuntimeEpoch(reason: reason)
                            store.epochBumpReason = ""
                            store.showingEpochBump = false
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .disabled(store.epochBumpReason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isMutatingExperiment)

                        Button {
                            store.showingEpochBump = false
                            store.epochBumpReason = ""
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(3)
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    HStack(spacing: 6) {
                        Text("\(boardEntries) board entries · Epoch \(epochNum)")
                            .font(.system(size: 10).monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Bump Epoch…") {
                            withAnimation(.easeInOut(duration: 0.12)) {
                                store.showingEpochBump = true
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8.5)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}
