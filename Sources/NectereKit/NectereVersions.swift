import Darwin
import Foundation

public enum VersionSource: String, Codable, Sendable, Equatable {
    case comlink
    case localBinary
    case sshMux
    case profileOnly
    case unavailable

    public var label: String {
        switch self {
        case .comlink: return "Comlink"
        case .localBinary: return "local binary"
        case .sshMux: return "SSH mux"
        case .profileOnly: return "profile"
        case .unavailable: return "unavailable"
        }
    }
}

public enum VersionDrift: Sendable, Equatable {
    case current(target: String, isUpstream: Bool)
    case updateAvailable(target: String, isUpstream: Bool)
    case unknown

    public var isUpdateAvailable: Bool {
        if case .updateAvailable = self { return true }
        return false
    }

    public var isCurrent: Bool {
        if case .current = self { return true }
        return false
    }
}

public struct NodeVersionInfo: Codable, Sendable, Equatable {
    public let runtimeVersion: String?
    public let gitSHA: String?
    public let gitDirty: Bool
    public let buildTime: Date?
    public let nexumVersion: String?
    public let protoVersion: Int?
    public let source: VersionSource
    public let hasLiveMux: Bool?
    public let checkedAt: Date

    public init(
        runtimeVersion: String? = nil,
        gitSHA: String? = nil,
        gitDirty: Bool = false,
        buildTime: Date? = nil,
        nexumVersion: String? = nil,
        protoVersion: Int? = nil,
        source: VersionSource,
        hasLiveMux: Bool? = nil,
        checkedAt: Date = Date()
    ) {
        self.runtimeVersion = runtimeVersion
        self.gitSHA = gitSHA
        self.gitDirty = gitDirty
        self.buildTime = buildTime
        self.nexumVersion = nexumVersion
        self.protoVersion = protoVersion
        self.source = source
        self.hasLiveMux = hasLiveMux
        self.checkedAt = checkedAt
    }

    public var shortSHA: String? {
        guard let sha = gitSHA?.trimmingCharacters(in: .whitespacesAndNewlines), !sha.isEmpty else {
            return nil
        }
        return String(sha.prefix(8))
    }

    public var hasBuildVersion: Bool {
        !(runtimeVersion ?? "").isEmpty || shortSHA != nil
    }

    public var displayLabel: String? {
        let ver = runtimeVersion?.trimmingCharacters(in: .whitespacesAndNewlines)
        let sha = shortSHA
        let dirtySuffix = gitDirty ? "*" : ""
        switch (ver?.isEmpty == false ? ver : nil, sha) {
        case (let v?, let s?):
            return "\(v) · \(s)\(dirtySuffix)"
        case (let v?, nil):
            return "\(v)\(dirtySuffix)"
        case (nil, let s?):
            return "\(s)\(dirtySuffix)"
        case (nil, nil):
            return nil
        }
    }

    public func drift(against targetSHA: String?, isUpstream: Bool) -> VersionDrift {
        guard let target = targetSHA?.trimmingCharacters(in: .whitespacesAndNewlines),
              !target.isEmpty,
              let mine = shortSHA else {
            return .unknown
        }
        let targetShort = String(target.prefix(8))
        if mine.caseInsensitiveCompare(targetShort) == .orderedSame {
            return .current(target: targetShort, isUpstream: isUpstream)
        }
        return .updateAvailable(target: targetShort, isUpstream: isUpstream)
    }
}

public enum NodeUpdatePhase: Sendable, Equatable {
    case idle
    case confirmingBusy(activeWorkers: Int)
    case running(startedAt: Date, statusLine: String, logURL: URL)
    case launchedInTerminal(launchedAt: Date)
    case succeeded(finishedAt: Date, summary: String, logURL: URL)
    case failed(finishedAt: Date, message: String, logURL: URL)

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    public var logURL: URL? {
        switch self {
        case .running(_, _, let url), .succeeded(_, _, let url), .failed(_, _, let url):
            return url
        case .idle, .confirmingBusy, .launchedInTerminal:
            return nil
        }
    }
}

public struct UpstreamRefInfo: Sendable, Equatable {
    public let sha: String
    public let checkedAt: Date

    public init(sha: String, checkedAt: Date = Date()) {
        self.sha = String(sha.prefix(8))
        self.checkedAt = checkedAt
    }
}

public enum NodeUpdateError: LocalizedError, Sendable {
    case invalidHost(String)
    case missingLocalRepo(String)
    case noLiveMux(String)
    case cancelled
    case timedOut(Int)
    case launchFailed(String)
    case commandFailed(Int32, String)

    public var errorDescription: String? {
        switch self {
        case .invalidHost(let h):
            return "Invalid SSH host name: \(h)"
        case .missingLocalRepo(let path):
            return "Local Nectere repo not found at \(path)"
        case .noLiveMux(let host):
            return "No live SSH ControlMaster for \(host)"
        case .cancelled:
            return "Update cancelled."
        case .timedOut(let sec):
            return "Update timed out after \(sec)s."
        case .launchFailed(let msg):
            return "Failed to launch process: \(msg)"
        case .commandFailed(let code, let detail):
            return detail.isEmpty ? "Exited with status \(code)." : detail
        }
    }
}

/// Inspects local/remote Nectere versions and executes safe node updates.
/// Background/automatic probes are strictly mux-only (`ssh -O check` +
/// `BatchMode=yes -o ControlMaster=no -o PubkeyAuthentication=no ...`) and
/// never trigger FIDO2 touch prompts.
public enum NectereVersionInspector {
    public static let defaultUpstreamURL = "https://github.com/WillBeebe/nectere.git"

    private static let strictMuxSSHArgs: [String] = [
        "-o", "BatchMode=yes",
        "-o", "ControlMaster=no",
        "-o", "PubkeyAuthentication=no",
        "-o", "KbdInteractiveAuthentication=no",
        "-o", "PasswordAuthentication=no",
        "-o", "NumberOfPasswordPrompts=0",
        "-o", "ConnectTimeout=3",
    ]

    public static func defaultRepoURL(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) -> URL {
        config.resolvedLocalRepoURL(home: home)
    }

    public static func defaultPluginURL(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) -> URL {
        config.resolvedLocalPluginURL(home: home)
    }

    public static func updateLogURL(
        for key: String,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        let safe = key.map { ch -> Character in
            ch.isLetter || ch.isNumber || ch == "-" || ch == "_" || ch == "." ? ch : "_"
        }
        return home.appendingPathComponent("Library/Logs/nectere-bar-update-\(String(safe)).log")
    }

    public static func isValidSSHHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 64, !host.hasPrefix("-") else { return false }
        for scalar in host.unicodeScalars {
            let ok = (scalar.value >= 48 && scalar.value <= 57) // 0-9
                || (scalar.value >= 65 && scalar.value <= 90) // A-Z
                || (scalar.value >= 97 && scalar.value <= 122) // a-z
                || scalar == "." || scalar == "_" || scalar == "-"
            if !ok { return false }
        }
        return true
    }

    public static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Quotes a remote path while safely allowing a leading `$HOME/` or `~/` expansion.
    public static func shellQuoteRemotePath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "~" || trimmed == "$HOME" {
            return "\"$HOME\""
        }
        if trimmed.hasPrefix("~/") {
            return "\"$HOME/\"" + shellQuote(String(trimmed.dropFirst(2)))
        }
        if trimmed.hasPrefix("$HOME/") {
            return "\"$HOME/\"" + shellQuote(String(trimmed.dropFirst("$HOME/".count)))
        }
        return shellQuote(trimmed)
    }

    public static func enrichedPATH(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String {
        let base = [
            "/opt/homebrew/bin",
            home.appendingPathComponent(".local/bin").path,
            "/usr/local/go/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
        let existing = ProcessInfo.processInfo.environment["PATH"] ?? ""
        return existing.isEmpty ? base.joined(separator: ":") : base.joined(separator: ":") + ":" + existing
    }

    public static func inspectLocal(
        health: NectereHealth?,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) async -> NodeVersionInfo {
        let now = Date()
        let pluginURL = config.resolvedLocalPluginURL(healthPluginRoot: health?.pluginRoot, home: home)

        var runtimeVer = health?.reportedVersion
        if runtimeVer == nil {
            let stampURL = pluginURL.appendingPathComponent(".runtime_version")
            if let raw = try? String(contentsOf: stampURL, encoding: .utf8) {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { runtimeVer = trimmed }
            }
        }
        if runtimeVer == nil {
            let manifestURL = pluginURL.appendingPathComponent("plugin.json")
            if let data = try? Data(contentsOf: manifestURL),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let v = obj["version"] as? String {
                let trimmed = v.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { runtimeVer = trimmed }
            }
        }

        var sha = health?.gitSHA?.trimmingCharacters(in: .whitespacesAndNewlines)
        if sha?.isEmpty == true { sha = nil }
        var dirty = health?.gitDirty ?? false
        var buildTime: Date?
        let fromComlink = health?.reportedVersion != nil || sha != nil

        let binaryURL = pluginURL.appendingPathComponent("sidecars/dag_runner/dag-runner")
        if sha == nil, let goBin = findGoBinary(home: home), FileManager.default.isExecutableFile(atPath: binaryURL.path) {
            if let res = try? await runProcess(
                executable: goBin,
                arguments: ["version", "-m", binaryURL.path],
                timeoutSeconds: 3
            ), res.exitCode == 0 {
                let parsed = parseGoVersionVCS(res.stdout)
                sha = parsed.sha
                dirty = parsed.dirty
                buildTime = parsed.time
            }
        }

        if sha == nil {
            let repoURL = defaultRepoURL(home: home, config: config)
            if FileManager.default.fileExists(atPath: repoURL.appendingPathComponent(".git").path),
               let res = try? await runProcess(
                executable: "/usr/bin/git",
                arguments: ["-C", repoURL.path, "rev-parse", "--short=8", "HEAD"],
                timeoutSeconds: 2
               ), res.exitCode == 0 {
                let trimmed = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { sha = trimmed }
            }
        }

        let source: VersionSource = fromComlink
            ? .comlink
            : ((runtimeVer != nil || sha != nil) ? .localBinary : .unavailable)

        return NodeVersionInfo(
            runtimeVersion: runtimeVer,
            gitSHA: sha,
            gitDirty: dirty,
            buildTime: buildTime,
            source: source,
            hasLiveMux: nil,
            checkedAt: now
        )
    }

    /// Checks the configured upstream branch strictly over HTTPS (`GIT_TERMINAL_PROMPT=0`) so it
    /// never triggers SSH keys or FIDO2 prompts.
    public static func fetchUpstreamMainSHA(
        repoURL: URL? = nil,
        config: NectereBarConfig = .load()
    ) async -> UpstreamRefInfo? {
        let effectiveRepo = repoURL ?? config.resolvedLocalRepoURL()
        var remoteURL = config.resolvedUpstreamURL()
        let branch = config.resolvedUpstreamBranch()
        if FileManager.default.fileExists(atPath: effectiveRepo.appendingPathComponent(".git").path),
           let res = try? await runProcess(
            executable: "/usr/bin/git",
            arguments: ["-C", effectiveRepo.path, "remote", "get-url", "origin"],
            timeoutSeconds: 2
           ), res.exitCode == 0 {
            let candidate = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if candidate.hasPrefix("https://") {
                remoteURL = candidate
            }
        }
        guard remoteURL.hasPrefix("https://") else { return nil }

        guard let res = try? await runProcess(
            executable: "/usr/bin/git",
            arguments: ["ls-remote", "--heads", remoteURL, "refs/heads/\(branch)"],
            environment: ["GIT_TERMINAL_PROMPT": "0"],
            timeoutSeconds: 4
        ), res.exitCode == 0 else {
            return nil
        }
        let firstLine = res.stdout.split(separator: "\n").first.map(String.init) ?? ""
        let sha = firstLine.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        guard sha.count >= 8 else { return nil }
        return UpstreamRefInfo(sha: String(sha.prefix(8)))
    }

    public static func hasLiveControlMaster(
        sshHost: String,
        config: NectereBarConfig = .load()
    ) async -> Bool {
        let sshPath = config.resolvedSSHBinary()
        guard isValidSSHHost(sshHost),
              FileManager.default.isExecutableFile(atPath: sshPath) else {
            return false
        }
        guard let res = try? await runProcess(
            executable: sshPath,
            arguments: ["-O", "check", "--", sshHost],
            timeoutSeconds: 2
        ) else {
            return false
        }
        return res.exitCode == 0
    }

    /// Probes a peer's version without ever prompting for FIDO2 touch.
    /// Prefers Comlink telemetry if the peer already reports `runtime_version`/`git_sha`.
    public static func inspectPeer(
        _ peer: FederationPeerInfo,
        config: NectereBarConfig = .load()
    ) async -> NodeVersionInfo {
        let now = Date()
        let host = peer.sshHost(using: config)
        let hasMux = await hasLiveControlMaster(sshHost: host, config: config)

        if peer.reportedVersion != nil || !(peer.gitSHA ?? "").isEmpty {
            return NodeVersionInfo(
                runtimeVersion: peer.reportedVersion,
                gitSHA: peer.gitSHA,
                gitDirty: peer.gitDirty ?? false,
                nexumVersion: peer.effectiveNexumVersion,
                protoVersion: peer.protoVersion,
                source: .comlink,
                hasLiveMux: hasMux,
                checkedAt: now
            )
        }

        if hasMux {
            let quotedDirs = config.resolvedRemotePluginDirs()
                .map { shellQuoteRemotePath($0) }
                .joined(separator: " ")
            let remoteProbe = "for p in \(quotedDirs); do "
                + "if [ -d \"$p\" ]; then "
                + "printf 'VER='; tr -d '[:space:]' < \"$p/.runtime_version\" 2>/dev/null || true; printf '\\n'; "
                + "if [ -x \"$p/sidecars/dag_runner/dag-runner\" ] && command -v go >/dev/null 2>&1; then "
                + "go version -m \"$p/sidecars/dag_runner/dag-runner\" 2>/dev/null | grep -E 'vcs\\.(revision|time|modified)' || true; "
                + "fi; break; fi; done"

            if let res = try? await runProcess(
                executable: config.resolvedSSHBinary(),
                arguments: strictMuxSSHArgs + ["--", host, remoteProbe],
                timeoutSeconds: 5
            ), res.exitCode == 0 {
                var ver: String?
                for line in res.stdout.split(separator: "\n") where line.hasPrefix("VER=") {
                    let v = String(line.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !v.isEmpty { ver = v }
                }
                let parsed = parseGoVersionVCS(res.stdout)
                if ver != nil || parsed.sha != nil {
                    return NodeVersionInfo(
                        runtimeVersion: ver,
                        gitSHA: parsed.sha,
                        gitDirty: parsed.dirty,
                        buildTime: parsed.time,
                        nexumVersion: peer.effectiveNexumVersion,
                        protoVersion: peer.protoVersion,
                        source: .sshMux,
                        hasLiveMux: true,
                        checkedAt: now
                    )
                }
            }
        }

        let hasProfileFallback = peer.effectiveNexumVersion != nil || peer.protoVersion != nil
        return NodeVersionInfo(
            nexumVersion: peer.effectiveNexumVersion,
            protoVersion: peer.protoVersion,
            source: hasProfileFallback ? .profileOnly : .unavailable,
            hasLiveMux: hasMux,
            checkedAt: now
        )
    }

    public static func localUpdateScript(
        repoURL: URL? = nil,
        pluginURL: URL? = nil,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load()
    ) -> String {
        let effectiveRepo = repoURL ?? config.resolvedLocalRepoURL(home: home)
        let effectivePlugin = pluginURL ?? config.resolvedLocalPluginURL(home: home)
        let qRepo = shellQuote(effectiveRepo.path)
        let qPlugin = shellQuote(effectivePlugin.path)
        let qPath = shellQuote(enrichedPATH(home: home))
        if let custom = config.localUpdateCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return """
            set -euo pipefail
            export PATH=\(qPath)
            export GIT_TERMINAL_PROMPT=0
            export GOCACHE="${GOCACHE:-$HOME/.cache/go-build}"
            export REPO=\(qRepo)
            export PLUGIN=\(qPlugin)
            \(custom)
            """
        }
        let qBranch = shellQuote(config.resolvedUpstreamBranch())
        return """
        set -euo pipefail
        export PATH=\(qPath)
        export GIT_TERMINAL_PROMPT=0
        export GOCACHE="${GOCACHE:-$HOME/.cache/go-build}"
        REPO=\(qRepo)
        PLUGIN=\(qPlugin)
        BRANCH=\(qBranch)
        test -e "$REPO/.git" || { echo "Missing git repo at $REPO" >&2; exit 1; }
        git -C "$REPO" diff --quiet && git -C "$REPO" diff --cached --quiet || { echo "Uncommitted tracked changes in $REPO" >&2; exit 1; }
        BEFORE="$(git -C "$REPO" rev-parse --short=8 HEAD)"
        echo "Pulling latest Nectere (currently $BEFORE)..."
        git -C "$REPO" fetch origin "$BRANCH"
        git -C "$REPO" pull --ff-only origin "$BRANCH"
        AFTER="$(git -C "$REPO" rev-parse --short=8 HEAD)"
        VER="$(tr -d '[:space:]' < "$REPO/.runtime_version" 2>/dev/null || echo unknown)"
        if [ -L "$PLUGIN" ]; then
          echo "Building symlinked plugin $VER ($AFTER)..."
          make -C "$REPO" build
        else
          ARCH="$(uname -m)"
          DIST_TARGET="dist-darwin-arm64"
          if [ "$ARCH" != "arm64" ]; then DIST_TARGET="dist-darwin-amd64"; fi
          echo "Building $DIST_TARGET $VER ($AFTER)..."
          make -C "$REPO" "$DIST_TARGET"
          STAGE="$REPO/dist/staging/nectere"
          test -x "$STAGE/sidecars/dag_runner/dag-runner" || { echo "Missing staged dag-runner" >&2; exit 1; }
          mkdir -p "$PLUGIN/sidecars/dag_runner"
          echo "Syncing plugin (preserving dag-runner-env.sh & sidecar.json)..."
          rsync -a --delete \
            --exclude='sidecars/dag_runner/dag-runner' \
            --exclude='sidecars/dag_runner/dag-runner-env.sh' \
            --exclude='sidecars/dag_runner/sidecar.json' \
            --exclude='.runtime_version' \
            "$STAGE/" "$PLUGIN/"
          if [ ! -f "$PLUGIN/sidecars/dag_runner/sidecar.json" ]; then
            cp "$STAGE/sidecars/dag_runner/sidecar.json" "$PLUGIN/sidecars/dag_runner/sidecar.json"
          fi
          cp "$STAGE/.runtime_version" "$PLUGIN/.runtime_version.tmp.$$"
          mv -f "$PLUGIN/.runtime_version.tmp.$$" "$PLUGIN/.runtime_version"
          cp "$STAGE/sidecars/dag_runner/dag-runner" "$PLUGIN/sidecars/dag_runner/dag-runner.tmp.$$"
          chmod +x "$PLUGIN/sidecars/dag_runner/dag-runner.tmp.$$"
          mv -f "$PLUGIN/sidecars/dag_runner/dag-runner.tmp.$$" "$PLUGIN/sidecars/dag_runner/dag-runner"
        fi
        if [ "$BEFORE" = "$AFTER" ]; then
          echo "Rebuilt $VER · $AFTER (auto-reloads ~15s)"
        else
          echo "Updated $BEFORE -> $AFTER ($VER)"
        fi
        """
    }

    /// Single-line safe remote command (no `#` comments).
    public static func remoteUpdateCommand(config: NectereBarConfig = .load()) -> String {
        if let custom = config.remoteUpdateCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return custom
        }
        return "set -euo pipefail; "
            + "export PATH=\"$HOME/.local/bin:/usr/local/go/bin:/usr/local/bin:/usr/bin:/bin:${PATH:-}\"; "
            + "export GIT_TERMINAL_PROMPT=0; "
            + "export GOCACHE=\"${GOCACHE:-$HOME/.cache/go-build}\"; "
            + "REPO=\"$HOME/repos/nectere\"; "
            + "test -e \"$REPO/.git\" || { echo \"Missing $REPO\" >&2; exit 1; }; "
            + "git -C \"$REPO\" diff --quiet && git -C \"$REPO\" diff --cached --quiet || { echo \"Uncommitted tracked changes in $REPO\" >&2; exit 1; }; "
            + "BEFORE=\"$(git -C \"$REPO\" rev-parse --short=8 HEAD)\"; "
            + "echo \"Pulling latest Nectere (currently $BEFORE)...\"; "
            + "git -C \"$REPO\" pull --ff-only; "
            + "AFTER=\"$(git -C \"$REPO\" rev-parse --short=8 HEAD)\"; "
            + "VER=\"$(tr -d '[:space:]' < \"$REPO/.runtime_version\" 2>/dev/null || echo unknown)\"; "
            + "echo \"Building Nectere $VER ($AFTER)...\"; "
            + "make -C \"$REPO\" build; "
            + "if [ \"$BEFORE\" = \"$AFTER\" ]; then echo \"Rebuilt $VER · $AFTER\"; else echo \"Updated $BEFORE -> $AFTER ($VER)\"; fi"
    }

    /// Safe copy-pasteable zsh command (no `#` comments).
    public static func interactiveSSHUpdateCommand(
        sshHost: String,
        config: NectereBarConfig = .load()
    ) -> String {
        "\(config.resolvedSSHBinary()) -t \(shellQuote(sshHost)) \(shellQuote(remoteUpdateCommand(config: config)))"
    }

    public static func interactiveLocalUpdateCommand(
        repoURL: URL? = nil,
        pluginURL: URL? = nil,
        config: NectereBarConfig = .load()
    ) -> String {
        let effectiveRepo = repoURL ?? config.resolvedLocalRepoURL()
        let effectivePlugin = pluginURL ?? config.resolvedLocalPluginURL()
        if let custom = config.localUpdateCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return "bash -c \(shellQuote("set -euo pipefail; export REPO=\(shellQuote(effectiveRepo.path)) PLUGIN=\(shellQuote(effectivePlugin.path)); \(custom)"))"
        }
        let qRepo = shellQuote(effectiveRepo.path)
        let qPlugin = shellQuote(effectivePlugin.path)
        let qBranch = shellQuote(config.resolvedUpstreamBranch())
        return "bash -c \(shellQuote("set -euo pipefail; cd \(qRepo) && git fetch origin \(qBranch) && git pull --ff-only origin \(qBranch) && if [ -L \(qPlugin) ]; then make build; else ARCH=$(uname -m); DIST=dist-darwin-arm64; [ \"$ARCH\" = arm64 ] || DIST=dist-darwin-amd64; make \"$DIST\" && rsync -a --delete --exclude='sidecars/dag_runner/dag-runner' --exclude='sidecars/dag_runner/dag-runner-env.sh' --exclude='sidecars/dag_runner/sidecar.json' --exclude='.runtime_version' dist/staging/nectere/ \(qPlugin)/ && cp dist/staging/nectere/.runtime_version \(qPlugin)/.runtime_version.tmp && mv -f \(qPlugin)/.runtime_version.tmp \(qPlugin)/.runtime_version && cp dist/staging/nectere/sidecars/dag_runner/dag-runner \(qPlugin)/sidecars/dag_runner/dag-runner.tmp && chmod +x \(qPlugin)/sidecars/dag_runner/dag-runner.tmp && mv -f \(qPlugin)/sidecars/dag_runner/dag-runner.tmp \(qPlugin)/sidecars/dag_runner/dag-runner; fi && echo Done"))"
    }

    public static func runLocalUpdate(
        repoURL: URL? = nil,
        pluginURL: URL? = nil,
        logURL: URL,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        config: NectereBarConfig = .load(),
        onStatusLine: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        let effectiveRepo = repoURL ?? config.resolvedLocalRepoURL(home: home)
        let effectivePlugin = pluginURL ?? config.resolvedLocalPluginURL(home: home)
        if config.localUpdateCommand?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
            guard FileManager.default.fileExists(atPath: effectiveRepo.appendingPathComponent(".git").path) else {
                throw NodeUpdateError.missingLocalRepo(effectiveRepo.path)
            }
        }
        let script = localUpdateScript(repoURL: effectiveRepo, pluginURL: effectivePlugin, home: home, config: config)
        let res = try await runProcess(
            executable: "/bin/bash",
            arguments: ["-c", script],
            logURL: logURL,
            timeoutSeconds: 360,
            onLine: onStatusLine
        )
        guard res.exitCode == 0 else {
            let detail = lastMeaningfulLine(res.stderr) ?? lastMeaningfulLine(res.stdout) ?? ""
            throw NodeUpdateError.commandFailed(res.exitCode, detail)
        }
        return lastMeaningfulLine(res.stdout) ?? "Updated local Nectere"
    }

    public static func runRemoteUpdateViaMux(
        sshHost: String,
        logURL: URL,
        config: NectereBarConfig = .load(),
        onStatusLine: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        guard isValidSSHHost(sshHost) else {
            throw NodeUpdateError.invalidHost(sshHost)
        }
        guard await hasLiveControlMaster(sshHost: sshHost, config: config) else {
            throw NodeUpdateError.noLiveMux(sshHost)
        }
        let res = try await runProcess(
            executable: config.resolvedSSHBinary(),
            arguments: strictMuxSSHArgs + ["--", sshHost, remoteUpdateCommand(config: config)],
            logURL: logURL,
            timeoutSeconds: 420,
            onLine: onStatusLine
        )
        guard res.exitCode == 0 else {
            let detail = lastMeaningfulLine(res.stderr) ?? lastMeaningfulLine(res.stdout) ?? ""
            throw NodeUpdateError.commandFailed(res.exitCode, detail)
        }
        return lastMeaningfulLine(res.stdout) ?? "Updated \(sshHost)"
    }

    // MARK: - Maintenance & Repo Warmth Commands

    public static func remoteRestartCommand(config: NectereBarConfig = .load()) -> String {
        if let custom = config.remoteRestartCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return custom
        }
        return "set -euo pipefail; "
            + "if command -v dag-ctl >/dev/null 2>&1; then "
            + "echo \"Restarting Nectere daemon via dag-ctl...\"; dag-ctl daemon restart; "
            + "elif systemctl --user list-unit-files nectere.service >/dev/null 2>&1 && systemctl --user list-unit-files nectere.service | grep -q nectere.service; then "
            + "echo \"Restarting nectere.service...\"; systemctl --user restart nectere.service; systemctl --user is-active nectere.service || true; "
            + "else echo \"Configure remote_restart_command in ~/.config/nectere-bar/config.json\" >&2; exit 1; fi"
    }

    public static func interactiveSSHRestartCommand(
        sshHost: String,
        config: NectereBarConfig = .load()
    ) -> String {
        "\(config.resolvedSSHBinary()) -t \(shellQuote(sshHost)) \(shellQuote(remoteRestartCommand(config: config)))"
    }

    public static func runRemoteRestartViaMux(
        sshHost: String,
        logURL: URL,
        config: NectereBarConfig = .load(),
        onStatusLine: @escaping @Sendable (String) -> Void
    ) async throws -> String {
        guard isValidSSHHost(sshHost) else {
            throw NodeUpdateError.invalidHost(sshHost)
        }
        guard await hasLiveControlMaster(sshHost: sshHost, config: config) else {
            throw NodeUpdateError.noLiveMux(sshHost)
        }
        let res = try await runProcess(
            executable: config.resolvedSSHBinary(),
            arguments: strictMuxSSHArgs + ["--", sshHost, remoteRestartCommand(config: config)],
            logURL: logURL,
            timeoutSeconds: 60,
            onLine: onStatusLine
        )
        guard res.exitCode == 0 else {
            let detail = lastMeaningfulLine(res.stderr) ?? lastMeaningfulLine(res.stdout) ?? ""
            throw NodeUpdateError.commandFailed(res.exitCode, detail)
        }
        return lastMeaningfulLine(res.stdout) ?? "Restarted daemon on \(sshHost)"
    }

    public static func isValidRepoName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 80, !name.hasPrefix("."), !name.hasPrefix("-") else { return false }
        for scalar in name.unicodeScalars {
            let ok = (scalar.value >= 48 && scalar.value <= 57)
                || (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
                || scalar == "." || scalar == "_" || scalar == "-"
            if !ok { return false }
        }
        return true
    }

    public static func remoteWarmRepoCommand(repoName: String) -> String {
        let qName = shellQuote(repoName)
        return "set -euo pipefail; export GIT_TERMINAL_PROMPT=0; "
            + "DIR=\"$HOME/repos/\"\(qName); "
            + "test -e \"$DIR/.git\" || { echo \"Repo not cloned at $DIR\" >&2; exit 1; }; "
            + "git -C \"$DIR\" fetch --all --prune; "
            + "echo \"Fetched $DIR ($(git -C \"$DIR\" rev-parse --short=8 HEAD))\""
    }

    public static func interactiveSSHWarmRepoCommand(
        sshHost: String,
        repoName: String,
        config: NectereBarConfig = .load()
    ) -> String {
        "\(config.resolvedSSHBinary()) -t \(shellQuote(sshHost)) \(shellQuote(remoteWarmRepoCommand(repoName: repoName)))"
    }

    public static func runRemoteWarmRepoViaMux(
        sshHost: String,
        repoName: String,
        config: NectereBarConfig = .load()
    ) async throws -> String {
        guard isValidSSHHost(sshHost) else {
            throw NodeUpdateError.invalidHost(sshHost)
        }
        guard isValidRepoName(repoName) else {
            throw NodeUpdateError.invalidHost(repoName)
        }
        guard await hasLiveControlMaster(sshHost: sshHost, config: config) else {
            throw NodeUpdateError.noLiveMux(sshHost)
        }
        let res = try await runProcess(
            executable: config.resolvedSSHBinary(),
            arguments: strictMuxSSHArgs + ["--", sshHost, remoteWarmRepoCommand(repoName: repoName)],
            timeoutSeconds: 60
        )
        guard res.exitCode == 0 else {
            let detail = lastMeaningfulLine(res.stderr) ?? lastMeaningfulLine(res.stdout) ?? ""
            throw NodeUpdateError.commandFailed(res.exitCode, detail)
        }
        return lastMeaningfulLine(res.stdout) ?? "Warmed \(repoName) on \(sshHost)"
    }

    public static func copyableDiskCheckCommand(
        sshHost: String,
        config: NectereBarConfig = .load()
    ) -> String {
        let host = isValidSSHHost(sshHost) ? sshHost : "peer"
        let remoteCmd: String
        if let custom = config.remoteDiskCheckCommand?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            remoteCmd = custom
        } else {
            remoteCmd = "df -h \"$HOME\"; free -h"
        }
        return "\(config.resolvedSSHBinary()) \(shellQuote(host)) \(shellQuote(remoteCmd))"
    }

    // MARK: - Private Helpers

    private static func findGoBinary(home: URL) -> String? {
        let fm = FileManager.default
        let candidates = [
            "/opt/homebrew/bin/go",
            "/usr/local/go/bin/go",
            "/usr/local/bin/go",
            home.appendingPathComponent(".local/bin/go").path,
            "/usr/bin/go",
        ]
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    private static func parseGoVersionVCS(_ output: String) -> (sha: String?, dirty: Bool, time: Date?) {
        var sha: String?
        var dirty = false
        var time: Date?
        for rawLine in output.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if let range = line.range(of: "vcs.revision=") {
                let val = String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if val.count >= 8 { sha = String(val.prefix(8)) }
            } else if let range = line.range(of: "vcs.modified=") {
                let val = String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                dirty = (val == "true")
            } else if let range = line.range(of: "vcs.time=") {
                let val = String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                time = NectereFormatters.parseISO8601(val)
            }
        }
        return (sha, dirty, time)
    }

    private static func lastMeaningfulLine(_ text: String) -> String? {
        text.split(separator: "\n")
            .reversed()
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty })
    }

    private struct ProcessResult: Sendable {
        let exitCode: Int32
        let stdout: String
        let stderr: String
    }

    private final class RunnerBox: @unchecked Sendable {
        private let lock = NSLock()
        private var stdoutData = Data()
        private var stderrData = Data()
        private var finished = false
        private var outEOF = false
        private var errEOF = false
        private var exited = false
        private var exitCode: Int32 = 0
        private var didTimeout = false
        private var didCancel = false
        private let maxBufferedBytes = 65_536
        private let logHandle: FileHandle?
        private let onLine: (@Sendable (String) -> Void)?
        private var continuation: CheckedContinuation<ProcessResult, Error>?

        init(logURL: URL?, onLine: (@Sendable (String) -> Void)?) {
            self.onLine = onLine
            if let logURL {
                try? FileManager.default.createDirectory(
                    at: logURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                FileManager.default.createFile(atPath: logURL.path, contents: nil)
                self.logHandle = try? FileHandle(forWritingTo: logURL)
            } else {
                self.logHandle = nil
            }
        }

        func setContinuation(_ c: CheckedContinuation<ProcessResult, Error>) {
            lock.lock()
            continuation = c
            lock.unlock()
        }

        func append(_ data: Data, isError: Bool) {
            guard !data.isEmpty else { return }
            var callbackLine: String?
            lock.lock()
            if !finished {
                if isError {
                    Self.appendCapped(&stderrData, data, limit: maxBufferedBytes)
                } else {
                    Self.appendCapped(&stdoutData, data, limit: maxBufferedBytes)
                }
                if let logHandle {
                    try? logHandle.write(contentsOf: data)
                }
                if onLine != nil, let chunk = String(data: data, encoding: .utf8) {
                    callbackLine = chunk
                        .split(whereSeparator: \.isNewline)
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .last(where: { !$0.isEmpty })
                }
            }
            lock.unlock()
            if let line = callbackLine, let onLine {
                onLine(line)
            }
        }

        func markTimeout() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if finished { return false }
            didTimeout = true
            return true
        }

        func markCancel() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if finished { return false }
            didCancel = true
            return true
        }

        func markEOF(isError: Bool, timeoutSeconds: Int) {
            lock.lock()
            if isError { errEOF = true } else { outEOF = true }
            let ready = exited && outEOF && errEOF
            lock.unlock()
            if ready {
                complete(exitCode: nil, timeoutSeconds: timeoutSeconds)
            }
        }

        func markExited(_ code: Int32, timeoutSeconds: Int) -> Bool {
            lock.lock()
            exited = true
            exitCode = code
            let ready = outEOF && errEOF
            lock.unlock()
            if ready {
                complete(exitCode: code, timeoutSeconds: timeoutSeconds)
                return true
            }
            return false
        }

        func complete(exitCode overrideCode: Int32?, timeoutSeconds: Int) {
            let cont: CheckedContinuation<ProcessResult, Error>?
            let result: Result<ProcessResult, Error>
            lock.lock()
            if finished {
                lock.unlock()
                return
            }
            finished = true
            if let overrideCode {
                exitCode = overrideCode
            }
            try? logHandle?.close()
            if didCancel {
                result = .failure(NodeUpdateError.cancelled)
            } else if didTimeout {
                result = .failure(NodeUpdateError.timedOut(timeoutSeconds))
            } else {
                let out = String(data: stdoutData, encoding: .utf8) ?? ""
                let err = String(data: stderrData, encoding: .utf8) ?? ""
                result = .success(ProcessResult(exitCode: exitCode, stdout: out, stderr: err))
            }
            cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(with: result)
        }

        func fail(_ error: Error) {
            let cont: CheckedContinuation<ProcessResult, Error>?
            lock.lock()
            if finished {
                lock.unlock()
                return
            }
            finished = true
            try? logHandle?.close()
            cont = continuation
            continuation = nil
            lock.unlock()
            cont?.resume(throwing: error)
        }

        private static func appendCapped(_ buf: inout Data, _ chunk: Data, limit: Int) {
            buf.append(chunk)
            if buf.count > limit {
                buf.removeFirst(buf.count - limit)
            }
        }
    }

    private static func runProcess(
        executable: String,
        arguments: [String],
        environment: [String: String] = [:],
        logURL: URL? = nil,
        timeoutSeconds: Int,
        onLine: (@Sendable (String) -> Void)? = nil
    ) async throws -> ProcessResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        proc.standardInput = FileHandle.nullDevice
        if !environment.isEmpty {
            var env = ProcessInfo.processInfo.environment
            for (k, v) in environment { env[k] = v }
            proc.environment = env
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        let box = RunnerBox(logURL: logURL, onLine: onLine)
        let timeoutWork = DispatchWorkItem {
            if box.markTimeout(), proc.isRunning {
                proc.terminate()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2.0) {
                    if proc.isRunning { kill(proc.processIdentifier, SIGKILL) }
                }
            }
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                box.setContinuation(continuation)

                outPipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if data.isEmpty {
                        handle.readabilityHandler = nil
                        box.markEOF(isError: false, timeoutSeconds: timeoutSeconds)
                    } else {
                        box.append(data, isError: false)
                    }
                }
                errPipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if data.isEmpty {
                        handle.readabilityHandler = nil
                        box.markEOF(isError: true, timeoutSeconds: timeoutSeconds)
                    } else {
                        box.append(data, isError: true)
                    }
                }

                proc.terminationHandler = { p in
                    timeoutWork.cancel()
                    if !box.markExited(p.terminationStatus, timeoutSeconds: timeoutSeconds) {
                        // Brief grace window to drain trailing bytes without hanging on lingering grandchildren.
                        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.2) {
                            outPipe.fileHandleForReading.readabilityHandler = nil
                            errPipe.fileHandleForReading.readabilityHandler = nil
                            box.complete(exitCode: p.terminationStatus, timeoutSeconds: timeoutSeconds)
                        }
                    }
                }

                do {
                    try proc.run()
                    try? outPipe.fileHandleForWriting.close()
                    try? errPipe.fileHandleForWriting.close()
                    DispatchQueue.global(qos: .utility).asyncAfter(
                        deadline: .now() + .seconds(timeoutSeconds),
                        execute: timeoutWork
                    )
                } catch {
                    timeoutWork.cancel()
                    outPipe.fileHandleForReading.readabilityHandler = nil
                    errPipe.fileHandleForReading.readabilityHandler = nil
                    box.fail(NodeUpdateError.launchFailed(error.localizedDescription))
                }
            }
        } onCancel: {
            timeoutWork.cancel()
            if box.markCancel(), proc.isRunning {
                proc.terminate()
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) {
                    if proc.isRunning { kill(proc.processIdentifier, SIGKILL) }
                }
            }
        }
    }
}
