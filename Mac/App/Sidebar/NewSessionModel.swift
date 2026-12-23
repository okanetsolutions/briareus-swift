// The new session screen's state (screen_new_session.c): the project and what it offers for the chips, the composer and
// its files, and the start of the session. ⌘N opens the screen on the current project from here.
import AppKit
import SwiftUI

@MainActor
final class NewSessionModel: ObservableObject {
    @Published private(set) var projects: [Project] = []
    @Published private(set) var chosen = 0
    @Published private(set) var catalog: RuntimeCatalog?
    /// The pick; none starts on the project default. Picking one remembers it for the next new session.
    @Published private(set) var runtime: RuntimeChoice? {
        didSet { if remembers { LastRuntime.save(runtime) } }
    }
    /// Off while the screen sets the pick itself, so only what was picked by hand is remembered.
    private var remembers = true
    @Published private(set) var branches: [String] = []
    @Published private(set) var defaultBranch: String?
    /// Nil: a new branch off the default (a worktree), or the checkout's current branch (local).
    @Published private(set) var branch: String?
    @Published private(set) var workspace = WorkspaceMode.worktree
    @Published private(set) var busy = false
    /// The last start may have gone through: no other goes until the project's conversations have been read.
    @Published private(set) var uncertain = false
    /// The project's newest conversations then, the one it may have made among them.
    @Published private(set) var recent: [Session]?
    @Published private(set) var checking = false
    private var startedRepo: String?
    @Published private(set) var error: String?

    let composer = ComposerState()
    let files = Attachments(call: "start_session")
    let voice = VoiceNote()
    private var choicesTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?
    private var projectsAsked = false
    /// The id of the screen this is the state of, which ⌘N names when it wants the cursor here.
    private let screenID: String

    init(repo: String?) {
        screenID = Screen.newSession(repo: repo).id
        var list = ProjectsModel.shared.projects
        if list.isEmpty, let repo { list = [Project(repo: repo)] }
        // Opened before the sidebar has its list: what was saved serves until the server answers.
        if list.isEmpty, let saved = Store.shared.cache.value("projects").flatMap(Project.parseList) { list = saved }
        projects = list
        chosen = list.firstIndex { $0.repo == repo } ?? 0
        voice.onText = { [weak self] text in
            guard let self else { return }
            self.composer.text = appendDictation(self.composer.text, text)
        }
    }

    var project: Project? { projects.isEmpty ? nil : projects[min(chosen, projects.count - 1)] }
    /// What the session would start on: the pick, else the project's default.
    var effective: RuntimeChoice? { runtime ?? catalog?.defaultChoice }
    /// A session starts on a prompt, on files, or on both; never while a file is still uploading.
    var canStart: Bool {
        !busy && !uncertain && project != nil && (!composer.trimmedEmpty || files.count > 0) && !files.uploading
    }

    func appeared() {
        if projects.isEmpty && !projectsAsked {
            projectsAsked = true
            Task {
                guard await ProjectsModel.shared.load() == nil else { return }
                projects = ProjectsModel.shared.projects
                chosen = 0
                loadChoices()
            }
        }
        if !projects.isEmpty && catalog == nil && choicesTask == nil { loadChoices() }
        takeFocusIfAsked()
    }
    func disappeared() {
        voice.drop()
        choicesTask?.cancel(); choicesTask = nil
        // Gone from the screen: a start still under way does not pull the window back to its conversation.
        startTask?.cancel(); startTask = nil
    }

    // MARK: What the chips offer

    /// Reads what the picked project offers: its runtimes and branches, the saved answer first.
    func loadChoices() {
        choicesTask?.cancel()
        catalog = nil; quietly { runtime = nil }; branches = []; defaultBranch = nil; branch = nil
        // A project without a local checkout cannot keep Local.
        if !workspace.isAvailable(hasLocal: project?.hasLocal ?? false) { workspace = .worktree }
        guard let p = project else { return }
        let store = Store.shared
        if store.supports("runtimes"), let saved = store.cache.value("runtimes:\(p.repo)") { adopt(RuntimeCatalog(saved)) }
        if store.supports("branches"), let saved = store.cache.value("branches:\(p.repo)") { adoptBranches(saved) }
        choicesTask = Task {
            await withTaskGroup(of: Void.self) { group in
                if store.supports("runtimes") {
                    group.addTask { @MainActor in
                        guard let answer = try? await store.call("runtimes", ["repo": .string(p.repo)]), !Task.isCancelled,
                              self.project?.repo == p.repo, let c = RuntimeCatalog(answer) else { return }
                        self.adopt(c)
                        store.cache.store(answer, "runtimes:\(p.repo)")
                    }
                }
                if store.supports("branches") {
                    group.addTask { @MainActor in
                        guard let answer = try? await store.call("branches", ["repo": .string(p.repo)]), !Task.isCancelled,
                              self.project?.repo == p.repo else { return }
                        self.adoptBranches(answer)
                        store.cache.store(answer, "branches:\(p.repo)")
                    }
                }
            }
        }
    }
    private func adopt(_ c: RuntimeCatalog?) {
        guard let c else { return }
        catalog = c
        // The last pick where this project offers it; without a project default a start needs a provider.
        quietly { if runtime == nil { runtime = LastRuntime.restore(c) ?? (c.defaultChoice == nil ? c.firstAvailable() : nil) } }
    }
    private func quietly(_ change: () -> Void) {
        remembers = false
        change()
        remembers = true
    }
    private func adoptBranches(_ value: JSON) {
        branches = value["branches"].items.compactMap(\.string)
        defaultBranch = value["defaultBranch"].string
    }

    func chipLabel(_ chip: ComposerChip) -> String {
        let eff = effective
        switch chip {
        case .workspace: return workspace.chip
        case .project: return project?.title ?? "Project"
        case .branch: return branch ?? workspace.noBranchLabel(defaultBranch: defaultBranch)
        case .provider: return eff.flatMap { catalog?.provider($0.providerId)?.label } ?? "Provider"
        case .model:
            if let eff, let m = catalog?.model(for: eff) { return m.title }
            return eff?.model ?? "Model"
        case .effort: return eff?.effort ?? "effort"
        }
    }
    func chipShown(_ chip: ComposerChip) -> Bool {
        switch chip {
        case .provider, .model: return !(catalog?.providers.isEmpty ?? true)
        case .effort: return effective.map { !(catalog?.efforts(for: $0).isEmpty ?? true) } ?? false
        case .branch: return workspace.takesBranch && Store.shared.supports("branches")
        default: return true
        }
    }
    func pick(_ chip: ComposerChip) {
        if busy { return }
        let eff = effective
        switch chip {
        case .project:
            let rows = projects.enumerated().map { MenuRow(title: $0.element.title, checked: $0.offset == chosen) }
            if let i = popUpMenu(rows), i != chosen { chosen = i; loadChoices() }
        case .branch:
            var rows = [MenuRow(title: workspace.noBranchLabel(defaultBranch: defaultBranch), checked: branch == nil)]
            let shown = Array(branches.prefix(60))
            if !shown.isEmpty { rows.append(.divider) }
            rows += shown.map { MenuRow(title: $0, checked: branch == $0) }
            guard let i = popUpMenu(rows) else { return }
            branch = i == 0 ? nil : shown[i - 2]
        case .provider:
            guard let catalog else { return }
            let rows = catalog.providers.map { p in
                MenuRow(title: p.isAvailable ? p.label : "\(p.label) (unavailable)", checked: eff?.providerId == p.id, enabled: p.isAvailable)
            }
            guard let i = popUpMenu(rows) else { return }
            let p = catalog.providers[i]
            if let c = catalog.choice(provider: p.id, model: p.defaultModel ?? p.models.first?.id) { runtime = c }
        case .model:
            guard let catalog, let eff, let p = catalog.provider(eff.providerId) else { return }
            let rows = p.models.map { MenuRow(title: $0.title, checked: eff.model == $0.id) }
            guard let i = popUpMenu(rows) else { return }
            if let c = catalog.choice(provider: p.id, model: p.models[i].id) { runtime = c }
        case .effort:
            guard let catalog, let eff else { return }
            let efforts = catalog.efforts(for: eff)
            let rows = efforts.map { MenuRow(title: $0, checked: eff.effort == $0) }
            guard let i = popUpMenu(rows) else { return }
            runtime = RuntimeChoice(providerId: eff.providerId, model: eff.model, effort: efforts[i])
        case .workspace:
            let hasLocal = project?.hasLocal ?? false
            let modes = WorkspaceMode.allCases
            let rows = modes.map { MenuRow(title: $0.menuTitle(hasLocal: hasLocal), checked: $0 == workspace, enabled: $0.isAvailable(hasLocal: hasLocal)) }
            // Each mode starts with its own branch default; an orchestrator cannot take a branch at all.
            if let i = popUpMenu(rows), modes[i] != workspace { workspace = modes[i]; branch = nil }
        }
    }

    // MARK: Starting

    func start() {
        guard canStart, let p = project, Store.shared.supports("start_session") else { return }
        var args: JSON = ["repo": .string(p.repo)]
        if !composer.trimmedEmpty { args["prompt"] = .string(composer.text) }
        if let ids = files.ids { args["attachments"] = ids }
        args.merge(workspace.arguments(branch: branch))
        if let runtime { args.merge(runtime.arguments) }
        busy = true; error = nil; recent = nil; startedRepo = p.repo
        startTask = Task {
            do {
                let answer = try await Store.shared.call("start_session", args)
                busy = false
                if Task.isCancelled { return }
                guard let started = Session(answer["session"]) else { throw APIError(.nonJSON) }
                composer.text = ""
                files.sent(args["attachments"].isNull ? nil : args["attachments"])
                post(.sessionsChanged, ["repo": p.repo])
                Navigator.shared.show(.conversation(id: started.id, session: started.raw))
            } catch {
                busy = false
                if error.isCancellation { return }
                self.error = errorText(error)
                if !((error as? APIError)?.isRefusal ?? false) { uncertain = true }
            }
        }
    }

    func checkStart() {
        guard uncertain, !checking, let repo = startedRepo else { return }
        checking = true
        Task {
            defer { checking = false }
            do {
                guard let all = Session.parseList(try await Store.shared.call("sessions", ["repo": .string(repo)])) else { throw APIError(.nonJSON) }
                recent = recentStarts(all, repo: repo)
                uncertain = false; error = nil
            } catch { if !error.isCancellation { self.error = errorText(error) } }
        }
    }
}

// MARK: - ⌘N

extension NewSessionModel {
    /// The screen ⌘N wants the cursor in, by its id, until that screen takes it.
    private static var focusWanted: String?

    /// ⌘N, from any of the app's windows: the main window comes forward on ＋ New session for the current project, the
    /// cursor in its composer. Settings give the sidebar back with it, unless a form there keeps its unsaved changes.
    static func openOnCurrentProject() {
        // Not behind a dialog, which holds the keys until it is answered.
        guard Store.shared.connected, NSApp.modalWindow == nil else { return }
        let nav = Navigator.main, projects = ProjectsModel.shared
        let repo = newSessionRepo(sidebar: projects.openProject?.project.repo, shown: nav.shownRepo,
                                  first: projects.projects.first?.repo)
        let screen = Screen.newSession(repo: repo)
        nav.show(screen)
        guard nav.top == screen else { return }
        nav.sidebarMode = .projects
        DetachedWindows.shared.bringMainForward()
        focusWanted = screen.id
        post(.newSessionFocus)
    }

    /// Puts the cursor in the composer when ⌘N asked this screen for it: at once on the screen already on show, and as
    /// it appears on one just opened.
    func takeFocusIfAsked() {
        guard Self.focusWanted == screenID else { return }
        Self.focusWanted = nil
        // A step later: a screen only now appearing has its composer in the window by then.
        Task { @MainActor in self.composer.focusNow() }
    }
}
