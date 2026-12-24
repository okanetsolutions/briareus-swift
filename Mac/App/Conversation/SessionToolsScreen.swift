// A conversation's Tools, pushed over it from its header: a side question the agent never sees, the alarms that wake
// the session later, a file published from this Mac for whoever holds its link, and the pull request attached to the
// session by hand (SessionToolsModel.swift).
import SwiftUI

struct SessionToolsScreen: View {
    @StateObject private var model: SessionToolsModel

    init(session: JSON) { _model = StateObject(wrappedValue: SessionToolsModel(session: Session(raw: session))) }

    var body: some View {
        SettingsPage(header: PaneHeader(title: "Tools", subtitle: model.session.displayTitle), unavailable: nil, scrollToken: 0) {
            VStack(alignment: .leading, spacing: 14) {
                if model.asks { SideQuestionCard(model: model) }
                if model.readsAlarms { SessionAlarmsCard(model: model) }
                if model.publishes { SessionFilesCard(model: model) }
                if model.links { SessionPullCard(model: model) }
            }
        }
        .task { await model.loadAlarms() }
        .onReceive(NotificationCenter.default.publisher(for: .refreshScreen)) { _ in Task { await model.loadAlarms() } }
    }
}

/// A card with its heading and a line saying what it is for.
private struct ToolCard<Content: View>: View {
    let title: String
    let about: String
    @ViewBuilder let content: Content

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.footnoteSemibold).foregroundStyle(Theme.ink)
                    Text(about).font(Theme.caption).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
                content
            }
        }
    }
}

private struct SideQuestionCard: View {
    @ObservedObject var model: SessionToolsModel

    var body: some View {
        ToolCard(title: "Side question (/btw)", about: "A paid question about the conversation, answered beside its turn from a copy of it: the agent sees neither half. Only Claude sessions answer one.") {
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Ask about the conversation", text: $model.question, axis: .vertical).lineLimit(1...6).dashField().disabled(model.asking)
                Button(model.asking ? "Asking\u{2026}" : "Ask") { model.ask() }.dashButton(.prominent).disabled(!model.canAsk)
            }
            if let error = model.askError { Notice(message: error) }
            if let answer = model.answer {
                if answer.failed { Notice(message: answer.text) } else { MarkdownView(source: answer.text, size: .footnote) }
            }
        }
    }
}

private struct SessionAlarmsCard: View {
    @ObservedObject var model: SessionToolsModel

    var body: some View {
        ToolCard(title: "Alarms", about: "Wakes the session with an instruction, once or every day. It waits for the turn under way and any question to end, and never reopens a closed session.") {
            if let error = model.alarmsError {
                Notice(message: error)
                Button("Read the alarms again") { Task { await model.loadAlarms() } }.dashButton(.bordered).disabled(model.savingAlarm != nil)
            }
            if let alarms = model.alarms {
                if alarms.isEmpty { Text("No alarms.").font(Theme.footnote).foregroundStyle(Theme.muted) }
                ForEach(alarms) { alarm in row(alarm) }
            } else if model.alarmsError == nil { LoadingNote(text: "Reading the alarms\u{2026}") }
            if model.addsAlarms { form }
        }
    }

    private func row(_ alarm: SessionAlarm) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(alarm.prompt).font(Theme.footnote).foregroundStyle(alarm.enabled ? Theme.ink : Theme.muted).lineLimit(3).help(alarm.prompt)
                Text(alarm.timing()).font(Theme.caption).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            if model.cancelsAlarms {
                Button(model.savingAlarm == alarm.id ? "Cancelling\u{2026}" : "Cancel") { model.cancel(alarm) }
                    .dashButton(.destructive).disabled(model.savingAlarm != nil || model.alarmsUncertain)
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            BoardRule()
            TextField("What to tell the agent", text: $model.draft.prompt, axis: .vertical).lineLimit(2...8).dashField()
            HStack(spacing: 12) {
                Segments(titles: ["Once", "Every day"], selected: model.draft.daily ? 1 : 0, dangerFirst: false) { model.draft.daily = $0 == 1 }
                DatePicker("When", selection: $model.draft.date, displayedComponents: model.draft.daily ? [.hourAndMinute] : [.date, .hourAndMinute])
                    .labelsHidden().fixedSize()
                Spacer(minLength: 0)
                Button(model.savingAlarm == "new" ? "Saving\u{2026}" : "Add alarm") { model.addAlarm() }
                    .dashButton(.prominent).disabled(!model.canAddAlarm)
            }
        }
        .disabled(model.savingAlarm != nil)
    }
}

private struct SessionFilesCard: View {
    @ObservedObject var model: SessionToolsModel

    var body: some View {
        ToolCard(title: "Publish a file", about: "Uploads a file from this Mac to the server. Anyone with the link downloads it without signing in, up to 500 MiB.") {
            if let error = model.publishError { Notice(message: error) }
            ForEach(model.published, id: \.url) { file in
                HStack(spacing: 8) {
                    Text(file.name).font(Theme.footnote).foregroundStyle(Theme.ink).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Button("Copy link") { Clipboard.copy(file.url) }.dashButton(.bordered)
                    Button("Open") { openWebURL(file.url) }.dashButton(.bordered)
                }
            }
            Button(model.publishing.map { "Publishing \($0)\u{2026}" } ?? "Choose a file\u{2026}") { model.publishFile() }
                .dashButton(.bordered).disabled(model.publishing != nil)
        }
    }
}

private struct SessionPullCard: View {
    @ObservedObject var model: SessionToolsModel

    var body: some View {
        ToolCard(title: "Linked pull request", about: "Attaches a pull request to the session, once the server checked that it comes from the session's branch.") {
            if let number = model.session.pullNumber { Text(verbatim: "Attached now: #\(number)").font(Theme.footnote).foregroundStyle(Theme.muted) }
            HStack(spacing: 8) {
                TextField("Number or GitHub address", text: $model.pull).dashField().onSubmit { model.link() }
                Button(model.linking ? "Attaching\u{2026}" : "Attach") { model.link() }.dashButton(.bordered).disabled(!model.canLink)
            }
            if let message = model.linkMessage {
                if message.ok { Text(message.text).font(Theme.footnote).foregroundStyle(Theme.ok) } else { Notice(message: message.text) }
            }
        }
    }
}
