import SwiftUI
import Combine
import SubscriptionKit

// Synthetic runtime used only by the proxy table's interaction preview.
private enum ProxyTableFixture {
    static var enabled: Bool { CommandLine.arguments.contains("--proxy-table-live") }
    static let nodes: [ProxyNode] = {
        var result: [ProxyNode] = []
        for (region, name) in ["🇭🇰Hong Kong", "🇯🇵Japan", "🇸🇬Singapore", "🇩🇪Germany", "🇺🇸United States", "🇹🇼Taiwan", "🇳🇱Netherlands", "🇲🇾Malaysia", "🇬🇧United Kingdom"].enumerated() {
            for index in 1...4 {
                let title = name + " 0\(index)"
                let type = region % 2 == 0 ? "VLESS" : "Trojan"
                var delay: Int? = 55 + region * 48 + index * 14
                if region == 0 && index == 4 { delay = nil }
                if region == 6 && index == 4 { delay = 0 }
                result.append(ProxyNode(id: title, name: title, type: type, delay: delay))
            }
        }
        let title = "Unlabelled node with a much longer subscription name"
        result.append(.init(id: title, name: title, type: "SS", delay: 714))
        return result
    }()
    static var groups: [ProxyGroup] {
        let names = nodes.map(\.name)
        return [.init(name: "Select", type: "Selector", now: "🇯🇵Japan 02", all: names + ["Auto", "DIRECT"]),
                .init(name: "Auto", type: "URLTest", now: "🇯🇵Japan 01", all: names),
                .init(name: "Fallback", type: "Fallback", now: "🇸🇬Singapore 01", all: names),
                .init(name: "Balance", type: "LoadBalance", all: names),
                .init(name: "GLOBAL", type: "Selector", now: "Select", all: ["Select", "Auto", "Fallback", "Balance", "DIRECT"] + names)]
    }
}

// Only this mock file supplies service types. No production service or app delegate
// is linked. The actual ProxiesView reads a synthetic subscription from a temp file.
@MainActor final class ClashController: ObservableObject {
    struct Chain {
        let sourceProcess: String, rule: String, host: String, destinationIP: String
        let chains: [String]
    }
    static let shared = ClashController()
    var activeChains: [Chain] { (1...80).map { Chain(sourceProcess: "Preview App", rule: "Domain", host: "fixture-\($0).test", destinationIP: "", chains: ["Preview Route"]) } }
    func monitorConnections() async {}
    init() {
        let activity = ResourceActivity.shared
        let attempt = try! activity.begin(name: "Sample Resource", kind: .nodes, action: .update, generation: runtimeGeneration, endpoint: baseURL)
        activity.advance(attempt, to: .reading)
        activity.finish(attempt, error: URLError(.timedOut))
    }
    let baseURL = "https://preview.invalid"
    @Published var rules: [ClashRule] = []
    func fetchRules() async throws {}
    func fetchRuleProviders() async throws -> [RuleProvider] {
        try RuleProvider.decode(Data(#"{"providers":{"Sample Rules":{"name":"Sample Rules","behavior":"domain","vehicleType":"HTTP","ruleCount":128}}}"#.utf8))
    }
    func updateRuleProvider(_ name: String) async throws -> [RuleProvider] { try await fetchRuleProviders() }
    @Published var runtimeGeneration = UUID()
    func queryDNS(name: String, type: String) async throws -> DNSQueryResult {
        try JSONDecoder().decode(DNSQueryResult.self, from: Data(#"{"Status":0,"TC":false,"Answer":[{"name":"fixture.test.","type":1,"TTL":90,"data":"192.0.2.10"}]}"#.utf8))
    }
    func fetchProxyResources() async throws -> [ProxyResource] {
        let name = CommandLine.arguments.contains("--managed") ? "Work" : "Sample Resource"
        return try ProxyResource.decode(Data(#"{"providers":{"\#(name)":{"name":"\#(name)","vehicleType":"HTTP","updatedAt":"2026-11-13T01:00:00Z","proxies":[{"name":"Sample 1","type":"VLESS","alive":true,"history":[{"time":"2026-11-13T01:00:00Z","delay":35}]},{"name":"Sample 2","type":"Trojan","history":[]}]}}}"#.utf8))
    }
    func performProxyResourceAction(name: String, healthCheck: Bool) async throws -> [ProxyResource] { try await fetchProxyResources() }
    @Published var testingProxyNames: Set<String> = []
    @Published var isTestingAllProxies = false
    func testAllProxyDelays() async {
        guard ProxyTableFixture.enabled else { fatalError("Offline testing must be disabled") }
        isTestingAllProxies = true
        for name in proxyNodes.keys.sorted() { _ = try? await testProxyDelay(name: name) }
        isTestingAllProxies = false
    }
    @Published var proxyGroups: [ProxyGroup] = []
    @Published var proxyNodes: [String: ProxyNode] = [:]
    func fetchProxiesData() async throws {
        if CommandLine.arguments.contains("--policies") {
            proxyGroups = try PolicyConfiguration.read(PolicyConfiguration.preview(source: PolicyGroupService.fixture, overrides: PolicyGroupService.stored)).map {
                ProxyGroup(name: $0.name, type: ["select": "Selector", "url-test": "URLTest", "fallback": "Fallback", "load-balance": "LoadBalance"][$0.type]!, now: $0.type == "load-balance" ? nil : $0.members.first, all: $0.members)
            }
            proxyNodes = ["US 01": .init(name: "US 01", type: "VLESS", delay: 168), "US 02": .init(name: "US 02", type: "Trojan", delay: 191)]
            return
        }
        guard ProxyTableFixture.enabled else { fatalError("Offline preview must never call the core") }
        if proxyGroups.isEmpty {
            proxyGroups = ProxyTableFixture.groups
            proxyNodes = Dictionary(uniqueKeysWithValues: ProxyTableFixture.nodes.map { ($0.name, $0) })
        }
    }
    func selectProxy(group: String, proxy: String) async throws { fatalError("Offline selection must be disabled") }
    func testProxyDelay(name: String) async throws -> Int {
        guard ProxyTableFixture.enabled else { fatalError("Offline latency testing must be disabled") }
        testingProxyNames.insert(name)
        defer { testingProxyNames.remove(name) }
        try await Task.sleep(for: .milliseconds(200))
        proxyNodes[name]?.delay = 86
        return 86
    }
}
@MainActor final class ClashViewModel: ObservableObject {
    @Published var appliedProfileRevision = ""
    @Published var runtimeState = "stopped"
    @Published var isRunning = ProxyTableFixture.enabled
    @Published var isToggling = false
    func start() async { fatalError("Preview must not start a core") }
}
struct PreviewProfile {
    let id = UUID()
    let path: URL?
    let lastUpdated: Date? = Date()
}
@MainActor final class ProfileService: ObservableObject {
    static let shared = ProfileService()
    var activeProfileID: UUID? { activeProfile?.id }
    func createResourceWorkspace() throws {}
    @Published var activeProfile: PreviewProfile?
    @Published private var choices: [String: String] = [:]
    var activeProfileRevision: String { activeProfile?.id.uuidString ?? "" }
    func savedNode(group: String) -> String? { choices[group] }
    func clearNodeSelection(group: ProxyGroup) async throws {
        choices.removeValue(forKey: group.name)
        if ProxyTableFixture.enabled, let index = ClashController.shared.proxyGroups.firstIndex(where: { $0.name == group.name }) {
            ClashController.shared.proxyGroups[index].fixed = nil
        }
    }
    func selectNode(group: ProxyGroup, node: String) async throws {
        choices[group.name] = node
        if ProxyTableFixture.enabled, let index = ClashController.shared.proxyGroups.firstIndex(where: { $0.name == group.name }) {
            ClashController.shared.proxyGroups[index].now = node
            if group.supportsAutomaticSelection { ClashController.shared.proxyGroups[index].fixed = node }
        }
    }
    init() {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("ares-offline-preview-\(UUID()).yaml")
        let nodes = (1...32).map { "  - {name: Sample \($0), type: vless, server: example.invalid, port: 443}" }.joined(separator: "\n")
        let members = (1...32).map { "Sample \($0)" }.joined(separator: ", ")
        try! "proxies:\n\(nodes)\nproxy-groups:\n  - {name: Select, type: select, proxies: [\(members)]}\n  - {name: Auto, type: url-test, proxies: [\(members)]}".write(to: path, atomically: true, encoding: .utf8)
        if ProxyTableFixture.enabled {
            let document: [String: Any] = [
                "proxies": ProxyTableFixture.nodes.map { ["name": $0.name, "type": $0.type.lowercased(), "server": "example.invalid", "port": 443] as [String: Any] },
                "proxy-groups": ProxyTableFixture.groups.filter { $0.name != "GLOBAL" }.map { ["name": $0.name, "type": ["Selector": "select", "URLTest": "url-test", "Fallback": "fallback", "LoadBalance": "load-balance"][$0.type]!, "proxies": $0.all] as [String: Any] }
            ]
            try! JSONSerialization.data(withJSONObject: document).write(to: path)
        }
        activeProfile = PreviewProfile(path: path)
    }
    isolated deinit { if let path = activeProfile?.path { try? FileManager.default.removeItem(at: path) } }
}
@MainActor final class AppState: ObservableObject {
    enum NavigationItem { case policies, scenes, applications, resources }
    var selection = NavigationItem.policies
    var showNodeProvidersOnEntry = false
    @Published var currentMode: ClashConfig.Mode = .rule
    var animationsEnabled = false
    var isForeground = true
    var isPerformingNetworkOperation = false
    func setMode(_ mode: ClashConfig.Mode) async { currentMode = mode }
    static let shared = AppState()
    var lastOperationError: String?
    func beginOperation(_ message: String) -> Bool { true }
    func finishOperation(error: String?) {}
    func reportError(_ message: String) { assertionFailure(message) }
}
@MainActor enum PolicyGroupService {
    struct Snapshot {
        let revision: String
        let storageKey: String
        let stored: String
        let inherited: [PolicyConfiguration.Group]
        let effective: [PolicyConfiguration.Group]
        var source = "{}"
        var localRules = ""
        var usage: PolicyUsage.Document? = nil
    }
    static let fixture = """
    proxies:
      - {name: US 01, type: vless, server: example.invalid, port: 443}
      - {name: US 02, type: trojan, server: example.invalid, port: 443}
    proxy-groups:
      - {name: Route, type: select, proxies: [Automatic, Fallback, Balance, DIRECT]}
      - {name: Automatic, type: url-test, proxies: [US 01, US 02], interval: 300, timeout: 5000, tolerance: 50}
      - {name: Fallback, type: fallback, proxies: [US 02, US 01], interval: 300}
      - {name: Balance, type: load-balance, proxies: [US 01, US 02]}
    rules:
      - DOMAIN-SUFFIX,example.test,Route
    """
    static var stored = "{}"
    static var localRules = "PROCESS-PATH,/Applications/Browser.app/Contents/MacOS/Browser,Automatic"
    static var canReadRuntime: Bool { CommandLine.arguments.contains("--policies") || CommandLine.arguments.contains("--managed") }
    static func load() async throws -> Snapshot {
        let base = CommandLine.arguments.contains("--managed") ? try ManagedResources.apply(source: ManagedWorkspaceService.source, draft: ManagedWorkspaceService.saved.resources) : fixture
        let source = try PolicyConfiguration.preview(source: base, overrides: stored)
        return Snapshot(revision: ProfileService.shared.activeProfileRevision, storageKey: "unused", stored: stored,
                        inherited: try PolicyConfiguration.read(base), effective: try PolicyConfiguration.read(source),
                        source: base, localRules: localRules, usage: try PolicyUsage.read(source: source, localRules: localRules))
    }
    static func apply(_ text: String, snapshot: Snapshot, localRules: String? = nil) async -> Bool {
        guard snapshot.stored == stored, (try? PolicyConfiguration.apply(source: snapshot.source, overrides: text)) != nil else { return false }
        stored = text
        if let localRules { Self.localRules = localRules }
        return true
    }
}
@MainActor enum DNSSettingsService {
    struct Snapshot {
        let revision: String
        let storageKey: String
        let stored: String
        let inherited: [String: String]
        let effective: [String: String]
        let sources: [String: String]
    }
    static var canReadRuntime: Bool { true }
    static func load() async throws -> Snapshot {
        let values = ["nameserver-policy": "'+.internal.test': [192.0.2.53]", "enhanced-mode": "fake-ip", "respect-rules": "false"]
        return Snapshot(revision: "preview", storageKey: "unused", stored: "{}", inherited: values, effective: values, sources: values.mapValues { _ in "Subscription" })
    }
    static func apply(_ text: String, snapshot: Snapshot) async -> Bool { false }
}
@MainActor enum EgressSettingsService {
    struct Snapshot {
        let revision: String
        let storageKey: String
        let stored: String
        let inherited: EgressConfiguration.Document
        let effective: EgressConfiguration.Document
    }
    static func load() async throws -> Snapshot {
        let document = try EgressConfiguration.read("proxies: [{name: Entry, type: http}, {name: Exit, type: vless, dialer-proxy: Entry}]")
        return Snapshot(revision: "preview", storageKey: "unused", stored: EgressConfiguration.empty, inherited: document, effective: document)
    }
    static func apply(_ text: String, snapshot: Snapshot) async -> Bool { false }
}
@MainActor enum SceneCatalogService {
    struct Catalog { let groups: [ProxyGroup]; let live: Bool; let revision: String }
    static func load() async throws -> Catalog {
        .init(groups: [.init(name: "Select", type: "Selector", all: ["Tokyo", "Singapore", "Auto"])], live: true, revision: "preview")
    }
}
@MainActor enum ScenarioService {
    struct Context { let profileID: UUID; let revision: String; let settings: ScenarioSettings }
    struct Review: Identifiable {
        let id = UUID()
        let name: String
        let context: Context
        let target: ScenarioSettings
        let sourceChanged: Bool
        let isUndo: Bool
        var sceneID: UUID? = nil
        var changes: [ScenarioSettings.Difference] { target.differences(from: context.settings) }
    }
    static let id = UUID()
    static let browserRule = "PROCESS-PATH,/Applications/Browser.app/Contents/MacOS/Browser,United States"
    static var settings = ScenarioSettings(localRules: nil, dns: nil, policy: ##"{"United States":{"_create":"true","type":"select","proxies":"[\"US 01\"]"}}"##, egress: nil, mode: "rule", selections: [:])
    static let hasVerifiedRuntime = true
    static var previous: ScenarioSettings?
    static var entries: [SceneExecution] = []
    static var scenarios: [ManualScenario] = {
        let baseline = ScenarioSettings(localRules: nil, dns: nil, policy: nil, egress: nil)
        if CommandLine.arguments.contains("--scenes-empty") { return [] }
        if CommandLine.arguments.contains("--scroll-preview") {
            let rules = (1...80).map { "DOMAIN,fixture-\($0).test,DIRECT" }.joined(separator: "\n")
            return try! (1...40).map { try ManualScenario(name: "Office \($0)", profileID: id, sourceRevision: "preview", settings: .init(localRules: rules, dns: "{}", policy: nil, egress: nil)) }
        }
        var us = baseline
        us.localRules = browserRule
        return try! [ManualScenario(name: "Daily", profileID: id, sourceRevision: "preview", settings: baseline.scoped(to: [.rules])),
                     ManualScenario(name: "US Browser", profileID: id, sourceRevision: "preview", settings: us.scoped(to: [.rules])),
                     ManualScenario(name: "Old Snapshot", profileID: id, sourceRevision: "old", settings: baseline)]
    }()
    static func history() throws -> [SceneExecution] { entries }
    static func context() throws -> Context { Context(profileID: id, revision: "preview", settings: settings) }
    static func list() throws -> [ManualScenario] { scenarios }
    static func save(name: String, sections: Set<ScenarioSettings.Section>, expected: Context) throws -> ManualScenario {
        let scene = try ManualScenario(name: name, profileID: id, sourceRevision: expected.revision, settings: expected.settings.scoped(to: sections))
        scenarios.append(scene)
        return scene
    }
    static func remove(_ scenario: ManualScenario) throws { scenarios.removeAll { $0.id == scenario.id } }
    static func update(_ original: ManualScenario, name: String, settings: ScenarioSettings, expected: Context, trigger: SceneTrigger? = nil) throws {
        guard let index = scenarios.firstIndex(of: original) else { throw CancellationError() }
        var item = try original.edited(name: name, settings: settings)
        item.trigger = trigger
        scenarios[index] = item
    }
    static func review(_ scenario: ManualScenario) throws -> Review {
        Review(name: scenario.name, context: try context(), target: scenario.settings.resolved(from: settings),
               sourceChanged: (scenario.validatedRevision ?? scenario.sourceRevision) != "preview", isUndo: false, sceneID: scenario.id)
    }
    static func undoReview() -> Review? {
        guard let previous, let context = try? context() else { return nil }
        return .init(name: "Undo Last Switch", context: context, target: previous, sourceChanged: false, isUndo: true)
    }
    static func apply(_ review: Review) async -> Bool {
        previous = review.isUndo ? nil : settings
        settings = review.target
        entries.insert(.init(sceneID: review.sceneID, name: review.name, automatic: false, result: "Applied and verified", sections: review.changes.map(\.id)), at: 0)
        return true
    }
}
@MainActor final class SceneAutomationService: ObservableObject {
    static let shared = SceneAutomationService()
    @Published var enabled = false
    @Published var paused = false
    @Published var status = "Automatic switching is off"
    var environment = SceneEnvironment(available: true, kind: "wifi", interface: "en0", expensive: false, constrained: false)
    var rows: [SceneMatcher.Row] { [.init(id: UUID(), name: "Office", priority: 10, reason: "All conditions match", matches: true)] }
    func start() {}
    func setEnabled(_ value: Bool) { enabled = value }
    func pause() { paused = true }
    func resume() { paused = false }
}
@MainActor enum ActivityDiagnosticsService {
    enum Destination: Equatable, Identifiable {
        var id: String { String(describing: self) }
        case configuration, policies, nodes(String?), rules(String?), sources(String?), history }
    struct Row: Identifiable { let id: String; let status: String; let detail: String; let attention: Bool; var destination: Destination? = nil }
    struct Snapshot { let capturedAt: Date; let rows: [Row]; var audit: [ConfigurationAudit.Row] = []; var differences: [ConfigurationDiff.Row] = [] }
    static func load() async throws -> Snapshot {
        Snapshot(capturedAt: Date(), rows: [
            Row(id: "Saved configuration", status: "Different", detail: "One structural difference from verified launch.", attention: true, destination: .configuration),
            Row(id: "Nodes · Sample Resource", status: "Read", detail: "32 nodes · 28 measured · Historical measurements, not a live connectivity test.", attention: false, destination: .nodes("Sample Resource")),
            Row(id: "Rules · Sample Rules", status: "Read", detail: "128 rules · domain · 2 configured references.", attention: false, destination: .rules("Sample Rules")),
            Row(id: "Policy membership", status: "No static issues", detail: "4 groups · 32 member references", attention: false, destination: .policies),
            Row(id: "Last nodes operation · Sample Resource", status: "Unconfirmed", detail: "Update · The core may have completed the request. Read current metadata before retrying.", attention: true, destination: .history)])
    }
}
struct RuleSourcesView: View { var provider: String? = nil; var body: some View { Text("Inert rule sources preview") } }
@main struct SubscriptionPreview: App {
    @State private var showingSettings = false
    @Environment(\.openWindow) private var openWindow
    @StateObject private var controller = ClashController.shared
    @StateObject private var profiles = ProfileService()
    @StateObject private var runtime = ClashViewModel()
    var body: some Scene {
        WindowGroup("Ares · Offline subscription preview", id: CommandLine.arguments.contains("--table-compact-check") ? "table-compact-check" : CommandLine.arguments.contains("--compact") ? "compact-" + (CommandLine.arguments.dropFirst().first ?? "main") : "main") {
            Group {
                if CommandLine.arguments.contains("--managed") { ManagedResourcesView() }
                else if CommandLine.arguments.contains("--devices") { DevicesView() }
                else if CommandLine.arguments.contains("--topology") { TopologyPageView() }
                else if CommandLine.arguments.contains("--scenes") { ScenariosView(embedded: true) }
                else if CommandLine.arguments.contains("--diagnostics") { ActivityDiagnosticsView().frame(width: 800, height: 520) }
                else if CommandLine.arguments.contains("--quality") { ScrollView { NetworkQualityView(embedded: true) }.toolbar { CollectionTitleToolbar(title: "Quality", count: nil, unit: "") } }
                else if CommandLine.arguments.contains("--apps") { ApplicationRoutingView(embedded: true).toolbar { CollectionTitleToolbar(title: "Applications", count: nil, unit: "") } }
                else if CommandLine.arguments.contains("--egress") { EgressSettingsView().frame(width: 740, height: 560) }
                else if CommandLine.arguments.contains("--dns") { DNSSettingsView().frame(width: 740, height: 540) }
                else if CommandLine.arguments.contains("--resources") { ProxyResourcesView() }
                else if CommandLine.arguments.contains("--policies") { PolicyGroupsView(embedded: true) }
                else { ProxiesView() }
            }
                .scrollIndicators(.never, axes: [.horizontal, .vertical])
                .environmentObject(controller)
                .environmentObject(profiles)
                .environmentObject(runtime)
                .onAppear { if ProxyTableFixture.enabled { runtime.appliedProfileRevision = profiles.activeProfileRevision } }
                .environmentObject(AppState.shared)
                .frame(minWidth: CommandLine.arguments.contains("--compact") ? 680 : CommandLine.arguments.contains("--dns") ? 740 : 1000, minHeight: CommandLine.arguments.contains("--compact") || CommandLine.arguments.contains("--dns") ? 540 : 700)
                .preferredColorScheme(CommandLine.arguments.contains("--dark") ? .dark : nil)
                .frame(width: CommandLine.arguments.contains("--table-compact-check") ? 680 : nil,
                       height: CommandLine.arguments.contains("--table-compact-check") ? 540 : nil)
                .alert("Settings preview", isPresented: $showingSettings) {
                    Button("Done", role: .cancel) { }
                } message: { Text("Native Settings menu action received. No production service is running.") }
        }.defaultSize(width: CommandLine.arguments.contains("--compact") ? 680 : CommandLine.arguments.contains("--dns") ? 740 : 1100, height: CommandLine.arguments.contains("--compact") || CommandLine.arguments.contains("--dns") ? 540 : 760)
        .windowResizability(.contentSize)
        .commands {
            WorkspaceCommands(showSettings: { showingSettings = true }, showMainWindow: { openWindow(id: "main") })
        }
    }
}

@MainActor final class NetworkQualityService: ObservableObject {
    static let shared = NetworkQualityService()
    struct Target: Identifiable { let id: String; let name: String }
    static let targets = [Target(id: "gstatic", name: "Google"), Target(id: "cloudflare", name: "Cloudflare"), Target(id: "github", name: "GitHub")]
    @Published var enabled = true
    @Published var group = "Preview Auto"
    @Published var interval = 60
    @Published var window = NetworkQuality.Window()
    @Published var groups = [ProxyGroup(name: "Preview Auto", type: "URLTest", now: "Sample 1", all: ["Sample 1", "Sample 2"])]
    var status = "Synthetic preview · not production measurements"
    var observedAt: Date? = Date()
    var error: String?
    init() {
        for n in 0..<20 { window.record(.init(date: Date().addingTimeInterval(Double(n - 20) * 60), milliseconds: n == 10 ? nil : 70 + n % 7 * 15, outcome: "Preview fixture"), target: "gstatic") }
        window.observe(.init(path: [group, "Sample 1"], pinned: false, kind: "URLTest"))
        window.observe(.init(path: [group, "Sample 2"], pinned: false, kind: "URLTest"))
    }
    func start() {}
    func readGroups() async {}
    func setEnabled(_ value: Bool) { enabled = value }
    func configure(group: String, interval: Int) { self.group = group; self.interval = interval }
    func reset() { window = .init() }
    func select(member: String) async {}
    func resumeAutomatic(group: String) async {}
}
@MainActor enum ApplicationRoutingService {
    static var verificationSince: [String: Date] = [:]
    static var rules = CommandLine.arguments.contains("--apps-empty") ? "" : "PROCESS-PATH,/Applications/Safari.app/Contents/MacOS/Safari,Automatic\nPROCESS-PATH,/Applications/Mail.app/Contents/MacOS/Mail,DIRECT\nPROCESS-PATH,/Applications/Terminal.app/Contents/MacOS/Terminal,REJECT"
    struct Snapshot {
        let policy: PolicyGroupService.Snapshot
        let rules: String
        let evidence: [String]
        let evidenceSource: String
        let targets: [String]
    }
    struct Undo { let previous: String; let applied: String; let revision: String }
    static func load() async throws -> Snapshot {
        Snapshot(policy: try await PolicyGroupService.load(), rules: rules, evidence: rules.components(separatedBy: "\n") + ["MATCH,Automatic"], evidenceSource: "Synthetic preview", targets: ["DIRECT", "REJECT", "Automatic"])
    }
    static func apply(paths: [String], target: String?, snapshot: Snapshot) async throws -> Undo? {
        let previous = rules
        rules = try ApplicationRouting.replacing(rules, paths: paths, target: target)
        for path in paths { verificationSince[path] = Date() }
        return .init(previous: previous, applied: rules, revision: "preview")
    }
    static func undo(_ undo: Undo) async -> Bool {
        guard rules == undo.applied else { return false }
        rules = undo.previous
        let previous = ApplicationRouting.localRoutes(in: undo.previous)
        let applied = ApplicationRouting.localRoutes(in: undo.applied)
        for path in Set(previous.keys).union(applied.keys) where previous[path] != applied[path] { verificationSince[path] = Date() }
        return true
    }
    static func connections() async throws -> [Connection] {
        let fixture: [(String, String, String)] = [
            ("/Applications/Safari.app/Contents/MacOS/Safari", "ProcessPath", "Automatic"),
            ("/Applications/Mail.app/Contents/MacOS/Mail", "Match", "Automatic"),
            ("/Applications/Safari.app/Contents/Frameworks/WebKit Helper.app/Contents/MacOS/WebKit Helper", "Match", "Automatic"),
            ("/Applications/Notes.app/Contents/MacOS/Notes", "Match", "DIRECT")]
        return fixture.enumerated().map { index, item in
            Connection(id: "preview-\(index)", metadata: .init(network: "tcp", type: "HTTP", sourceIP: "127.0.0.1", destinationIP: "192.0.2.10", sourcePort: "5000", destinationPort: "443", host: "example.test", processPath: item.0), upload: 120, download: 240, start: Date().addingTimeInterval(-60), chains: [item.2], rule: item.1, rulePayload: item.0)
        }
    }
}

@MainActor enum ManagedWorkspaceService {
    struct Document: Equatable { var resources = ManagedResources.Draft(); var devices: [DeviceAccess.Device] = [] }
    struct Snapshot {
        let revision: String
        let document: Document
        let source: String
        var targets: [String] { ["DIRECT", "Automatic", "Work"] }
    }
    static var saved = Document(devices: [.init(name: "Phone", enabled: true, address: "192.0.2.10", port: 10810, username: "phone", password: "preview-only-credential", target: "Automatic"), .init(name: "Tablet", username: "tablet", password: "preview-only-credential")])
    static func read(_ id: UUID?) throws -> Document { saved }
    static let source = """
    proxies: [{name: Personal, type: vless, server: example.invalid, port: 443, uuid: 11111111-1111-1111-1111-111111111111, tls: true}]
    proxy-providers: {Work: {type: http, url: 'https://example.invalid/nodes', interval: 3600}}
    proxy-groups: [{name: Outbound, type: select, proxies: [Personal, DIRECT]}]
    """
    static func load() async throws -> Snapshot {
        Snapshot(revision: ProfileService.shared.activeProfileRevision, document: saved, source: source)
    }
    static func apply(_ document: Document, snapshot: Snapshot) async throws { saved = document }
}
