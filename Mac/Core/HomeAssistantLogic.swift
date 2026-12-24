// The user's own Home Assistant as the server relays it (`/home-assistant`): its entities, the actions it offers and the
// events its automations listen for. An action or event is sent once and never again on its own: whether a lost answer
// went through is known only by reading the devices. No UI here.
import Foundation

struct HomeEntity: Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var state: String
    /// Its attributes, for the entity open on the page.
    var attributes: JSON

    init?(_ j: JSON) {
        guard let id = j["id"].nonEmpty else { return nil }
        self.id = id
        name = j["name"].nonEmpty ?? id
        state = j["state"].nonEmpty ?? "unknown"
        attributes = j["attributes"]
    }
    /// "light" of `light.kitchen`.
    var domain: String { String(id.prefix { $0 != "." }) }
    /// Home Assistant can tell its state now.
    var isKnown: Bool { state != "unknown" && state != "unavailable" }
}

/// An action of a domain, such as `light.turn_on`.
struct HomeAction: Equatable, Sendable, Identifiable {
    var domain: String
    var service: String
    var name: String
    var description: String?
    /// The names of the data fields it describes.
    var fields: [String]
    /// It answers with data of its own: never, when asked, or always.
    enum Response: Equatable, Sendable { case none, optional, required }
    var response: Response
    var id: String { "\(domain).\(service)" }

    init(domain: String, service: String, _ j: JSON) {
        self.domain = domain; self.service = service
        name = j["name"].nonEmpty ?? service.replacingOccurrences(of: "_", with: " ")
        description = j["description"].nonEmpty
        fields = j["fields"].keys
        response = !j["response"].isObject ? .none : j["response"]["optional"].is(true) ? .optional : .required
    }
    /// What `home_assistant_action` takes. Data of its own is asked for only from an action that has some: Home Assistant
    /// refuses the request otherwise, as it does one that must answer with data and is not asked to.
    func arguments(data: JSON, wantsResponse: Bool) -> JSON {
        let asks = response == .required || response == .optional && wantsResponse
        return ["domain": .string(domain), "service": .string(service), "returnResponse": asks ? 1 : 0, "data": data]
    }
    /// The actions a domain (nil is every one) and the words typed leave.
    static func matching(_ actions: [HomeAction], domain: String?, query: String) -> [HomeAction] {
        actions.filter { (domain == nil || $0.domain == domain) && HomeAssistant.contains(query, in: "\($0.name)\n\($0.id)") }
    }
    /// Every action the `home_assistant_services` answer lists, by domain; nil when it is not one.
    static func parse(_ answer: JSON) -> [HomeAction]? {
        answer["services"].array.map { domains in
            domains.flatMap { row -> [HomeAction] in
                guard let domain = row["domain"].nonEmpty else { return [] }
                return row["services"].keys.map { HomeAction(domain: domain, service: $0, row["services"][$0]) }
            }
        }
    }
}

enum HomeAssistant {
    /// Whether the server has a Home Assistant for this user, and it answers.
    enum Link: Equatable, Sendable {
        case unconfigured, disconnected, connected
        init(_ answer: JSON) {
            self = !answer["configured"].is(true) ? .unconfigured : answer["connected"].is(true) ? .connected : .disconnected
        }
    }

    /// The `home_assistant_entities` answer, by name; nil when it is not one.
    static func entities(_ answer: JSON) -> [HomeEntity]? {
        answer["entities"].array.map { rows in
            rows.compactMap(HomeEntity.init).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }
    /// The entities a domain (nil is every one) and the words typed leave.
    static func matching(_ entities: [HomeEntity], domain: String?, query: String) -> [HomeEntity] {
        entities.filter { (domain == nil || $0.domain == domain) && contains(query, in: "\($0.name)\n\($0.id)") }
    }
    /// Every word typed is somewhere in the text, whatever its case.
    static func contains(_ query: String, in text: String) -> Bool {
        let text = text.lowercased()
        return query.lowercased().split(whereSeparator: \.isWhitespace).allSatisfy { text.contains($0) }
    }
    static func domains(_ entities: [HomeEntity]) -> [String] { Set(entities.map(\.domain)).sorted() }

    /// The data typed for an action or event; nil unless it is a JSON object. Blank text is an empty one.
    static func data(_ text: String) -> JSON? {
        if text.cTrimmed.isEmpty { return [:] }
        guard let data = JSON.parse(text), data.isObject else { return nil }
        return data
    }
    /// The data an action starts from: the entity picked, when there is one.
    static func draft(for entity: HomeEntity?) -> String {
        entity.map { (["entity_id": .string($0.id)] as JSON).serialized(pretty: true) } ?? "{}"
    }

    /// What an accepted action answered: the devices whose state changed while it ran, and its own data when it was asked
    /// for. Nil when the answer is no receipt, so that the outcome is as unknown as a lost one's.
    static func receipt(_ answer: JSON) -> (changed: [HomeEntity], response: String?)? {
        entities(answer).map { ($0, answer["response"].isNull ? nil : answer["response"].serialized(pretty: true)) }
    }

    /// What the server's yes means: Home Assistant took it, not that a device moved.
    static let actionAccepted = "Action accepted. Check the device's state below: it does not confirm the device finished."
    static let eventAccepted = "Event accepted. It does not confirm that an automation finished."
    static let outcomeUnknown = "It may have gone through. Read the devices before sending another; nothing was sent again."
}
