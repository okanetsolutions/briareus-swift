// A new session, as the Mac's New session screen (screen_new_session.c) and its row of chips: what to build, said or
// dictated, with files and saved prompts; the project (when started from the projects list), the workspace (worktree,
// local checkout or orchestrator), the branch, provider, model and effort.
// Starting runs a paid agent, so the sheet says so; a start whose outcome is unknown is not repeated.
import SwiftUI

struct NewConversationSheet: View {
    let fixedRepo: String?
    let started: (Session) -> Void
    @StateObject private var model: NewConversationModel
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @FocusState private var promptFocused: Bool

    /// `repo` nil lets the project be picked, as from the projects list.
    init(repo: String?, started: @escaping (Session) -> Void) {
        fixedRepo = repo
        self.started = started
        _model = StateObject(wrappedValue: NewConversationModel(repo: repo))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    projectRow
                    composer
                    Label(model.catalog == nil ? "Starting a conversation runs a paid agent using this project\u{2019}s configured provider and model."
                          : "Starting a conversation runs a paid agent on the selected model.", systemImage: "sparkle")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let error = model.error { ErrorNotice(message: error) }
                    if model.uncertain {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("The request may have completed. Close this sheet and refresh the conversations before starting again.").font(.footnote)
                            Button("Return to conversations") { dismiss() }.buttonStyle(.bordered)
                        }
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.canvas)
            .navigationTitle("New conversation").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(model.busy) }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        model.start { session in dismiss(); started(session) }
                    } label: {
                        if model.busy { ProgressView() } else { Text("Start").bold() }
                    }
                    .disabled(!model.canStart)
                }
            }
        }
        .interactiveDismissDisabled(model.busy)
        .onAppear {
            promptFocused = true
            if model.catalog == nil { model.loadChoices() }
        }
        .onDisappear { model.disappeared() }
        .onChange(of: model.repo) { _, _ in model.loadChoices() }
        .onChange(of: store.active) { _, active in if !active { model.voice.stop() } }
    }

    // MARK: Pieces

    @ViewBuilder private var projectRow: some View {
        let title = model.project?.title ?? "Project"
        if fixedRepo == nil && model.projects.count > 1 {
            Menu {
                Picker("Project", selection: $model.repo) {
                    ForEach(model.projects, id: \.repo) { Text($0.title).tag(Optional($0.repo)) }
                }
            } label: {
                HStack(spacing: 10) {
                    Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
                }
            }
            .disabled(model.busy)
            .accessibilityLabel("Project: \(title)")
        } else {
            HStack(spacing: 10) {
                Text(title).font(.subheadline.weight(.medium))
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 12) {
            AttachmentChipRow(files: model.files, enabled: !model.busy)
            TextField("Describe what to build\u{2026}", text: $model.prompt, axis: .vertical)
                .lineLimit(6...16).focused($promptFocused).disabled(model.busy)
            HStack(spacing: 8) {
                if model.files.supported { AttachMenu(files: model.files, enabled: !model.busy) }
                if SavedPrompts.offered {
                    SavedPromptsButton(repo: model.repo, enabled: !model.busy) {
                        model.prompt = $0.inserted(into: model.prompt)
                        promptFocused = true
                    }
                }
                Spacer(minLength: 0)
                if store.canTranscribe { VoiceNoteControls(voice: model.voice, enabled: !model.busy) }
            }
            Divider().overlay(Theme.line)
            workspaceRow
            if model.workspace.takesBranch && store.supports("branches") {
                let none = model.workspace.noBranchLabel(defaultBranch: model.defaultBranch)
                Divider().overlay(Theme.line)
                NavigationLink {
                    ConversationBranchPicker(branches: model.branches, defaultBranch: model.defaultBranch, noBranchLabel: none,
                                             selection: $model.branch)
                } label: {
                    pickerRow(icon: "arrow.triangle.branch", text: model.branch ?? none,
                              placeholder: model.branch == nil, chevron: "chevron.right", mono: model.branch != nil)
                }
                .buttonStyle(.plain).disabled(model.busy)
                .accessibilityLabel("Branch: \(model.branch ?? none)")
            }
            if let catalog = model.catalog, !catalog.providers.isEmpty { runtimeRows(catalog) }
        }
        .padding(14)
        .background(Theme.raise, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.line, lineWidth: 0.5))
    }

    /// Where the session works: a fresh worktree, the project's own checkout, or an orchestrator of worker sessions.
    private var workspaceRow: some View {
        let hasLocal = model.project?.hasLocal ?? false
        return Menu {
            ForEach(WorkspaceMode.allCases, id: \.self) { mode in
                Button { model.pickWorkspace(mode) } label: {
                    if mode == model.workspace { Label(mode.menuTitle(hasLocal: hasLocal), systemImage: "checkmark") }
                    else { Text(mode.menuTitle(hasLocal: hasLocal)) }
                }
                .disabled(!mode.isAvailable(hasLocal: hasLocal))
            }
        } label: {
            pickerRow(icon: "square.stack.3d.up", text: model.workspace.chip, placeholder: false)
        }
        .disabled(model.busy)
        .accessibilityLabel("Workspace: \(model.workspace.chip)")
    }

    @ViewBuilder private func runtimeRows(_ catalog: RuntimeCatalog) -> some View {
        let effective = model.effective
        Divider().overlay(Theme.line)
        Menu {
            if let standard = catalog.defaultChoice {
                Button { model.runtime = nil } label: {
                    Label("Project default (\(catalog.label(for: standard)))", systemImage: model.runtime == nil ? "checkmark" : "gearshape")
                }
            }
            ForEach(catalog.providers, id: \.id) { provider in
                if !provider.isAvailable {
                    Button("\(provider.label) (unavailable)") {}.disabled(true)
                } else if provider.models.isEmpty {
                    Button(provider.label) { model.runtime = catalog.choice(provider: provider.id) }
                } else {
                    Menu(provider.label) {
                        ForEach(provider.models, id: \.id) { m in
                            Button { model.runtime = catalog.choice(provider: provider.id, model: m.id) } label: {
                                if effective?.providerId == provider.id && effective?.model == m.id {
                                    Label(m.title, systemImage: "checkmark")
                                } else { Text(m.title) }
                            }
                        }
                    }
                }
            }
        } label: {
            pickerRow(icon: "cpu", text: effective.map { catalog.label(for: $0) } ?? "Choose a model",
                      note: model.runtime == nil && effective != nil ? "Default" : nil, placeholder: effective == nil)
        }
        .disabled(model.busy)
        .accessibilityLabel("Model: \(effective.map { catalog.label(for: $0) } ?? "none")")
        if let effective, !catalog.efforts(for: effective).isEmpty {
            Divider().overlay(Theme.line)
            Menu {
                ForEach(catalog.efforts(for: effective), id: \.self) { effort in
                    Button {
                        model.runtime = RuntimeChoice(providerId: effective.providerId, model: effective.model, effort: effort)
                    } label: {
                        if effective.effort == effort { Label(effort.capitalized, systemImage: "checkmark") } else { Text(effort.capitalized) }
                    }
                }
            } label: {
                pickerRow(icon: "gauge.with.dots.needle.50percent", text: "\((effective.effort ?? "default").capitalized) effort", placeholder: false)
            }
            .disabled(model.busy)
            .accessibilityLabel("Effort: \(effective.effort ?? "default")")
        }
    }

    private func pickerRow(icon: String, text: String, note: String? = nil, placeholder: Bool,
                           chevron: String = "chevron.up.chevron.down", mono: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.caption).foregroundStyle(.secondary).frame(width: 18)
            Text(text).font(mono ? .subheadline.monospaced() : .subheadline).foregroundStyle(placeholder ? .secondary : .primary).lineLimit(1)
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
            Spacer()
            Image(systemName: chevron).font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}
