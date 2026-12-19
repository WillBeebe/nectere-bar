import Foundation

/// Coordinator-wide mesh placement policy persisted via `POST /api/prefs`.
public enum MeshPlacementPolicy: String, Codable, Sendable, CaseIterable, Identifiable {
    case autoResource = "auto_resource"
    case preferMesh = "prefer_mesh"
    case localOnly = "local_only"
    case meshOnly = "mesh_only"

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .autoResource: return "Auto"
        case .preferMesh: return "Mesh"
        case .localOnly: return "Local"
        case .meshOnly: return "Mesh Only"
        }
    }

    public var label: String {
        switch self {
        case .autoResource: return "Auto (Resource)"
        case .preferMesh: return "Prefer Mesh"
        case .localOnly: return "Local Only"
        case .meshOnly: return "Mesh Only"
        }
    }

    public var detail: String {
        switch self {
        case .autoResource: return "Keep light work local when idle; offload heavy or busy loads."
        case .preferMesh: return "Prefer eligible remote peers; fall back to local if unavailable."
        case .localOnly: return "Run all new workers locally on this machine."
        case .meshOnly: return "Require an eligible remote peer (fail closed if none)."
        }
    }

    public static func normalized(_ raw: String?) -> MeshPlacementPolicy {
        guard let raw else { return .autoResource }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return MeshPlacementPolicy(rawValue: trimmed) ?? .autoResource
    }
}

/// Subset of `GET/POST /api/prefs` relevant to scheduling.
public struct NecterePrefs: Codable, Sendable, Equatable {
    public let meshPlacementPolicy: String?

    public enum CodingKeys: String, CodingKey {
        case meshPlacementPolicy = "mesh_placement_policy"
    }

    public var effectivePlacementPolicy: MeshPlacementPolicy {
        MeshPlacementPolicy.normalized(meshPlacementPolicy)
    }
}

/// Per-node operator scheduling override stored in `NECTERE_NODE_LABELS_FILE`.
public enum NodeSchedulingMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case schedulable
    case deprioritized
    case drained

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .schedulable: return "Normal"
        case .deprioritized: return "Avoid"
        case .drained: return "Drain"
        }
    }

    public var taintString: String? {
        switch self {
        case .schedulable: return nil
        case .deprioritized: return NodeLabelsStore.avoidTaint
        case .drained: return NodeLabelsStore.drainTaint
        }
    }
}

public struct NodeLabelOverride: Codable, Sendable, Equatable {
    public var labels: [String: String]?
    public var taints: [String]?

    public init(labels: [String: String]? = nil, taints: [String]? = nil) {
        self.labels = labels
        self.taints = taints
    }
}

public struct NodeLabelsDocument: Codable, Sendable, Equatable {
    public static let currentVersion = "nectere/node-labels/v1"

    public var version: String
    public var nodes: [String: NodeLabelOverride]

    public init(version: String = currentVersion, nodes: [String: NodeLabelOverride] = [:]) {
        self.version = version
        self.nodes = nodes
    }
}

public struct NodeLabelsConfigStatus: Sendable, Equatable {
    public let fileURL: URL
    public let configuredInEnvScript: Bool
    public let envScriptURL: URL
    public let needsDaemonRestart: Bool
    public let modes: [String: NodeSchedulingMode]
}

/// Reads and atomically updates `nectere/node-labels/v1` while preserving
/// any existing custom labels and unrelated taints.
/// Note: `NECTERE_NODE_LABELS_FILE` is coordinator-local (hot-reloaded ~5s).
public enum NodeLabelsStore {
    public static let drainTaint = "maintenance=drain:NoSchedule"
    public static let avoidTaint = "maintenance=drain:PreferNoSchedule"
    public static let managedTaintPrefix = "maintenance=drain:"

    public static func defaultFileURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        home.appendingPathComponent(".gemini/antigravity/plugin_data/nectere/node-labels.json")
    }

    public static func defaultEnvScriptURL(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) -> URL {
        config.resolvedLocalPluginURL(home: home)
            .appendingPathComponent("sidecars/dag_runner/dag-runner-env.sh")
    }

    public static func configuredFileURL(
        envScriptURL: URL = defaultEnvScriptURL(),
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        guard let content = try? String(contentsOf: envScriptURL, encoding: .utf8) else {
            return nil
        }
        for line in content.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.hasPrefix("#") else { continue }
            var body = trimmed
            if body.hasPrefix("export ") {
                body = String(body.dropFirst("export ".count)).trimmingCharacters(in: .whitespaces)
            }
            guard body.hasPrefix("NECTERE_NODE_LABELS_FILE=") else { continue }
            var value = String(body.dropFirst("NECTERE_NODE_LABELS_FILE=".count))
                .trimmingCharacters(in: .whitespaces)
            if (value.hasPrefix("\"") && value.hasSuffix("\"")) || (value.hasPrefix("'") && value.hasSuffix("'")) {
                value = String(value.dropFirst().dropLast())
            }
            if value.hasPrefix("$HOME/") {
                value = home.path + String(value.dropFirst("$HOME".count))
            } else if value.hasPrefix("~/") {
                value = home.path + String(value.dropFirst(1))
            }
            if !value.isEmpty {
                return URL(fileURLWithPath: value)
            }
        }
        return nil
    }

    public static func loadDocument(from url: URL) -> NodeLabelsDocument {
        guard let data = try? Data(contentsOf: url),
              let doc = try? JSONDecoder().decode(NodeLabelsDocument.self, from: data),
              doc.version == NodeLabelsDocument.currentVersion else {
            return NodeLabelsDocument()
        }
        return doc
    }

    public static func mode(for taints: [String]?) -> NodeSchedulingMode {
        guard let taints else { return .schedulable }
        if taints.contains(drainTaint) { return .drained }
        if taints.contains(avoidTaint) { return .deprioritized }
        return .schedulable
    }

    public static func loadStatus(
        runtimeStartedAt: Date? = nil,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) -> NodeLabelsConfigStatus {
        let envURL = defaultEnvScriptURL(home: home, config: config)
        let configuredURL = configuredFileURL(envScriptURL: envURL, home: home)
        let fileURL = configuredURL ?? defaultFileURL(home: home)
        let doc = loadDocument(from: fileURL)

        var modes: [String: NodeSchedulingMode] = [:]
        for (node, ov) in doc.nodes {
            let m = mode(for: ov.taints)
            if m != .schedulable {
                modes[node] = m
            }
        }

        var needsRestart = false
        if configuredURL != nil, let started = runtimeStartedAt,
           let attrs = try? FileManager.default.attributesOfItem(atPath: envURL.path),
           let mtime = attrs[.modificationDate] as? Date,
           mtime > started {
            needsRestart = true
        }

        return NodeLabelsConfigStatus(
            fileURL: fileURL,
            configuredInEnvScript: configuredURL != nil,
            envScriptURL: envURL,
            needsDaemonRestart: needsRestart,
            modes: modes
        )
    }

    /// Updates a node's maintenance taint in `url`, keeping all other labels and taints intact.
    @discardableResult
    public static func setMode(
        _ newMode: NodeSchedulingMode,
        forNode nodeKey: String,
        peerNumber: String? = nil,
        at url: URL
    ) throws -> NodeLabelsDocument {
        let trimmed = nodeKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NectereError.decodingError("Node key cannot be empty.")
        }

        var doc = loadDocument(from: url)
        doc.version = NodeLabelsDocument.currentVersion

        // Reuse existing entry keyed by host label or full peer number.
        let activeKey: String
        if doc.nodes[trimmed] != nil {
            activeKey = trimmed
        } else if let peerNumber, !peerNumber.isEmpty, doc.nodes[peerNumber] != nil {
            activeKey = peerNumber
        } else {
            activeKey = trimmed
        }

        var override = doc.nodes[activeKey] ?? NodeLabelOverride()
        var preservedTaints = (override.taints ?? []).filter { !$0.hasPrefix(managedTaintPrefix) }
        if let taint = newMode.taintString {
            preservedTaints.append(taint)
        }
        override.taints = preservedTaints.isEmpty ? nil : preservedTaints

        let hasLabels = !(override.labels ?? [:]).isEmpty
        let hasTaints = !(override.taints ?? []).isEmpty
        if hasLabels || hasTaints {
            doc.nodes[activeKey] = override
        } else {
            doc.nodes.removeValue(forKey: activeKey)
        }

        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        var data = try encoder.encode(doc)
        data.append(0x0A)
        try data.write(to: url, options: .atomic)
        return doc
    }
}
