import Foundation

public enum NectereError: LocalizedError, Sendable {
    case runtimeNotFound
    case invalidURL
    case httpError(Int, String)
    case mcpError(String)
    case decodingError(String)
    case transportError(String)

    public var errorDescription: String? {
        switch self {
        case .runtimeNotFound:
            return "No running Nectere daemon found (runtime.json missing or stale)."
        case .invalidURL:
            return "Invalid local Nectere API URL."
        case .httpError(let code, let detail):
            return detail.isEmpty
                ? "Nectere API returned HTTP \(code)."
                : "Nectere API HTTP \(code): \(detail)"
        case .mcpError(let detail):
            return "Nectere tool error: \(detail)"
        case .decodingError(let detail):
            return "Failed to decode Nectere response: \(detail)"
        case .transportError(let detail):
            return "Could not reach local Nectere daemon: \(detail)"
        }
    }
}

private struct MCPCallRequest: Encodable {
    let name: String
    let arguments: [String: AnyCodableValue]
}

private struct MCPTextContent: Decodable {
    let type: String?
    let text: String?
}

private struct MCPCallResponse<Payload: Decodable>: Decodable {
    let isError: Bool?
    let content: [MCPTextContent]?
    let structuredContent: Payload?
}

private struct ComlinkReconnectResponse: Decodable {
    let triggered: Bool?
}

private struct PruneWorktreesRequest: Encodable {
    let dryRun: Bool
    let force: Bool

    enum CodingKeys: String, CodingKey {
        case dryRun = "dry_run"
        case force
    }
}

private struct ExperimentSetPctRequest: Encodable {
    let treatmentPct: Int
    let actor: String
    let reason: String

    enum CodingKeys: String, CodingKey {
        case treatmentPct = "treatment_pct"
        case actor, reason
    }
}

private struct ExperimentSetStateRequest: Encodable {
    let state: String
    let actor: String
    let reason: String
}

private struct ExperimentEpochBumpRequest: Encodable {
    let reason: String
    let runtimeVersion: String?
    let gitSHA: String?
    let actor: String

    enum CodingKeys: String, CodingKey {
        case reason, actor
        case runtimeVersion = "runtime_version"
        case gitSHA = "git_sha"
    }
}

private struct ExperimentMutationResponse: Decodable {
    let experiment: ExperimentSpec
}

private struct EpochBumpResponse: Decodable {
    let epoch: RuntimeEpoch
}

public enum AnyCodableValue: Encodable, Sendable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([AnyCodableValue])
    case object([String: AnyCodableValue])

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .bool(let v): try container.encode(v)
        case .int(let v): try container.encode(v)
        case .double(let v): try container.encode(v)
        case .string(let v): try container.encode(v)
        case .array(let v): try container.encode(v)
        case .object(let v): try container.encode(v)
        }
    }
}

/// Async client for the local Nectere daemon HTTP API (`127.0.0.1`).
/// Strictly local: never spawns SSH or triggers FIDO2/auth prompts.
public final class NectereClient: Sendable {
    private let session: URLSession

    public init(timeoutSeconds: TimeInterval = 5.0) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeoutSeconds
        config.timeoutIntervalForResource = timeoutSeconds
        // Bypass system/corporate proxies for loopback requests.
        config.connectionProxyDictionary = [:]
        self.session = URLSession(configuration: config)
    }

    public func fetchHealth(runtime: NectereRuntime) async throws -> NectereHealth {
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        var req = URLRequest(url: base.appendingPathComponent("api/health"))
        req.httpMethod = "GET"
        applyAuth(&req, runtime: runtime)
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(NectereHealth.self, from: data)
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    public func fetchPrefs(runtime: NectereRuntime) async throws -> NecterePrefs {
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        var req = URLRequest(url: base.appendingPathComponent("api/prefs"))
        req.httpMethod = "GET"
        applyAuth(&req, runtime: runtime)
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(NecterePrefs.self, from: data)
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    /// Updates `mesh_placement_policy` on the local daemon (`POST /api/prefs`),
    /// preserving all other UI preferences.
    @discardableResult
    public func setPlacementPolicy(
        _ policy: MeshPlacementPolicy,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) async throws -> NecterePrefs {
        guard let runtime = NectereRuntimeDiscovery.discoverLive(home: home, config: config) else {
            throw NectereError.runtimeNotFound
        }
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        var req = URLRequest(url: base.appendingPathComponent("api/prefs"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyAuth(&req, runtime: runtime)
        req.httpBody = try JSONEncoder().encode(["mesh_placement_policy": policy.rawValue])
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(NecterePrefs.self, from: data)
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    /// Nudges the local daemon to immediately retry the Comlink bridge (`POST /api/comlink/reconnect`),
    /// bypassing reconnect backoff. Strictly local; never spawns SSH or triggers FIDO2 prompts.
    @discardableResult
    public func triggerComlinkReconnect(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) async throws -> Bool {
        guard let runtime = NectereRuntimeDiscovery.discoverLive(home: home, config: config) else {
            throw NectereError.runtimeNotFound
        }
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        var req = URLRequest(url: base.appendingPathComponent("api/comlink/reconnect"))
        req.httpMethod = "POST"
        applyAuth(&req, runtime: runtime)
        let data = try await perform(req)
        let decoded = try? JSONDecoder().decode(ComlinkReconnectResponse.self, from: data)
        return decoded?.triggered ?? true
    }

    public func callMCPTool<T: Decodable>(
        runtime: NectereRuntime,
        name: String,
        arguments: [String: AnyCodableValue] = [:],
        as type: T.Type = T.self
    ) async throws -> T {
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        var req = URLRequest(url: base.appendingPathComponent("api/mcp/call"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyAuth(&req, runtime: runtime)
        req.httpBody = try JSONEncoder().encode(MCPCallRequest(name: name, arguments: arguments))

        let data = try await perform(req)
        let envelope: MCPCallResponse<T>
        do {
            envelope = try JSONDecoder().decode(MCPCallResponse<T>.self, from: data)
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }

        if envelope.isError == true {
            let msg = envelope.content?.compactMap(\.text).joined(separator: " ") ?? "Unknown MCP error"
            throw NectereError.mcpError(msg.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard let payload = envelope.structuredContent else {
            let msg = envelope.content?.compactMap(\.text).joined(separator: " ") ?? "Missing structuredContent"
            throw NectereError.decodingError(msg.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return payload
    }

    public func fetchFederationPeers(
        runtime: NectereRuntime,
        includeOffline: Bool = true
    ) async throws -> FederationPeersSnapshot {
        try await callMCPTool(
            runtime: runtime,
            name: "nex_federation_peers",
            arguments: ["include_offline": .bool(includeOffline)],
            as: FederationPeersSnapshot.self
        )
    }

    public func fetchMeshSnapshot(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        includeOffline: Bool = true,
        config: NectereBarConfig = .load()
    ) async throws -> MeshSnapshot {
        guard let runtime = NectereRuntimeDiscovery.discoverLive(home: home, config: config) else {
            throw NectereError.runtimeNotFound
        }

        async let healthTask: NectereHealth? = try? fetchHealth(runtime: runtime)
        async let prefsTask: NecterePrefs? = try? fetchPrefs(runtime: runtime)
        async let peersTask = fetchFederationPeers(runtime: runtime, includeOffline: includeOffline)

        let federation = try await peersTask
        let health = await healthTask
        let prefs = await prefsTask
        let watchdog = WatchdogStatus.load(home: home, config: config)

        return MeshSnapshot(
            fetchedAt: Date(),
            runtimePID: runtime.pid,
            runtimePort: runtime.port,
            runtimeStartedAt: NectereFormatters.parseISO8601(runtime.startedAt),
            placementPolicy: prefs?.effectivePlacementPolicy,
            health: health,
            federation: federation,
            watchdog: watchdog
        )
    }

    // MARK: - System Hygiene (`GET /api/debug/memory`, `GET/POST /api/worktrees`)

    public func fetchDebugMemory(runtime: NectereRuntime) async throws -> RuntimeMemorySnapshot {
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        var req = URLRequest(url: base.appendingPathComponent("api/debug/memory"))
        req.httpMethod = "GET"
        applyAuth(&req, runtime: runtime)
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(RuntimeMemorySnapshot.self, from: data)
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    public func fetchWorktrees(runtime: NectereRuntime) async throws -> WorktreesSnapshot {
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        var req = URLRequest(url: base.appendingPathComponent("api/worktrees"))
        req.httpMethod = "GET"
        applyAuth(&req, runtime: runtime)
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(WorktreesSnapshot.self, from: data)
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    public func fetchSystemHygieneSnapshot(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) async throws -> SystemHygieneSnapshot {
        guard let runtime = NectereRuntimeDiscovery.discoverLive(home: home, config: config) else {
            throw NectereError.runtimeNotFound
        }
        async let memTask: RuntimeMemorySnapshot? = try? fetchDebugMemory(runtime: runtime)
        async let wtTask: WorktreesSnapshot? = try? fetchWorktrees(runtime: runtime)
        let mem = await memTask
        let wt = await wtTask
        let disk = LocalDiskInspector.inspect(at: home)
        if mem == nil && wt == nil && disk == nil {
            throw NectereError.transportError("Could not load daemon memory or worktrees.")
        }
        return SystemHygieneSnapshot(fetchedAt: Date(), memory: mem, worktrees: wt, localDisk: disk)
    }

    public func pruneWorktrees(
        dryRun: Bool = false,
        force: Bool = false,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) async throws -> WorktreePruneResult {
        guard let runtime = NectereRuntimeDiscovery.discoverLive(home: home, config: config) else {
            throw NectereError.runtimeNotFound
        }
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        var req = URLRequest(url: base.appendingPathComponent("api/worktrees/prune"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyAuth(&req, runtime: runtime)
        req.httpBody = try JSONEncoder().encode(PruneWorktreesRequest(dryRun: dryRun, force: force))
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(WorktreePruneResult.self, from: data)
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    // MARK: - Experiments, JEV & Graph Telemetry

    public func fetchExperiments(runtime: NectereRuntime) async throws -> ExperimentsListResponse {
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        var req = URLRequest(url: base.appendingPathComponent("api/telemetry/experiments"))
        req.httpMethod = "GET"
        applyAuth(&req, runtime: runtime)
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(ExperimentsListResponse.self, from: data)
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    public func fetchJevReport(runtime: NectereRuntime) async throws -> JevReportResponse {
        guard let base = runtime.baseURL,
              var comps = URLComponents(url: base.appendingPathComponent("api/telemetry/jev"), resolvingAgainstBaseURL: false) else {
            throw NectereError.invalidURL
        }
        comps.queryItems = [URLQueryItem(name: "disagreements", value: "0")]
        guard let url = comps.url else { throw NectereError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        applyAuth(&req, runtime: runtime)
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(JevReportResponse.self, from: data)
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    public func fetchGraphTelemetry(runtime: NectereRuntime) async throws -> GraphTelemetrySummary {
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        var req = URLRequest(url: base.appendingPathComponent("api/telemetry/graphs"))
        req.httpMethod = "GET"
        applyAuth(&req, runtime: runtime)
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(GraphTelemetrySummary.self, from: data)
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    public func fetchExperimentsSnapshot(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) async throws -> ExperimentsSnapshot {
        guard let runtime = NectereRuntimeDiscovery.discoverLive(home: home, config: config) else {
            throw NectereError.runtimeNotFound
        }
        async let expTask: ExperimentsListResponse? = try? fetchExperiments(runtime: runtime)
        async let jevTask: JevReportResponse? = try? fetchJevReport(runtime: runtime)
        async let graphsTask: GraphTelemetrySummary? = try? fetchGraphTelemetry(runtime: runtime)
        let exp = await expTask
        let jev = await jevTask
        let graphs = await graphsTask
        if exp == nil && jev == nil && graphs == nil {
            throw NectereError.transportError("Could not load experiment or JEV telemetry.")
        }
        return ExperimentsSnapshot(
            fetchedAt: Date(),
            experiments: exp?.experiments ?? [],
            currentEpoch: exp?.currentEpoch,
            jev: jev,
            graphs: graphs
        )
    }

    @discardableResult
    public func setExperimentPercentage(
        id: String,
        treatmentPct: Int,
        reason: String = "NectereBar UI adjustment",
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) async throws -> ExperimentSpec {
        guard let runtime = NectereRuntimeDiscovery.discoverLive(home: home, config: config) else {
            throw NectereError.runtimeNotFound
        }
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        let url = base
            .appendingPathComponent("api")
            .appendingPathComponent("telemetry")
            .appendingPathComponent("experiments")
            .appendingPathComponent(id)
            .appendingPathComponent("pct")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyAuth(&req, runtime: runtime)
        let clamped = min(100, max(0, treatmentPct))
        req.httpBody = try JSONEncoder().encode(
            ExperimentSetPctRequest(treatmentPct: clamped, actor: "nectere-bar", reason: reason)
        )
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(ExperimentMutationResponse.self, from: data).experiment
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    @discardableResult
    public func setExperimentState(
        id: String,
        state: String,
        reason: String = "NectereBar UI toggle",
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) async throws -> ExperimentSpec {
        guard let runtime = NectereRuntimeDiscovery.discoverLive(home: home, config: config) else {
            throw NectereError.runtimeNotFound
        }
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        let url = base
            .appendingPathComponent("api")
            .appendingPathComponent("telemetry")
            .appendingPathComponent("experiments")
            .appendingPathComponent(id)
            .appendingPathComponent("state")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyAuth(&req, runtime: runtime)
        req.httpBody = try JSONEncoder().encode(
            ExperimentSetStateRequest(state: state, actor: "nectere-bar", reason: reason)
        )
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(ExperimentMutationResponse.self, from: data).experiment
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    @discardableResult
    public func bumpRuntimeEpoch(
        reason: String,
        runtimeVersion: String? = nil,
        gitSHA: String? = nil,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) async throws -> RuntimeEpoch {
        guard let runtime = NectereRuntimeDiscovery.discoverLive(home: home, config: config) else {
            throw NectereError.runtimeNotFound
        }
        guard let base = runtime.baseURL else { throw NectereError.invalidURL }
        var req = URLRequest(url: base.appendingPathComponent("api/telemetry/experiments/epochs/bump"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyAuth(&req, runtime: runtime)
        req.httpBody = try JSONEncoder().encode(
            ExperimentEpochBumpRequest(
                reason: reason.trimmingCharacters(in: .whitespacesAndNewlines),
                runtimeVersion: runtimeVersion,
                gitSHA: gitSHA,
                actor: "nectere-bar"
            )
        )
        let data = try await perform(req)
        do {
            return try JSONDecoder().decode(EpochBumpResponse.self, from: data).epoch
        } catch {
            throw NectereError.decodingError(error.localizedDescription)
        }
    }

    private func applyAuth(_ request: inout URLRequest, runtime: NectereRuntime) {
        if !runtime.token.isEmpty {
            request.setValue("Bearer \(runtime.token)", forHTTPHeaderField: "Authorization")
        }
    }

    private func perform(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw NectereError.transportError(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw NectereError.transportError("Non-HTTP response")
        }
        guard (200...299).contains(http.statusCode) else {
            let preview = String(data: data.prefix(200), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw NectereError.httpError(http.statusCode, preview)
        }
        return data
    }
}
