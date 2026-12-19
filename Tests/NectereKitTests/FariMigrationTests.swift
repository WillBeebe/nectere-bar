import AppKit
import Foundation
import SwiftUI
import Testing
@testable import NectereBarSurfaces
@testable import NectereKit

@Suite("FariMigration")
struct FariMigrationTests {

    // MARK: - FariAppState Threshold & Policy Rules

    @Test("Quota color tone and gauge thresholds")
    func quotaToneAndGaugeThresholds() throws {
        #expect(try FariAppState.quotaTone(pct: 0) == .critical)
        #expect(try FariAppState.quotaTone(pct: 15) == .critical)
        #expect(try FariAppState.quotaTone(pct: 16) == .warning)
        #expect(try FariAppState.quotaTone(pct: 40) == .warning)
        #expect(try FariAppState.quotaTone(pct: 41) == .positive)
        #expect(try FariAppState.quotaTone(pct: 100) == .positive)

        #expect(throws: FariAppState.FariError.self) {
            _ = try FariAppState.quotaTone(pct: 101)
        }

        #expect(try FariAppState.quotaGaugeLevel(pct: 0) == .empty)
        #expect(try FariAppState.quotaGaugeLevel(pct: 15) == .empty)
        #expect(try FariAppState.quotaGaugeLevel(pct: 16) == .low)
        #expect(try FariAppState.quotaGaugeLevel(pct: 50) == .low)
        #expect(try FariAppState.quotaGaugeLevel(pct: 51) == .high)
        #expect(try FariAppState.quotaGaugeLevel(pct: 85) == .high)
        #expect(try FariAppState.quotaGaugeLevel(pct: 86) == .full)
        #expect(try FariAppState.quotaGaugeLevel(pct: 100) == .full)
    }

    @Test("Peer health, mesh status tones, and refresh intervals")
    func tonesAndRefreshIntervals() throws {
        #expect(try FariAppState.peerHealthTone(kind: .online) == .positive)
        #expect(try FariAppState.peerHealthTone(kind: .drained) == .accent)
        #expect(try FariAppState.peerHealthTone(kind: .edgeOnly) == .info)
        #expect(try FariAppState.peerHealthTone(kind: .reconnecting) == .warning)
        #expect(try FariAppState.peerHealthTone(kind: .offline) == .critical)

        #expect(try FariAppState.meshStatusTone(status: .healthy) == .positive)
        #expect(try FariAppState.meshStatusTone(status: .degraded) == .warning)
        #expect(try FariAppState.meshStatusTone(status: .reconnecting) == .warning)
        #expect(try FariAppState.meshStatusTone(status: .unconfigured) == .muted)

        #expect(try FariAppState.refreshIntervalSeconds(interval: .oneMin) == 60)
        #expect(try FariAppState.refreshIntervalSeconds(interval: .fiveMin) == 300)
        #expect(try FariAppState.refreshIntervalSeconds(interval: .tenMin) == 600)
        #expect(try FariAppState.refreshIntervalSeconds(interval: .fifteenMin) == 900)
        #expect(try FariAppState.refreshIntervalSeconds(interval: .thirtyMin) == 1800)
    }

    @Test("Mesh badge visibility, quota alert, spillover, and scheduling rules")
    func badgeSpilloverAndSchedulingRules() throws {
        #expect(try FariAppState.showMeshBadge(mode: .off, hasIssue: true, configured: true) == false)
        #expect(try FariAppState.showMeshBadge(mode: .whenDegraded, hasIssue: false, configured: true) == false)
        #expect(try FariAppState.showMeshBadge(mode: .whenDegraded, hasIssue: true, configured: false) == true)
        #expect(try FariAppState.showMeshBadge(mode: .always, hasIssue: false, configured: true) == true)
        #expect(try FariAppState.showMeshBadge(mode: .always, hasIssue: false, configured: false) == false)
        #expect(try FariAppState.showMeshBadge(mode: .always, hasIssue: true, configured: false) == true)

        #expect(try FariAppState.quotaAlertActive(hasError: true, lowestPct: 95) == true)
        #expect(try FariAppState.quotaAlertActive(hasError: false, lowestPct: 15) == true)
        #expect(try FariAppState.quotaAlertActive(hasError: false, lowestPct: 16) == false)

        #expect(try FariAppState.policyAllowsSpillover(policy: .autoResource) == true)
        #expect(try FariAppState.policyAllowsSpillover(policy: .localOnly) == true)
        #expect(try FariAppState.policyAllowsSpillover(policy: .preferMesh) == false)
        #expect(try FariAppState.policyAllowsSpillover(policy: .meshOnly) == false)

        // Spillover: strong skew (>= 12%) or below floor with >= 5% delta.
        #expect(try FariAppState.spilloverRecommended(policy: .autoResource, localPct: 70, remotePct: 82, floorPct: 50) == true)
        #expect(try FariAppState.spilloverRecommended(policy: .autoResource, localPct: 70, remotePct: 81, floorPct: 50) == false)
        #expect(try FariAppState.spilloverRecommended(policy: .autoResource, localPct: 40, remotePct: 45, floorPct: 50) == true)
        #expect(try FariAppState.spilloverRecommended(policy: .autoResource, localPct: 40, remotePct: 44, floorPct: 50) == false)
        #expect(try FariAppState.spilloverRecommended(policy: .preferMesh, localPct: 20, remotePct: 95, floorPct: 85) == false)

        #expect(try FariAppState.shouldShowMeshLink(localPct: 50, remotePct: 58) == true)
        #expect(try FariAppState.shouldShowMeshLink(localPct: 50, remotePct: 57) == false)
        #expect(try FariAppState.shouldShowMeshLink(localPct: 60, remotePct: 50) == false)

        #expect(try FariAppState.canAvoidPeer(online: true, isEdge: false, mode: .schedulable) == true)
        #expect(try FariAppState.canAvoidPeer(online: true, isEdge: false, mode: .deprioritized) == true)
        #expect(try FariAppState.canAvoidPeer(online: true, isEdge: false, mode: .drained) == false)
        #expect(try FariAppState.canAvoidPeer(online: true, isEdge: true, mode: .schedulable) == false)
        #expect(try FariAppState.canAvoidPeer(online: false, isEdge: false, mode: .schedulable) == false)
    }

    @Test("Update stage and maintenance pipeline state machines")
    func updateAndMaintenanceStateMachines() throws {
        var stage = FariAppState.UpdateStage.idle
        stage = try FariAppState.nextUpdateStage(stage: stage, event: .requestBusy)
        #expect(stage == .confirmingBusy)
        stage = try FariAppState.nextUpdateStage(stage: stage, event: .cancel)
        #expect(stage == .idle)
        stage = try FariAppState.nextUpdateStage(stage: stage, event: .requestBusy)
        stage = try FariAppState.nextUpdateStage(stage: stage, event: .confirm)
        #expect(stage == .running)
        stage = try FariAppState.nextUpdateStage(stage: stage, event: .completeOk)
        #expect(stage == .succeeded)
        stage = try FariAppState.nextUpdateStage(stage: stage, event: .dismiss)
        #expect(stage == .idle)

        let term = try FariAppState.nextUpdateStage(stage: .idle, event: .launchTerminal)
        #expect(term == .launchedInTerminal)
        let failed = try FariAppState.nextUpdateStage(stage: .running, event: .completeFail)
        #expect(failed == .failed)

        var step = FariAppState.MaintenanceStep.pending
        step = try FariAppState.nextMaintenanceStep(step: step, event: .beginDrain)
        #expect(step == .draining)
        step = try FariAppState.nextMaintenanceStep(step: step, event: .drainApplied)
        #expect(step == .waitingActive)
        step = try FariAppState.nextMaintenanceStep(step: step, event: .activeZero)
        #expect(step == .executing)
        step = try FariAppState.nextMaintenanceStep(step: step, event: .actionDone)
        #expect(step == .verifying)
        step = try FariAppState.nextMaintenanceStep(step: step, event: .verifyOk)
        #expect(step == .restoring)
        step = try FariAppState.nextMaintenanceStep(step: step, event: .restoreDone)
        #expect(step == .done)
        step = try FariAppState.nextMaintenanceStep(step: step, event: .abort)
        #expect(step == .aborted)
        step = try FariAppState.nextMaintenanceStep(step: step, event: .reset)
        #expect(step == .pending)
    }

    @Test("Third-party (Claude & OpenAI) quota classification, composition, and labels")
    func thirdPartyClassificationAndLabels() throws {
        // Combined 3P group containing both Claude and OpenAI models.
        #expect(try FariAppState.classifyQuotaCategory(
            hasGemini: false,
            hasThirdPartyName: true,
            hasClaude: true,
            hasOpenai: true,
            has3pBucket: true
        ) == .thirdParty)
        let mixed = try FariAppState.thirdPartyComposition(hasClaude: true, hasOpenai: true)
        #expect(mixed == .mixedClaudeOpenAI)
        #expect(try FariAppState.thirdPartyDisplayOverride(comp: mixed, nameIsSpecific: false) == "")
        #expect(try FariAppState.thirdPartySubtitleBadge(comp: mixed, nameIsSpecific: false) == "Claude & OpenAI")
        #expect(try FariAppState.thirdPartyShortCode(comp: mixed) == "3P")

        // Separate future Claude-only or OpenAI-only groups.
        #expect(try FariAppState.classifyQuotaCategory(
            hasGemini: false,
            hasThirdPartyName: false,
            hasClaude: true,
            hasOpenai: false,
            has3pBucket: false
        ) == .thirdParty)
        #expect(try FariAppState.classifyQuotaCategory(
            hasGemini: false,
            hasThirdPartyName: false,
            hasClaude: false,
            hasOpenai: true,
            has3pBucket: false
        ) == .thirdParty)
        let claudeOnly = try FariAppState.thirdPartyComposition(hasClaude: true, hasOpenai: false)
        let openAIOnly = try FariAppState.thirdPartyComposition(hasClaude: false, hasOpenai: true)
        let generic3P = try FariAppState.thirdPartyComposition(hasClaude: false, hasOpenai: false)
        #expect(claudeOnly == .claudeOnly)
        #expect(openAIOnly == .openAIOnly)
        #expect(generic3P == .genericThirdParty)
        #expect(try FariAppState.thirdPartyDisplayOverride(comp: claudeOnly, nameIsSpecific: false) == "Claude")
        #expect(try FariAppState.thirdPartyDisplayOverride(comp: claudeOnly, nameIsSpecific: true) == "")
        #expect(try FariAppState.thirdPartyDisplayOverride(comp: openAIOnly, nameIsSpecific: false) == "OpenAI")
        #expect(try FariAppState.thirdPartyDisplayOverride(comp: openAIOnly, nameIsSpecific: true) == "")
        #expect(try FariAppState.thirdPartyShortCode(comp: claudeOnly) == "C")
        #expect(try FariAppState.thirdPartyShortCode(comp: openAIOnly) == "OA")
        #expect(try FariAppState.thirdPartyShortCode(comp: generic3P) == "3P")

        // Gemini and Other categories.
        #expect(try FariAppState.classifyQuotaCategory(
            hasGemini: true,
            hasThirdPartyName: false,
            hasClaude: false,
            hasOpenai: false,
            has3pBucket: false
        ) == .gemini)
        #expect(try FariAppState.classifyQuotaCategory(
            hasGemini: false,
            hasThirdPartyName: false,
            hasClaude: false,
            hasOpenai: false,
            has3pBucket: false
        ) == .other)

        // Section titles, bucket labels, and menu bar style labels.
        #expect(try FariAppState.quotaSectionTitle(category: .gemini) == "GEMINI")
        #expect(try FariAppState.quotaSectionTitle(category: .thirdParty) == "THIRD-PARTY")
        #expect(try FariAppState.quotaSectionTitle(category: .other) == "OTHER")

        #expect(try FariAppState.bucketShortLabel(kind: .thirdPartyWTU) == "3P Models")
        #expect(try FariAppState.bucketDetailLabel(kind: .thirdPartyWTU) == "Third-Party (Claude & OpenAI)")
        #expect(try FariAppState.bucketShortLabel(kind: .anthropicThirdParty) == "Claude")
        #expect(try FariAppState.bucketShortLabel(kind: .openAIThirdParty) == "OpenAI")
        #expect(try FariAppState.bucketShortLabel(kind: .geminiProNext) == "Pro Next")
        #expect(try FariAppState.bucketShortLabel(kind: .unknown) == "")

        #expect(try FariAppState.menuBarStyleLabel(style: .proAndThirdParty) == "Gemini Pro & 3P")
        #expect(try FariAppState.menuBarStyleLabel(style: .lowestGeminiAndThirdParty) == "Lowest Gemini & 3P")
        #expect(try FariAppState.menuBarStyleLabel(style: .allGroups) == "All Groups (Compact)")
    }

    // MARK: - FariOptionsMenu Unified Surface (SwiftUI + AppKit NSMenu)

    private func makeOptionsModel(
        context: Bool,
        refreshing: Bool = false,
        noQuota: Bool = false,
        noMesh: Bool = false,
        probing: Bool = false,
        dryRun: Bool = false,
        launchAtLogin: Bool = true
    ) -> FariOptionsMenu.OptionsMenuModel {
        FariOptionsMenu.OptionsMenuModel(
            includeContextActions: context,
            includeFooterActions: !context,
            isRefreshing: refreshing,
            canRefresh: !refreshing,
            noQuotaSnapshot: noQuota,
            noMeshSnapshot: noMesh,
            isProbingVersions: probing,
            canProbeVersions: !probing,
            hasWatchdogDryRun: dryRun,
            launchAtLogin: launchAtLogin,
            styleProAndThirdParty: true,
            styleLowestGeminiThirdParty: false,
            styleAllGroups: false,
            styleLowestOverall: false,
            styleIconOnly: false,
            badgeWhenDegraded: false,
            badgeAlways: true,
            badgeOff: false,
            intervalOneMin: false,
            intervalFiveMin: true,
            intervalTenMin: false,
            intervalFifteenMin: false,
            intervalThirtyMin: false
        )
    }

    @Test("Options menu disabled-binding invariant and footer vs context structure")
    func optionsMenuDisabledBindingsAndStructure() throws {
        // When all busy/missing flags are set, disabled buttons MUST emit zero bindings.
        let disabledModel = makeOptionsModel(
            context: true,
            refreshing: true,
            noQuota: true,
            noMesh: true,
            probing: true,
            dryRun: false
        )
        let disabledFrame = try FariOptionsMenu.render(disabledModel)
        let forbiddenIntents: Set<FariOptionsMenu.OptionsMenuIntent> = [
            .refreshNow,
            .copyQuotaSummary,
            .copyMeshSummary,
            .checkMeshVersions,
            .copyWatchdogDryRun,
        ]
        for binding in disabledFrame.bindings {
            #expect(!forbiddenIntents.contains(binding.intent))
        }
        // Verify every disabled button node has nil bindingSlot.
        func assertDisabledHaveNoSlots(_ nodes: [FariOptionsMenu.Node]) {
            for node in nodes {
                if node.kind == .button && node.disabled {
                    #expect(node.bindingSlot == nil)
                }
                assertDisabledHaveNoSlots(node.children)
            }
        }
        assertDisabledHaveNoSlots(disabledFrame.nodes)

        // Footer mode omits RefreshNow and QuitApp, includes submenus and Watchdog Dry-Run when enabled.
        let footerModel = makeOptionsModel(context: false, dryRun: true)
        let footerFrame = try FariOptionsMenu.render(footerModel)
        let footerIntents = Set(footerFrame.bindings.map(\.intent))
        #expect(!footerIntents.contains(.refreshNow))
        #expect(!footerIntents.contains(.quitApp))
        #expect(footerIntents.contains(.copyWatchdogDryRun))
        #expect(footerIntents.contains(.selectStyleProAndThirdParty))
        #expect(footerIntents.contains(.selectStyleLowestGeminiAndThirdParty))
        #expect(footerIntents.contains(.toggleLaunchAtLogin))

        let submenuLabels = footerFrame.nodes.filter { $0.kind == .group }.compactMap(\.label)
        #expect(submenuLabels == ["Menu Bar Display", "Mesh Badge", "Refresh Interval"])
    }

    @Test("AppKit buildNSMenu and SwiftUI MenuContentView from unified OptionsMenu surface")
    @MainActor
    func optionsMenuAppKitAndSwiftUIAdapters() throws {
        _ = NSApplication.shared
        let model = makeOptionsModel(
            context: true,
            refreshing: false,
            noQuota: true,
            noMesh: false,
            probing: false,
            dryRun: true,
            launchAtLogin: true
        )
        let frame = try FariOptionsMenu.render(model)

        var fired: [FariOptionsMenu.OptionsMenuIntent] = []
        let menu = FariOptionsMenu.buildNSMenu(from: frame, title: "NectereBar") { intent in
            fired.append(intent)
        }

        // First item is enabled "Refresh Now"
        let refreshItem = try #require(menu.items.first)
        #expect(refreshItem.title == "Refresh Now")
        #expect(refreshItem.isEnabled == true)
        menu.performActionForItem(at: 0)
        #expect(fired == [.refreshNow])

        // Disabled "Copy Quota Summary" must have isEnabled == false and nil action.
        let copyQuotaItem = try #require(menu.items.first(where: { $0.title == "Copy Quota Summary" }))
        #expect(copyQuotaItem.isEnabled == false)
        #expect(copyQuotaItem.action == nil)

        // Submenu "Menu Bar Display" has 5 items with "Gemini Pro & 3P" checked (.on).
        let displayItem = try #require(menu.items.first(where: { $0.title == "Menu Bar Display" }))
        let displaySub = try #require(displayItem.submenu)
        #expect(displaySub.items.count == 5)
        #expect(displaySub.items[0].title == "Gemini Pro & 3P")
        #expect(displaySub.items[0].state == .on)
        #expect(displaySub.items[1].title == "Lowest Gemini & 3P")
        #expect(displaySub.items[1].state == .off)
        displaySub.performActionForItem(at: 2)
        #expect(fired.last == .selectStyleAllGroups)

        // Launch at Login is checked, Quit NectereBar is enabled at the end.
        let loginItem = try #require(menu.items.first(where: { $0.title == "Launch at Login" }))
        #expect(loginItem.state == .on)
        let quitItem = try #require(menu.items.last)
        #expect(quitItem.title == "Quit NectereBar")
        #expect(quitItem.isEnabled == true)

        // SwiftUI MenuContentView compiles and constructs cleanly from the same Frame.
        let swiftUIMenu = FariOptionsMenu.MenuContentView(frame: frame) { _ in }
        _ = swiftUIMenu.body
    }

    // MARK: - FariNavigation Checked Surface + State Machine

    @Test("Navigation state machine transitions and placement policy disabled-binding invariant")
    @MainActor
    func navigationMachineAndPolicyPicker() throws {
        let store = FariNavigation.MachineStore()
        #expect(store.state == .quotas)
        #expect(store.send(.selectMesh) == true)
        #expect(store.state == .mesh)
        // Policy selection must not disturb the active tab state.
        #expect(store.send(.selectPolicyPreferMesh) == true)
        #expect(store.state == .mesh)
        #expect(store.send(.selectSystem) == true)
        #expect(store.state == .system)
        #expect(store.send(.selectExperiments) == true)
        #expect(store.state == .experiments)
        store.reset()
        #expect(store.state == .quotas)

        // While savingPolicy == true, all 4 policy buttons must be disabled with zero policy bindings.
        let savingModel = FariNavigation.NavigationModel(
            tabQuotas: false,
            tabMesh: true,
            tabSystem: false,
            tabExperiments: false,
            quotaAlert: true,
            meshAlert: false,
            systemAlert: false,
            experimentsAlert: false,
            showPolicyPicker: true,
            savingPolicy: true,
            policyAuto: true,
            policyPreferMesh: false,
            policyLocalOnly: false,
            policyMeshOnly: false
        )
        let savingFrame = try FariNavigation.render(savingModel)
        #expect(savingFrame.bindings.count == 4)
        let policyGroup = try #require(savingFrame.nodes.first(where: { $0.classes.contains("policy-picker") }))
        #expect(policyGroup.children.count == 4)
        for node in policyGroup.children {
            #expect(node.disabled == true)
            #expect(node.bindingSlot == nil)
        }

        // When savingPolicy == false, all 8 buttons (4 tabs + 4 policies) have live bindings.
        var readyModel = savingModel
        readyModel.savingPolicy = false
        let readyFrame = try FariNavigation.render(readyModel)
        #expect(readyFrame.bindings.count == 8)
        let tabGroup = try #require(readyFrame.nodes.first(where: { $0.classes.contains("tab-bar") }))
        #expect(tabGroup.children[0].classes.contains("alert"))
        #expect(tabGroup.children[1].pressed == true)
    }
}
