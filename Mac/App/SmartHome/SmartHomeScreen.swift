// Smart home: the user's own Home Assistant through the server. Its devices and their states, read again while the page is
// on show, and beside them the actions it offers and the events its automations listen for (SmartHomeCommands.swift).
import SwiftUI

struct SmartHomeScreen: View {
    @ObservedObject private var model = SmartHomeModel.shared

    var body: some View {
        VStack(spacing: 0) {
            PaneHeader(title: "Smart home", buttons: [HeaderButton(glyph: "arrow.clockwise", tip: "Refresh") { model.refresh() }])
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if SmartHomeModel.offered { content }
                    else { EmptyNote(title: "Smart home is unavailable on this server or for this token.") }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(Theme.paneMargin)
            }
        }
        .task { await model.follow() }
        .onReceive(NotificationCenter.default.publisher(for: .refreshScreen)) { _ in model.refresh() }
    }

    @ViewBuilder private var content: some View {
        if let error = model.error { NoticeBox(message: error) }
        switch model.link {
        case nil: if model.error == nil { LoadingNote(text: "Asking Home Assistant\u{2026}") }
        case .unconfigured?: unconfigured
        case .disconnected?: EmptyNote(title: "Home Assistant does not answer.", detail: "Check its address and access token.")
        case .connected?:
            BoardTabStrip(labels: model.tabs, active: model.tab) { model.show($0) }
            SmartHomeOutcomeView(model: model)
            switch model.tab {
            case .devices: SmartHomeDevices(model: model)
            case .actions: SmartHomeActions(model: model)
            case .events: SmartHomeEventForm(model: model)
            }
        }
    }

    @ViewBuilder private var unconfigured: some View {
        EmptyNote(title: "No Home Assistant is connected.")
        if model.connects {
            Button("Connect my Home Assistant") { Navigator.shared.push(.personalConnection(.homeAssistant)) }.dashButton(.prominent)
        }
    }
}

/// The words and the domain a list is narrowed to.
struct SmartHomeFilter: View {
    @ObservedObject var model: SmartHomeModel
    let prompt: String

    var body: some View {
        HStack(spacing: 10) {
            SearchField(prompt, text: $model.query)
            SettingsSelect(text: model.domain ?? "Every domain", action: pickDomain).frame(width: 180)
        }
    }
    private func pickDomain() {
        let domains = model.domains
        let items = [PopupMenu.Item(title: "Every domain", checked: model.domain == nil)]
            + domains.map { PopupMenu.Item(title: $0, checked: model.domain == $0) }
        guard let i = PopupMenu.choose(items) else { return }
        model.domain = i == 0 ? nil : domains[i - 1]
    }
}

private struct SmartHomeDevices: View {
    @ObservedObject var model: SmartHomeModel

    var body: some View {
        SmartHomeFilter(model: model, prompt: "Search devices")
        let shown = model.shownEntities
        if model.entities == nil {
            if model.error == nil { LoadingNote(text: "Reading the devices\u{2026}") }
        } else if shown.isEmpty { EmptyNote(title: "No devices match.") }
        ForEach(shown) { entity in
            SmartHomeDeviceRow(entity: entity, open: model.openID == entity.id,
                               act: model.runsActions ? { model.showActions(for: entity) } : nil) { model.toggle(entity) }
        }
    }
}

/// A device and its state; open, its attributes and the way to its actions.
private struct SmartHomeDeviceRow: View {
    let entity: HomeEntity
    let open: Bool
    let act: (() -> Void)?
    let toggle: () -> Void

    var body: some View {
        Card(padding: 10) {
            VStack(alignment: .leading, spacing: 10) {
                Button(action: toggle) {
                    HStack(spacing: 12) {
                        SmartHomeName(name: entity.name, id: entity.id)
                        Spacer(minLength: 0)
                        Text(entity.state).font(Theme.footnote).foregroundStyle(entity.isKnown ? Theme.ink : Theme.muted).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).handCursor()
                if open {
                    Text(entity.attributes.serialized(pretty: true)).font(Theme.monoSmall).foregroundStyle(Theme.muted)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    if let act { Button("Run an action\u{2026}", action: act).dashButton(.bordered) }
                }
            }
        }
    }
}

/// A name over the id Home Assistant knows it by.
struct SmartHomeName: View {
    let name: String
    let id: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(Theme.footnoteSemibold).foregroundStyle(Theme.ink).lineLimit(1)
            Text(id).font(Theme.monoCaption2).foregroundStyle(Theme.muted).lineLimit(1).truncationMode(.middle)
        }
    }
}
