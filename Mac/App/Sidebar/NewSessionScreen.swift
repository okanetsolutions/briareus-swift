// The Windows client's opening view (screen_new_session.c): "Welcome back", and the composer that starts a session, with its
// row of chips for the workspace, project, branch, provider, model and effort.
import AppKit
import SwiftUI

struct NewSessionScreen: View {
    var repo: String?
    @StateObject private var model: NewSessionModel
    @ObservedObject private var store = Store.shared
    @Environment(\.paneBack) private var back

    init(repo: String?) {
        self.repo = repo
        _model = StateObject(wrappedValue: NewSessionModel(repo: repo))
    }

    var body: some View {
        VStack(spacing: 0) {
            // The screen has no header of its own; one column away from the sidebar, the back button still shows.
            if back != nil { PaneHeader(title: "") }
            GeometryReader { g in
                ScrollView {
                    welcome
                        .padding(.top, g.size.height * 14 / 100)
                        .padding(.horizontal, Theme.paneMargin)
                        .frame(maxWidth: .infinity)
                }
            }
            NewSessionFooter(model: model, composer: model.composer, files: model.files, voice: model.voice)
        }
        .onAppear { model.appeared() }
        .onDisappear { model.disappeared() }
        .onReceive(NotificationCenter.default.publisher(for: .newSessionFocus)) { _ in model.takeFocusIfAsked() }
        .onChange(of: store.active) { _, active in
            if !active && model.voice.state == .recording { model.voice.stop() }
        }
    }

    /// `#welcome`: `mx-auto mt-[14vh] max-w-[640px] text-center`.
    private var welcome: some View {
        VStack(spacing: 0) {
            Text("Welcome back").font(Theme.largeTitle).foregroundStyle(Theme.ink).lineLimit(1)
            (Text(model.workspace.welcome.before).foregroundColor(Theme.muted)
             + Text(model.project?.title ?? "project").foregroundColor(Theme.accent)
             + Text(model.workspace.welcome.after).foregroundColor(Theme.muted))
                .font(Theme.body).multilineTextAlignment(.center).lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            Text("Pick a provider and model below, then describe what to build.")
                .font(Theme.body).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if model.uncertain || model.recent != nil { NewSessionOutcome(model: model).padding(.top, 16) }
            if model.projects.isEmpty {
                Text("No projects yet, so there is nothing to build. Add one in \u{2699} Settings \u{2192} Projects.")
                    .font(Theme.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
            }
        }
        .frame(maxWidth: 640)
    }
}

/// After a start that got no answer: the way to look for its conversation, then the project's newest ones.
private struct NewSessionOutcome: View {
    @ObservedObject var model: NewSessionModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.uncertain {
                NoticeBox(message: "The session may have started. Refresh the project\u{2019}s conversations before trying again.")
                Button(model.checking ? "Checking conversations\u{2026}" : "Refresh and check outcome") { model.checkStart() }
                    .dashButton(.bordered).disabled(model.checking)
            } else if let recent = model.recent {
                EmptyNote(title: recent.isEmpty ? "The project has no conversations."
                          : "Check the project\u{2019}s recent conversations before trying again.")
                ForEach(recent, id: \.id) { s in
                    SessionRow(session: s, background: Theme.raise) { Navigator.shared.show(.conversation(id: s.id, session: s.raw)) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The chips and the composer, 8px above, the box, and the note under it.
private struct NewSessionFooter: View {
    @ObservedObject var model: NewSessionModel
    @ObservedObject var composer: ComposerState
    @ObservedObject var files: Attachments
    @ObservedObject var voice: VoiceNote
    @ObservedObject private var store = Store.shared

    var body: some View {
        FooterColumn {
            VStack(alignment: .leading, spacing: 0) {
                FlowLayout(spacing: 4, lineSpacing: 4) {
                    ForEach(ComposerChip.allCases.filter(model.chipShown), id: \.self) { chip in
                        ComposerChipView(label: model.chipLabel(chip), live: !model.busy, picker: true,
                                         action: { model.pick(chip) })
                    }
                }
                .padding(.top, 8).padding(.bottom, 8)
                ComposerBox(files: files, text: $composer.text, lines: $composer.lines, focused: $composer.focused,
                            placeholder: "Describe what to build\u{2026}", focus: composer.focus, filesEnabled: !model.busy,
                            onSubmit: { model.start() },
                            onPaste: { files.paste($0) },
                            onDrop: { files.drop($0) },
                            onTap: { composer.focusNow() }) {
                    if files.supported {
                        AttachButton(enabled: !model.busy && files.count < attachmentsMax) { if !model.busy { files.pick() } }
                    }
                    if SavedPrompts.offered {
                        PromptsButton(repo: model.project?.repo, text: composer.text) { prompt in
                            composer.text = prompt.inserted(into: composer.text)
                            composer.focusNow()
                        }
                    }
                    if store.canTranscribe {
                        MicButton(voice: voice, showsWait: false)
                        VoiceClock(voice: voice).padding(.leading, 2)
                    }
                } trailing: {
                    SendButton(filled: model.canStart) { model.start() }
                }
                let note = model.busy ? "Starting the session\u{2026}" : model.error ?? (files.uploading ? "Uploading\u{2026}" : "")
                Text(note).font(Theme.footnote).foregroundStyle(model.error != nil && !model.busy ? Theme.danger : Theme.muted)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity).frame(height: 16)
                    .padding(.top, 6).padding(.bottom, 14)
            }
        }
        .background(Theme.canvas)
    }
}
