// The new session sheet's model: the projects to pick from, what the picked one offers (runtimes, branches, workspaces),
// the prompt and files, and the paid start, which is not repeated when its outcome is unknown.
import Combine
import Foundation

@MainActor
final class NewConversationModel: ObservableObject {
    @Published private(set) var projects: [Project] = []
    @Published var repo: String?
    @Published private(set) var catalog: RuntimeCatalog?
    /// The pick; nil starts on the project's default. Picking one (or the default) remembers it for the next new session.
    @Published var runtime: RuntimeChoice? {
        didSet { if remembers { LastRuntime.save(runtime) } }
    }
    /// Off while the sheet sets the pick itself, so only what was picked by hand is remembered.
    private var remembers = true
    @Published private(set) var branches: [String] = []
    @Published private(set) var defaultBranch: String?
    /// Nil: a new branch off the default (a worktree), or the checkout's current branch (local).
    @Published var branch: String?
    @Published private(set) var workspace = WorkspaceMode.worktree
    @Published var prompt = ""
    @Published private(set) var busy = false
    @Published private(set) var uncertain = false
    @Published private(set) var error: String?

    let files = ComposerFiles(call: "start_session")
    let voice = PhoneVoiceNote()
    private var choicesTask: Task<Void, Never>?
    /// Whether a start can go depends on the files too.
    private var filesChanged: AnyCancellable?

    init(repo: String?) {
        var list = ProjectsModel.shared.projects
        if list.isEmpty, let repo { list = [Project(repo: repo)] }
        projects = list
        self.repo = repo ?? list.first?.repo
        filesChanged = files.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        voice.onText = { [weak self] text in
            guard let self else { return }
            prompt = appendDictation(prompt, text)
        }
    }

    var project: Project? { projects.first { $0.repo == repo } ?? repo.map { Project(repo: $0) } }
    /// What the session would start on: the pick, else the project's default.
    var effective: RuntimeChoice? { runtime ?? catalog?.defaultChoice }
    /// A catalog without a default needs a pick before anything can start.
    var needsRuntime: Bool { catalog != nil && effective == nil }
    /// A session starts on a prompt, on files, or on both; never while a file is still uploading.
    var canStart: Bool {
        !busy && !uncertain && project != nil && !needsRuntime && (!prompt.cTrimmed.isEmpty || files.count > 0) && !files.uploading
    }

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
            async let runtimes: Void = readRuntimes(p.repo)
            async let branches: Void = readBranches(p.repo)
            _ = await (runtimes, branches)
        }
    }
    private func readRuntimes(_ repo: String) async {
        let store = Store.shared
        guard store.supports("runtimes"), let answer = try? await store.call("runtimes", ["repo": .string(repo)]),
              !Task.isCancelled, project?.repo == repo, let c = RuntimeCatalog(answer) else { return }
        adopt(c)
        store.cache.store(answer, "runtimes:\(repo)")
    }
    private func readBranches(_ repo: String) async {
        let store = Store.shared
        guard store.supports("branches"), let answer = try? await store.call("branches", ["repo": .string(repo)]),
              !Task.isCancelled, project?.repo == repo else { return }
        adoptBranches(answer)
        store.cache.store(answer, "branches:\(repo)")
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

    /// Each mode starts with its own branch default; an orchestrator cannot take a branch at all.
    func pickWorkspace(_ mode: WorkspaceMode) {
        guard mode != workspace, mode.isAvailable(hasLocal: project?.hasLocal ?? false) else { return }
        workspace = mode; branch = nil
    }

    func disappeared() {
        voice.drop()
        choicesTask?.cancel(); choicesTask = nil
    }

    func start(started: @escaping (Session) -> Void) {
        guard canStart, let p = project, Store.shared.supports("start_session") else { return }
        var args: JSON = ["repo": .string(p.repo)]
        if !prompt.cTrimmed.isEmpty { args["prompt"] = .string(prompt) }
        if let ids = files.ids { args["attachments"] = ids }
        args.merge(workspace.arguments(branch: branch))
        if let runtime { args.merge(runtime.arguments) }
        busy = true; error = nil
        Task {
            do {
                let answer = try await Store.shared.call("start_session", args)
                busy = false
                guard let session = Session(answer["session"]) else { error = "The server returned an unexpected response."; uncertain = true; return }
                prompt = ""
                files.sent(args["attachments"].isNull ? nil : args["attachments"])
                let feed = Store.shared.feed(p.repo)
                Task { try? await feed.loadSessions(fresh: true) }
                started(session)
            } catch {
                busy = false
                if error.isCancellation { return }
                self.error = errorText(error)
                // A refusal started nothing; anything else may have.
                if !((error as? APIError)?.isRefusal ?? false) { uncertain = true }
            }
        }
    }
}
