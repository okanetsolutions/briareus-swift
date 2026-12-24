// The state behind Smart home (SmartHomeScreen.swift): the user's Home Assistant as the server relays it. It is one for the
// app, kept when the screen goes: a command on its way, one whose outcome is unknown and a cooldown outlive it. One command
// is sent at a time and never again on its own; the rules are Core's (HomeAssistantLogic.swift).
import Combine
import Foundation

@MainActor
final class SmartHomeModel: ObservableObject {
    static let shared = SmartHomeModel()

    enum Tab: Hashable { case devices, actions, events }
    /// What came of the last command.
    struct Outcome {
        var message: String
        var accepted: Bool
        /// The devices whose state changed while it ran, and the data it answered with.
        var changed: [HomeEntity] = []
        var response: String?
    }

    @Published var tab = Tab.devices
    @Published private(set) var link: HomeAssistant.Link?
    @Published private(set) var entities: [HomeEntity]?
    @Published private(set) var actions: [HomeAction]?
    @Published private(set) var error: String?
    /// The domain and the words the lists are narrowed to.
    @Published var domain: String?
    @Published var query = ""
    /// The device whose attributes are open, which an action picked next starts from.
    @Published private(set) var openID: String?

    @Published private(set) var action: HomeAction?
    @Published var actionData = "{}"
    @Published var wantsResponse = false
    @Published var eventType = ""
    @Published var eventData = "{}"

    @Published private(set) var sending = false
    /// The last command may have gone through: no other is sent until the devices have been read.
    @Published private(set) var uncertain = false
    @Published private(set) var outcome: Outcome?

    /// Goes up when a command starts and on signing out: a read begun before is dropped, as it may show the old state.
    private var epoch = 0
    /// The epoch of the read on its way.
    private var reading: Int?
    /// The actions are those of the Home Assistant connected now, as far as this visit knows; those shown stay meanwhile.
    private var actionsRead = false
    /// The server's Retry-After, which Refresh waits for too.
    private var heldUntil = Date.distantPast
    private var signOut: AnyCancellable?

    private init() {
        signOut = Store.shared.$client.map { $0 != nil }.removeDuplicates().dropFirst().sink { connected in
            guard !connected else { return }
            MainActor.assumeIsolated { SmartHomeModel.shared.reset() }
        }
    }

    static var offered: Bool { Store.shared.supports("home_assistant") }
    var tabs: [(Tab, String)] {
        var tabs = [(Tab.devices, "Devices")]
        if Store.shared.supports("home_assistant_services") { tabs.append((.actions, "Actions")) }
        if firesEvents { tabs.append((.events, "Events")) }
        return tabs
    }
    var runsActions: Bool { Store.shared.supports("home_assistant_action") }
    private var firesEvents: Bool { Store.shared.supports("home_assistant_event") }
    var connects: Bool { Store.shared.supports("connect_home_assistant") }

    var shownEntities: [HomeEntity] { HomeAssistant.matching(entities ?? [], domain: domain, query: query) }
    var shownActions: [HomeAction] { HomeAction.matching(actions ?? [], domain: domain, query: query) }
    /// The domains of the list on show.
    var domains: [String] { tab == .actions ? Set((actions ?? []).map(\.domain)).sorted() : HomeAssistant.domains(entities ?? []) }

    private func reset() {
        epoch += 1; heldUntil = .distantPast
        tab = .devices; link = nil; entities = nil; actions = nil; actionsRead = false; error = nil
        domain = nil; query = ""; openID = nil
        action = nil; actionData = "{}"; wantsResponse = false; eventType = ""; eventData = "{}"
        sending = false; uncertain = false; outcome = nil
    }

    // MARK: Reading

    /// Follows the devices while the page is on show. The actions are read once per visit: another Home Assistant may have
    /// been connected since the last.
    func follow() async {
        actionsRead = false
        await poll(every: 10) { await self.load() }
    }
    /// Everything again, the actions included.
    func refresh() { actionsRead = false; Task { await load() } }

    /// The connection, the devices and, once per visit, the actions; one read at a time and none while a command runs.
    @discardableResult
    func load() async -> APIError? {
        guard Self.offered, !sending, reading != epoch, Date() >= heldUntil else { return nil }
        let mine = epoch
        reading = mine
        defer { if reading == mine { reading = nil } }

        let status = await boardCall("home_assistant")
        guard mine == epoch else { return nil }
        guard let connection = status.value else { return failed(status.error) }
        link = .init(connection)
        guard link == .connected else { entities = nil; error = nil; return nil }

        let read = await boardCall("home_assistant_entities")
        guard mine == epoch else { return nil }
        guard let devices = read.value.flatMap(HomeAssistant.entities) else { return failed(read.error ?? APIError(.nonJSON)) }
        if entities != devices { entities = devices }
        uncertain = false
        if !actionsRead, Store.shared.supports("home_assistant_services") {
            // Marked before they are asked for, so a visit or a refresh that begins meanwhile has them read again.
            actionsRead = true
            let services = await boardCall("home_assistant_services")
            guard mine == epoch else { actionsRead = false; return nil }
            guard let offered = services.value.flatMap(HomeAction.parse) else {
                actionsRead = false
                return failed(services.error ?? APIError(.nonJSON))
            }
            if actions != offered { actions = offered }
            // The form of an action this Home Assistant does not have goes.
            if let action, !offered.contains(where: { $0.id == action.id }) { self.action = nil }
        }
        if error != nil { error = nil }
        return nil
    }
    private func failed(_ e: APIError?) -> APIError? {
        guard let e, e.kind != .cancelled else { return nil }
        if let wait = e.retryAfter, wait > 0 { heldUntil = Date().addingTimeInterval(wait) }
        error = e.description
        return e
    }

    // MARK: Picking

    func show(_ tab: Tab) {
        guard tab != self.tab else { return }
        self.tab = tab
        query = ""
        // A domain the other list may not have.
        if let domain, !domains.contains(domain) { self.domain = nil }
    }
    func toggle(_ entity: HomeEntity) { openID = openID == entity.id ? nil : entity.id }
    /// The actions of a device's domain, which start from it.
    func showActions(for entity: HomeEntity) {
        guard !sending else { return }
        show(.actions)
        openID = entity.id; action = nil
        domain = domains.contains(entity.domain) ? entity.domain : nil
    }
    /// The form for an action, or its list again with nil.
    func pick(_ action: HomeAction?) {
        guard !sending else { return }
        self.action = action
        guard let action else { return }
        wantsResponse = action.response == .required
        actionData = HomeAssistant.draft(for: entities?.first { $0.id == openID })
    }

    // MARK: Commands

    private var mayWrite: Bool { link == .connected && !sending && !uncertain }
    var canRun: Bool { mayWrite && runsActions && action != nil && HomeAssistant.data(actionData) != nil }
    var canFire: Bool { mayWrite && firesEvents && !eventType.cTrimmed.isEmpty && HomeAssistant.data(eventData) != nil }

    func run() {
        guard canRun, let action, let data = HomeAssistant.data(actionData) else { return }
        send("home_assistant_action", action.arguments(data: data, wantsResponse: wantsResponse)) { answer in
            HomeAssistant.receipt(answer).map {
                Outcome(message: HomeAssistant.actionAccepted, accepted: true, changed: $0.changed, response: $0.response)
            }
        }
    }
    func fire() {
        guard canFire, let data = HomeAssistant.data(eventData) else { return }
        send("home_assistant_event", ["type": .string(eventType.cTrimmed), "data": data]) { answer in
            answer["ok"].is(true) ? Outcome(message: HomeAssistant.eventAccepted, accepted: true) : nil
        }
    }
    /// One command, then the devices as they are. Only a refusal says for sure that nothing happened.
    private func send(_ call: String, _ arguments: JSON, receipt: @escaping (JSON) -> Outcome?) {
        epoch += 1
        let mine = epoch
        sending = true; outcome = nil
        Task {
            let result = await boardCall(call, arguments, timeout: 60)
            guard mine == epoch else { return }
            sending = false
            if let accepted = result.value.flatMap(receipt) { outcome = accepted } else {
                let refused = result.error?.isRefusal == true
                uncertain = !refused
                let reason = (result.error ?? APIError(.nonJSON)).description
                outcome = Outcome(message: refused ? reason : "\(reason) \(HomeAssistant.outcomeUnknown)", accepted: false)
            }
            await load()
        }
    }
}
