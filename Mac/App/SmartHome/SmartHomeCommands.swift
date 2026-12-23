// What Smart home sends: an action with its data, an event for the automations that listen for it, and what came of the
// last one. Nothing is sent twice: after an outcome that is not known the devices are read first (SmartHomeModel.swift).
import SwiftUI

/// What came of the last command: the devices it changed and its own data, or why it failed.
struct SmartHomeOutcomeView: View {
    @ObservedObject var model: SmartHomeModel

    var body: some View {
        if let outcome = model.outcome {
            if outcome.accepted {
                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(outcome.message).font(Theme.footnote).foregroundStyle(Theme.ok).fixedSize(horizontal: false, vertical: true)
                        ForEach(outcome.changed) { LabeledRow(label: $0.name, value: $0.state) }
                        if let response = outcome.response {
                            Text(response).font(Theme.monoSmall).foregroundStyle(Theme.ink).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } else { NoticeBox(message: outcome.message) }
        }
        if model.uncertain {
            Button("Read the devices") { Task { await model.load() } }.dashButton(.bordered)
        }
    }
}

/// The actions Home Assistant offers, or the form of the one picked.
struct SmartHomeActions: View {
    @ObservedObject var model: SmartHomeModel

    var body: some View {
        if let action = model.action { SmartHomeActionForm(model: model, action: action) } else {
            SmartHomeFilter(model: model, prompt: "Search actions")
            let shown = model.shownActions
            if model.actions == nil {
                if model.error == nil { LoadingNote(text: "Reading the actions\u{2026}") }
            } else if shown.isEmpty { EmptyNote(title: "No actions match.") }
            ForEach(shown) { action in
                Button { model.pick(action) } label: {
                    Card(padding: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            SmartHomeName(name: action.name, id: action.id)
                            if let about = action.description {
                                Text(about).font(Theme.caption).foregroundStyle(Theme.muted).lineLimit(2).multilineTextAlignment(.leading)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).handCursor()
            }
        }
    }
}

private struct SmartHomeActionForm: View {
    @ObservedObject var model: SmartHomeModel
    let action: HomeAction

    var body: some View {
        Button("\u{2039} All actions") { model.pick(nil) }.dashButton(.plain).disabled(model.sending)
        SmartHomeName(name: action.name, id: action.id)
        if let about = action.description { SettingsHint(text: about) }
        if !action.fields.isEmpty { SettingsHint(text: "Takes: \(action.fields.joined(separator: ", "))") }
        SmartHomeDataBox(text: $model.actionData, hint: "What the action works on and how, such as {\"entity_id\": \"light.kitchen\"}.", enabled: !model.sending)
        if action.response == .optional {
            SettingsCheck(label: "Ask for the data it answers with", on: model.wantsResponse) { model.wantsResponse.toggle() }
                .disabled(model.sending)
        }
        if model.runsActions {
            Button(model.sending ? "Sending\u{2026}" : "Run action") { model.run() }.dashButton(.prominent).disabled(!model.canRun)
        } else { EmptyNote(title: "Running an action needs Manage access.") }
    }
}

struct SmartHomeEventForm: View {
    @ObservedObject var model: SmartHomeModel

    var body: some View {
        SettingsHint(text: "Fires an event that your automations listen for.")
        TextField("Event type", text: $model.eventType).dashField().disabled(model.sending)
        SmartHomeDataBox(text: $model.eventData, hint: "What the automation reads from the event.", enabled: !model.sending)
        Button(model.sending ? "Sending\u{2026}" : "Fire event") { model.fire() }.dashButton(.prominent).disabled(!model.canFire)
    }
}

/// The box a command's data is typed in, and why it cannot be sent as it stands.
private struct SmartHomeDataBox: View {
    @Binding var text: String
    let hint: String
    let enabled: Bool
    @FocusState private var focus: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsFieldBox(def: SettingsField(key: nil, kind: .area, label: "Data (JSON)", hint: hint, rows: 5, mono: true),
                             text: $text, enabled: enabled, focus: $focus, key: true)
            if HomeAssistant.data(text) == nil { Notice(message: "The data must be a JSON object.") }
        }
    }
}
