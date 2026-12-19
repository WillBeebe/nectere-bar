import AppKit
import Foundation
import NectereKit

// MARK: - Raw CLI JSON Schema (`agy usage --json`)

struct AgyUsageEnvelope: Codable, Sendable {
    let status: String?
    let response: String?
    let error: String?
    let command: AgyCommand?
}

struct AgyCommand: Codable, Sendable {
    let name: String?
    let data: AgyUsageData?
}

struct AgyUsageData: Codable, Sendable {
    let groups: [AgyQuotaGroup]?
}

struct AgyQuotaGroup: Codable, Sendable {
    let name: String
    let description: String?
    let buckets: [AgyQuotaBucket]?
}

struct AgyQuotaBucket: Codable, Sendable {
    let id: String?
    let name: String?
    let description: String?
    let window: String?
    let remainingFraction: Double?
    let resetTime: String?

    enum CodingKeys: String, CodingKey {
        case id, name, description, window
        case remainingFraction = "remaining_fraction"
        case resetTime = "reset_time"
    }
}

// MARK: - Domain Models

enum QuotaCategory: String, Codable, Sendable, CaseIterable {
    case gemini
    case thirdParty
    case other

    var fariCategory: FariAppState.QuotaCategory {
        switch self {
        case .gemini: return .gemini
        case .thirdParty: return .thirdParty
        case .other: return .other
        }
    }

    init(fariCategory: FariAppState.QuotaCategory) {
        switch fariCategory {
        case .gemini: self = .gemini
        case .thirdParty: self = .thirdParty
        case .other: self = .other
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "claude", "thirdParty":
            self = .thirdParty
        case "gemini":
            self = .gemini
        case "other":
            self = .other
        default:
            self = .other
        }
    }
}

struct QuotaBucket: Codable, Sendable, Identifiable, Equatable {
    let id: String
    let name: String
    let description: String?
    let window: String?
    let remainingFraction: Double
    let resetTime: Date?

    var roundedPercent: Int {
        Int((remainingFraction * 100.0).rounded())
    }

    var hasTraceRemaining: Bool {
        remainingFraction > 0.0001 && roundedPercent == 0
    }

    var percentLabel: String {
        "\(roundedPercent)%"
    }
}

struct QuotaGroup: Codable, Sendable, Identifiable, Equatable {
    let id: String
    let rawName: String
    let displayName: String
    let subtitleBadge: String?
    let rawDescription: String?
    let rawModels: [String]
    let modelFamilies: [String]
    let category: QuotaCategory
    let thirdPartyComposition: FariAppState.ThirdPartyComposition?
    let buckets: [QuotaBucket]

    var primaryBucket: QuotaBucket? {
        buckets.min(by: { $0.remainingFraction < $1.remainingFraction })
    }

    var remainingFraction: Double {
        primaryBucket?.remainingFraction ?? 0.0
    }

    var roundedPercent: Int {
        primaryBucket?.roundedPercent ?? 0
    }

    var hasTraceRemaining: Bool {
        primaryBucket?.hasTraceRemaining ?? false
    }

    var isExpandable: Bool {
        !rawModels.isEmpty || rawDescription != nil || !buckets.isEmpty
    }

    var shortCode: String {
        if category == .thirdParty {
            let comp = thirdPartyComposition ?? .genericThirdParty
            return (try? FariAppState.thirdPartyShortCode(comp: comp)) ?? "3P"
        }
        let lower = rawName.lowercased()
        switch lower {
        case "gemini pro next": return "PN"
        case "gemini flash next": return "FN"
        case "gemini flash lite": return "FL"
        case "gemini flash": return "F"
        case "gemini pro": return "P"
        default: break
        }

        let tokens = rawName
            .split(separator: " ")
            .map(String.init)
            .filter { !["gemini", "models", "model", "third-party"].contains($0.lowercased()) }
        if tokens.isEmpty { return String(rawName.prefix(2)).uppercased() }
        if tokens.count == 1 { return String(tokens[0].prefix(3)) }
        return tokens.prefix(3).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }

    var shouldShowFamiliesLine: Bool {
        guard !modelFamilies.isEmpty else { return false }
        if modelFamilies.count == 1 {
            let only = modelFamilies[0]
            if only.caseInsensitiveCompare(displayName) == .orderedSame
                || only.caseInsensitiveCompare(rawName) == .orderedSame {
                return false
            }
        }
        return true
    }
}

struct QuotaSnapshot: Codable, Sendable, Equatable {
    let fetchedAt: Date
    let groups: [QuotaGroup]

    var geminiGroups: [QuotaGroup] { groups.filter { $0.category == .gemini } }
    var thirdPartyGroups: [QuotaGroup] { groups.filter { $0.category == .thirdParty } }
    var otherGroups: [QuotaGroup] { groups.filter { $0.category == .other } }
    var orderedGroups: [QuotaGroup] { geminiGroups + thirdPartyGroups + otherGroups }

    var primaryGeminiGroup: QuotaGroup? {
        geminiGroups.first(where: { $0.rawName.localizedCaseInsensitiveContains("pro") })
            ?? geminiGroups.first
    }

    var lowestGeminiGroup: QuotaGroup? {
        geminiGroups.min(by: { $0.remainingFraction < $1.remainingFraction })
    }

    var primaryThirdPartyGroup: QuotaGroup? {
        thirdPartyGroups.min(by: { $0.remainingFraction < $1.remainingFraction })
    }

    var lowestOverallGroup: QuotaGroup? {
        groups.min(by: { $0.remainingFraction < $1.remainingFraction })
    }
}

enum MenuBarStyle: String, CaseIterable, Identifiable {
    case proAndThirdParty
    case lowestGeminiAndThirdParty
    case allGroups
    case lowestOverall
    case iconOnly

    var id: String { rawValue }

    init?(persistedRawValue: String) {
        switch persistedRawValue {
        case "proAndClaude":
            self = .proAndThirdParty
        case "lowestGeminiAndClaude":
            self = .lowestGeminiAndThirdParty
        default:
            self.init(rawValue: persistedRawValue)
        }
    }

    var fariStyle: FariAppState.MenuBarStyle {
        switch self {
        case .proAndThirdParty: return .proAndThirdParty
        case .lowestGeminiAndThirdParty: return .lowestGeminiAndThirdParty
        case .allGroups: return .allGroups
        case .lowestOverall: return .lowestOverall
        case .iconOnly: return .iconOnly
        }
    }

    init(fariStyle: FariAppState.MenuBarStyle) {
        switch fariStyle {
        case .proAndThirdParty: self = .proAndThirdParty
        case .lowestGeminiAndThirdParty: self = .lowestGeminiAndThirdParty
        case .allGroups: self = .allGroups
        case .lowestOverall: self = .lowestOverall
        case .iconOnly: self = .iconOnly
        }
    }

    var label: String {
        (try? FariAppState.menuBarStyleLabel(style: fariStyle)) ?? rawValue
    }
}

enum RefreshInterval: Int, CaseIterable, Identifiable {
    case oneMin = 60
    case fiveMin = 300
    case tenMin = 600
    case fifteenMin = 900
    case thirtyMin = 1800

    var id: Int { rawValue }

    var fariInterval: FariAppState.RefreshInterval {
        switch self {
        case .oneMin: return .oneMin
        case .fiveMin: return .fiveMin
        case .tenMin: return .tenMin
        case .fifteenMin: return .fifteenMin
        case .thirtyMin: return .thirtyMin
        }
    }

    init(fariInterval: FariAppState.RefreshInterval) {
        switch fariInterval {
        case .oneMin: self = .oneMin
        case .fiveMin: self = .fiveMin
        case .tenMin: self = .tenMin
        case .fifteenMin: self = .fifteenMin
        case .thirtyMin: self = .thirtyMin
        }
    }

    var seconds: TimeInterval {
        let sec = (try? FariAppState.refreshIntervalSeconds(interval: fariInterval)) ?? UInt64(rawValue)
        return TimeInterval(sec)
    }

    var label: String {
        switch self {
        case .oneMin: return "1 minute"
        case .fiveMin: return "5 minutes"
        case .tenMin: return "10 minutes"
        case .fifteenMin: return "15 minutes"
        case .thirtyMin: return "30 minutes"
        }
    }
}

// MARK: - Formatting & Parsing Helpers

enum QuotaFormatters {
    static func parseISO8601(_ string: String?) -> Date? {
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

    static func resetSummary(for date: Date?, relativeTo now: Date) -> String {
        guard let date else { return "Reset time unknown" }
        let delta = date.timeIntervalSince(now)
        let timeStr = clockString(for: date, relativeTo: now)
        if delta <= 30 {
            return "Resets now (\(timeStr))"
        }
        return "Resets in \(durationShort(delta)) · \(timeStr)"
    }

    static func clockString(for date: Date, relativeTo now: Date) -> String {
        let f = DateFormatter()
        f.locale = .autoupdatingCurrent
        if Calendar.current.isDate(date, inSameDayAs: now) {
            f.dateStyle = .none
            f.timeStyle = .short
        } else if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: now),
                  Calendar.current.isDate(date, inSameDayAs: tomorrow) {
            f.dateFormat = "'Tom' h:mm a"
        } else {
            f.dateFormat = "MMM d, h:mm a"
        }
        return f.string(from: date)
    }

    static func durationShort(_ interval: TimeInterval) -> String {
        let totalMinutes = max(1, Int((interval / 60.0).rounded(.up)))
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        if days > 0 { return hours > 0 ? "\(days)d \(hours)h" : "\(days)d" }
        if hours > 0 { return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h" }
        return "\(minutes)m"
    }

    static func relativePast(_ date: Date, relativeTo now: Date) -> String {
        let delta = max(0, now.timeIntervalSince(date))
        if delta < 45 { return "just now" }
        let minutes = Int(delta / 60.0)
        if minutes < 60 { return "\(minutes)m ago" }
        let hours = minutes / 60
        let remMin = minutes % 60
        if hours < 24 { return remMin > 0 ? "\(hours)h \(remMin)m ago" : "\(hours)h ago" }
        return "\(hours / 24)d ago"
    }

    static func relativeFuture(_ date: Date, relativeTo now: Date) -> String {
        let delta = date.timeIntervalSince(now)
        return delta <= 30 ? "<1m" : durationShort(delta)
    }

    static func parseModels(from description: String?) -> [String] {
        guard let description else { return [] }
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "Models within this group:"
        guard let range = trimmed.range(of: prefix, options: [.caseInsensitive, .anchored]) else {
            return []
        }
        return trimmed[range.upperBound...]
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func deduplicateFamilies(from rawModels: [String]) -> [String] {
        let effortSuffixes: Set<String> = [
            "max", "xhigh", "extra", "extra high", "high", "medium", "low", "none", "minimal",
        ]
        var seen = Set<String>()
        var result: [String] = []
        for model in rawModels {
            var base = model
            if base.hasSuffix(")"), let openIdx = base.lastIndex(of: "(") {
                let inside = base[base.index(after: openIdx)..<base.index(before: base.endIndex)]
                    .trimmingCharacters(in: .whitespaces)
                    .lowercased()
                if effortSuffixes.contains(inside) {
                    base = base[..<openIdx].trimmingCharacters(in: .whitespaces)
                }
            }
            let key = base.lowercased()
            if !base.isEmpty && seen.insert(key).inserted {
                result.append(base)
            }
        }
        return result
    }

    static func buildSnapshot(from data: Data, fetchedAt: Date = Date()) throws -> QuotaSnapshot {
        let envelope: AgyUsageEnvelope
        do {
            envelope = try JSONDecoder().decode(AgyUsageEnvelope.self, from: data)
        } catch {
            let preview = String(data: data.prefix(200), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw FetchError.invalidJSON(preview.isEmpty ? error.localizedDescription : preview)
        }

        if let status = envelope.status, status.uppercased() != "SUCCESS" {
            let msg = envelope.error ?? envelope.response ?? "Status: \(status)"
            throw FetchError.cliReportedError(msg.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        guard let rawGroups = envelope.command?.data?.groups else {
            throw FetchError.invalidJSON("Missing command.data.groups in agy output")
        }

        let claudeTokens: Set<String> = ["claude", "anthropic", "opus", "sonnet", "haiku"]
        let openAITokens: Set<String> = ["openai", "gpt", "codex", "o1", "o3", "o4"]

        func containsAnyToken(_ text: String, tokens: Set<String>) -> Bool {
            text.lowercased()
                .split { !$0.isLetter && !$0.isNumber }
                .contains { tokens.contains(String($0)) }
        }

        let groups: [QuotaGroup] = rawGroups.enumerated().map { idx, raw in
            let rawModels = parseModels(from: raw.description)
            let families = deduplicateFamilies(from: rawModels)
            let rawBuckets = raw.buckets ?? []
            let lowerName = raw.name.lowercased()

            let hasClaudeInName = containsAnyToken(raw.name, tokens: claudeTokens)
            let hasOpenAIInName = containsAnyToken(raw.name, tokens: openAITokens)
            let hasClaude = hasClaudeInName
                || rawModels.contains(where: { containsAnyToken($0, tokens: claudeTokens) })
            let hasOpenAI = hasOpenAIInName
                || rawModels.contains(where: { containsAnyToken($0, tokens: openAITokens) })
            let hasThirdPartyName = lowerName.contains("third-party")
                || lowerName.contains("third party")
                || containsAnyToken(raw.name, tokens: ["3p"])
            let has3PBucket = rawBuckets.contains(where: { b in
                guard let id = b.id else { return false }
                return containsAnyToken(id, tokens: ["3p"])
                    || id.localizedCaseInsensitiveContains("third-party")
                    || id.localizedCaseInsensitiveContains("third_party")
            })
            let hasGemini = raw.name.localizedCaseInsensitiveContains("gemini")
                || rawModels.contains(where: { $0.localizedCaseInsensitiveContains("gemini") })

            let fariCategory = (try? FariAppState.classifyQuotaCategory(
                hasGemini: hasGemini,
                hasThirdPartyName: hasThirdPartyName,
                hasClaude: hasClaude,
                hasOpenai: hasOpenAI,
                has3pBucket: has3PBucket
            )) ?? .other
            let category = QuotaCategory(fariCategory: fariCategory)

            let composition: FariAppState.ThirdPartyComposition?
            let displayName: String
            let subtitleBadge: String?

            if category == .thirdParty {
                let comp = (try? FariAppState.thirdPartyComposition(
                    hasClaude: hasClaude,
                    hasOpenai: hasOpenAI
                )) ?? .genericThirdParty
                composition = comp
                let nameIsSpecific = hasClaudeInName || hasOpenAIInName
                let override = (try? FariAppState.thirdPartyDisplayOverride(
                    comp: comp,
                    nameIsSpecific: nameIsSpecific
                )) ?? ""
                let badge = (try? FariAppState.thirdPartySubtitleBadge(
                    comp: comp,
                    nameIsSpecific: nameIsSpecific
                )) ?? ""
                if !override.isEmpty {
                    displayName = override
                    subtitleBadge = raw.name
                } else {
                    displayName = raw.name
                    subtitleBadge = badge.isEmpty ? nil : badge
                }
            } else {
                composition = nil
                displayName = raw.name
                subtitleBadge = nil
            }

            let buckets: [QuotaBucket] = rawBuckets.enumerated().map { bIdx, b in
                let clamped = min(1.0, max(0.0, b.remainingFraction ?? 0.0))
                return QuotaBucket(
                    id: b.id ?? "\(raw.name)-\(bIdx)",
                    name: b.name ?? "Limit Remaining",
                    description: b.description,
                    window: b.window,
                    remainingFraction: clamped,
                    resetTime: parseISO8601(b.resetTime)
                )
            }

            return QuotaGroup(
                id: "\(idx)-\(raw.name)",
                rawName: raw.name,
                displayName: displayName,
                subtitleBadge: subtitleBadge,
                rawDescription: raw.description,
                rawModels: rawModels,
                modelFamilies: families,
                category: category,
                thirdPartyComposition: composition,
                buckets: buckets
            )
        }

        return QuotaSnapshot(fetchedAt: fetchedAt, groups: groups)
    }

    static func plainTextSummary(for snapshot: QuotaSnapshot, now: Date = Date(), useClockTime: Bool = false) -> String {
        let updated = useClockTime
            ? clockString(for: snapshot.fetchedAt, relativeTo: now)
            : relativePast(snapshot.fetchedAt, relativeTo: now)
        var lines = ["Antigravity Quotas (updated \(updated))"]
        for group in snapshot.orderedGroups {
            let label = group.subtitleBadge.map { "\(group.displayName) [\($0)]" } ?? group.displayName
            let pct = group.hasTraceRemaining ? "0% (<1%)" : "\(group.roundedPercent)%"
            let reset = resetSummary(for: group.primaryBucket?.resetTime, relativeTo: now)
            lines.append("- \(label): \(pct) remaining (\(reset))")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Quota Fetching (`agy usage --json`)

enum FetchError: LocalizedError, Sendable {
    case binaryNotFound
    case launchFailed(String)
    case timedOut
    case nonZeroExit(Int32, String)
    case cliReportedError(String)
    case invalidJSON(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "Could not find `agy` in ~/.local/bin or PATH."
        case .launchFailed(let msg):
            return "Failed to launch `agy`: \(msg)"
        case .timedOut:
            return "`agy usage` timed out after 60s."
        case .nonZeroExit(let code, let detail):
            return detail.isEmpty
                ? "`agy usage` exited with status \(code)."
                : "`agy usage` failed (\(code)): \(detail)"
        case .cliReportedError(let msg):
            return msg
        case .invalidJSON(let detail):
            return "Unexpected `agy` output: \(detail)"
        case .cancelled:
            return "Refresh cancelled."
        }
    }
}

private final class ProcessIOState: @unchecked Sendable {
    private let lock = NSLock()
    private var stdout = Data()
    private var stderr = Data()
    private var finished = false
    private var didTimeout = false
    private let continuation: CheckedContinuation<Data, Error>

    init(continuation: CheckedContinuation<Data, Error>) {
        self.continuation = continuation
    }

    func appendStdout(_ chunk: Data) {
        lock.lock()
        stdout.append(chunk)
        lock.unlock()
    }

    func appendStderr(_ chunk: Data) {
        lock.lock()
        stderr.append(chunk)
        lock.unlock()
    }

    func markTimedOutIfPending() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if finished { return false }
        didTimeout = true
        return true
    }

    func drain(extraOut: Data, extraErr: Data) -> (stdout: Data, stderr: Data, timedOut: Bool) {
        lock.lock()
        defer { lock.unlock() }
        stdout.append(extraOut)
        stderr.append(extraErr)
        return (stdout, stderr, didTimeout)
    }

    func finish(_ result: Result<Data, Error>) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        lock.unlock()
        continuation.resume(with: result)
    }
}

final class AgyQuotaFetcher: @unchecked Sendable {
    private let lock = NSLock()
    private var activeProcess: Process?
    private let timeoutSeconds: TimeInterval = 60

    static func resolveAgyPath() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidates = [
            "\(home)/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
            "/usr/bin/agy",
        ]
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for dir in envPath.split(separator: ":") {
                let candidate = "\(dir)/agy"
                if !candidates.contains(candidate) {
                    candidates.append(candidate)
                }
            }
        }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func cancelActive() {
        lock.lock()
        let proc = activeProcess
        lock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }

    func fetch() async throws -> QuotaSnapshot {
        guard let agyPath = Self.resolveAgyPath() else {
            throw FetchError.binaryNotFound
        }

        let data: Data = try await withCheckedThrowingContinuation { continuation in
            let state = ProcessIOState(continuation: continuation)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: agyPath)
            process.arguments = ["usage", "--json"]
            process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser

            let home = FileManager.default.homeDirectoryForCurrentUser.path
            var env = ProcessInfo.processInfo.environment
            env["HOME"] = env["HOME"] ?? home
            let basePath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
            env["PATH"] = (["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", basePath])
                .joined(separator: ":")
            env["NO_COLOR"] = "1"
            process.environment = env

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    state.appendStdout(chunk)
                }
            }

            stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                } else {
                    state.appendStderr(chunk)
                }
            }

            let timeoutWork = DispatchWorkItem { [weak self] in
                guard state.markTimedOutIfPending() else { return }
                if process.isRunning {
                    let pid = process.processIdentifier
                    process.terminate()
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) {
                        if process.isRunning {
                            kill(pid, SIGKILL)
                        }
                    }
                }
                self?.clearActive(process)
                state.finish(.failure(FetchError.timedOut))
            }

            process.terminationHandler = { [weak self] proc in
                timeoutWork.cancel()
                self?.clearActive(proc)

                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                let extraOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                let extraErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                let drained = state.drain(extraOut: extraOut, extraErr: extraErr)

                if drained.timedOut {
                    state.finish(.failure(FetchError.timedOut))
                    return
                }
                if proc.terminationStatus != 0 {
                    if proc.terminationReason == .uncaughtSignal {
                        state.finish(.failure(FetchError.cancelled))
                        return
                    }
                    let errText = String(data: drained.stderr, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let outText = String(data: drained.stdout, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let detail = errText.isEmpty ? outText : errText
                    let clipped = detail.count > 240 ? String(detail.prefix(240)) + "…" : detail
                    state.finish(.failure(FetchError.nonZeroExit(proc.terminationStatus, clipped)))
                    return
                }
                state.finish(.success(drained.stdout))
            }

            do {
                self.setActive(process)
                try process.run()
                DispatchQueue.global(qos: .utility).asyncAfter(
                    deadline: .now() + self.timeoutSeconds,
                    execute: timeoutWork
                )
            } catch {
                timeoutWork.cancel()
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                self.clearActive(process)
                state.finish(.failure(FetchError.launchFailed(error.localizedDescription)))
            }
        }

        return try QuotaFormatters.buildSnapshot(from: data, fetchedAt: Date())
    }

    private func setActive(_ process: Process) {
        lock.lock()
        activeProcess = process
        lock.unlock()
    }

    private func clearActive(_ process: Process) {
        lock.lock()
        if activeProcess === process {
            activeProcess = nil
        }
        lock.unlock()
    }
}

// MARK: - Launch at Login Helper

enum LaunchAgentManager {
    static let label = "fyi.nectere.bar"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) throws {
        let fm = FileManager.default
        if enabled {
            try fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let appPath = Bundle.main.bundleURL.path
            let dict: [String: Any] = [
                "Label": label,
                "ProgramArguments": ["/usr/bin/open", "-g", "-a", appPath],
                "RunAtLoad": true,
                "KeepAlive": false,
                "LimitLoadToSessionType": "Aqua",
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
            try data.write(to: plistURL, options: .atomic)
        } else {
            if fm.fileExists(atPath: plistURL.path) {
                try fm.removeItem(at: plistURL)
            }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            proc.arguments = ["bootout", "gui/\(getuid())/\(label)"]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
        }
    }
}

// MARK: - Snapshot Cache

enum SnapshotCache {
    static var cacheURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/NectereBar/snapshot.json")
    }

    static func load() -> QuotaSnapshot? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(QuotaSnapshot.self, from: data)
    }

    static func save(_ snapshot: QuotaSnapshot) {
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

// MARK: - Observable Store

@MainActor
final class QuotaStore: ObservableObject {
    private enum DefaultsKey {
        static let menuBarStyle = "menuBarStyle"
        static let refreshInterval = "refreshInterval"
    }

    @Published var snapshot: QuotaSnapshot?
    @Published var isRefreshing = false
    @Published var lastError: String?
    @Published var nextRefreshAt: Date?
    @Published var expandedGroupIDs: Set<String> = []
    @Published var copiedFeedback = false
    @Published var menuBarStyle: MenuBarStyle {
        didSet {
            UserDefaults.standard.set(menuBarStyle.rawValue, forKey: DefaultsKey.menuBarStyle)
            onStatusChanged?()
        }
    }
    @Published var refreshInterval: RefreshInterval {
        didSet {
            UserDefaults.standard.set(refreshInterval.rawValue, forKey: DefaultsKey.refreshInterval)
            scheduleTimer()
            onStatusChanged?()
        }
    }
    @Published var launchAtLogin: Bool

    var onStatusChanged: (() -> Void)?

    private let fetcher = AgyQuotaFetcher()
    private var timer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var refreshTask: Task<Void, Never>?
    private var copiedTask: Task<Void, Never>?

    init() {
        let savedStyle = UserDefaults.standard.string(forKey: DefaultsKey.menuBarStyle)
            .flatMap(MenuBarStyle.init(persistedRawValue:)) ?? .proAndThirdParty
        let savedInterval = RefreshInterval(rawValue: UserDefaults.standard.integer(forKey: DefaultsKey.refreshInterval))
            ?? .fiveMin

        self.menuBarStyle = savedStyle
        self.refreshInterval = savedInterval
        self.launchAtLogin = LaunchAgentManager.isEnabled
        self.snapshot = SnapshotCache.load()
    }

    func start() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleWake()
            }
        }
        scheduleTimer()
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        refreshTask?.cancel()
        refreshTask = nil
        copiedTask?.cancel()
        copiedTask = nil
        fetcher.cancelActive()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        onStatusChanged?()

        refreshTask = Task { [weak self] in
            guard let self else { return }
            do {
                let fresh = try await self.fetcher.fetch()
                self.snapshot = fresh
                self.lastError = nil
                SnapshotCache.save(fresh)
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

    func toggleExpanded(_ groupID: String) {
        if expandedGroupIDs.contains(groupID) {
            expandedGroupIDs.remove(groupID)
        } else {
            expandedGroupIDs.insert(groupID)
        }
    }

    func toggleLaunchAtLogin() {
        do {
            try LaunchAgentManager.setEnabled(!launchAtLogin)
            launchAtLogin = LaunchAgentManager.isEnabled
            if lastError?.hasPrefix("Launch at Login") == true {
                lastError = nil
            }
        } catch {
            lastError = "Launch at Login failed: \(error.localizedDescription)"
        }
        onStatusChanged?()
    }

    func copySummary(showFeedback: Bool = false) {
        guard let snapshot else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(QuotaFormatters.plainTextSummary(for: snapshot), forType: .string)
        if showFeedback {
            copiedTask?.cancel()
            copiedFeedback = true
            copiedTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled else { return }
                self?.copiedFeedback = false
            }
        }
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let interval = refreshInterval.seconds
        nextRefreshAt = Date().addingTimeInterval(interval)
        let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refresh()
            }
        }
        t.tolerance = min(15.0, interval * 0.1)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func handleWake() {
        let now = Date()
        let isDue = snapshot.map { now.timeIntervalSince($0.fetchedAt) >= refreshInterval.seconds } ?? true
        if isDue {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.refresh()
            }
        } else {
            scheduleTimer()
        }
    }
}
