// A project's Envoyer tab on its board (core /envoyer): the Envoyer accounts available to it, each account's Envoyer
// projects, and a project's servers and recent deployments, each opening its steps (EnvoyerDeploymentRow.swift), with Deploy
// (its own branch, or one typed).
import SwiftUI

@MainActor
final class ProjectEnvoyerModel: ObservableObject {
    let repo: String
    @Published private(set) var accounts: [JSON] = []
    @Published private(set) var projects: [JSON] = []
    @Published private(set) var servers: [JSON] = []
    @Published private(set) var deployments: [EnvoyerDeploymentSummary] = []
    @Published var account: Int?
    @Published var project: Int?
    @Published private(set) var error: String?
    @Published private(set) var busy = false
    @Published private(set) var notice: String?
    /// The deployment opened under its row, once read, and why it could not be.
    @Published private(set) var opened: Int?
    @Published private(set) var detail: EnvoyerDeployment?
    @Published private(set) var detailError: String?
    private var loaded = false

    init(repo: String) { self.repo = repo }
    static var offered: Bool { Store.shared.canManage && Store.shared.supports("envoyer_accounts") }

    func open() { if !loaded { loaded = true; Task { await loadAccounts() } } }
    func loadAccounts() async {
        switch await boardCall("envoyer_accounts", ["repo": .string(repo)]) {
        case .failure(let e): error = e.description
        case .success(let v):
            accounts = v["accounts"].items; error = nil
            if account == nil, let first = accounts.first?["id"].truncatedInt { pickAccount(first) }
        }
    }
    func pickAccount(_ id: Int) {
        account = id; project = nil; projects = []; servers = []; deployments = []
        Task {
            let r = await boardCall("envoyer_projects", ["id": JSON(id), "repo": .string(repo)])
            guard account == id else { return }  // another account was picked meanwhile; this list isn't its
            switch r {
            case .failure(let e): error = e.serverMessage
            case .success(let v):
                projects = v["projects"].items; error = nil
                if projects.count == 1, let p = projects[0]["id"].truncatedInt { pickProject(p) }
            }
        }
    }
    func pickProject(_ id: Int) {
        servers = []; deployments = []
        guard id > 0 else { project = nil; return }  // "Choose…" (tag 0) means no project
        project = id
        Task { await loadProject() }
    }
    func loadProject() async {
        guard let a = account, let p = project else { return }
        let args: JSON = ["id": JSON(a), "project": JSON(p), "repo": .string(repo)]
        async let s = boardCall("envoyer_servers", args)
        async let d = boardCall("envoyer_deployments", args)
        let (sr, dr) = await (s, d)
        guard account == a, project == p else { return }  // the selection moved on while these were loading
        servers = sr.value?["servers"].items ?? []
        deployments = dr.value?["deployments"].items.map(EnvoyerDeploymentSummary.init) ?? []
        if let e = dr.error ?? sr.error { error = e.serverMessage } else { error = nil }
    }
    /// Opens a deployment's facts and steps under its row, or folds them.
    func toggle(_ id: Int) {
        detail = nil; detailError = nil
        guard opened != id, let a = account, let p = project else { opened = nil; return }
        opened = id
        Task {
            let r = await boardCall("envoyer_deployment", ["id": JSON(a), "project": JSON(p), "deployment": JSON(id), "repo": .string(repo)])
            guard opened == id, account == a, project == p else { return }
            switch r {
            case .success(let v):
                detail = EnvoyerDeployment(v["deployment"].isObject ? v["deployment"] : v)
                if detail == nil { detailError = unexpectedResponse }
            case .failure(let e): if e.kind != .cancelled { detailError = e.serverMessage }
            }
        }
    }
    func deploy() {
        guard let a = account, let p = project, Store.shared.supports("envoyer_deploy"), !busy else { return }
        let name = projects.first { $0["id"].truncatedInt == p }?["name"].string ?? "this project"
        guard let branch = Dialogs.text("Deploy \(name)?", label: "The branch to deploy; empty deploys the project's own branch.", okLabel: "Deploy") else { return }
        var body: JSON = ["id": JSON(a), "project": JSON(p), "repo": .string(repo)]
        if !branch.cTrimmed.isEmpty { body["branch"] = .string(branch.cTrimmed) }
        busy = true
        Task {
            let r = await boardCall("envoyer_deploy", body)
            busy = false
            if let e = r.error { error = e.serverMessage } else { notice = "Envoyer queued it; it shows below once it runs." }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            await loadProject()
        }
    }
}

struct ProjectEnvoyerTab: View {
    @ObservedObject var model: ProjectEnvoyerModel
    @ObservedObject private var store = Store.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let e = model.error { NoticeBox(message: e) }
                if let n = model.notice { Text(n).font(Theme.footnote).foregroundStyle(Theme.muted) }
                if model.accounts.isEmpty {
                    Text("No Envoyer account is available to this project. Add one in Settings › Envoyer accounts.").font(Theme.footnote).foregroundStyle(Theme.muted)
                } else {
                    HStack(spacing: 10) {
                        Picker("Account", selection: Binding(get: { model.account ?? 0 }, set: { model.pickAccount($0) })) {
                            ForEach(model.accounts, id: \.self) { a in Text(a["label"].string ?? "Account").tag(a["id"].truncatedInt ?? 0) }
                        }
                        .frame(maxWidth: 280)
                        Picker("Project", selection: Binding(get: { model.project ?? 0 }, set: { model.pickProject($0) })) {
                            Text("Choose…").tag(0)
                            ForEach(model.projects, id: \.self) { p in Text(p["name"].string ?? "Project").tag(p["id"].truncatedInt ?? 0) }
                        }
                        .frame(maxWidth: 320)
                        Spacer()
                        if model.project != nil && store.supports("envoyer_deploy") {
                            Button(model.busy ? "Deploying…" : "Deploy…") { model.deploy() }.dashButton(.prominent).disabled(model.busy)
                        }
                    }
                }
                if !model.servers.isEmpty {
                    Text("Servers").font(Theme.bodySemibold)
                    ForEach(Array(model.servers.enumerated()), id: \.offset) { _, s in
                        Text("\(s["name"].string ?? "Server") · \(s["ip_address"].string ?? s["ipAddress"].string ?? "")\(s["connection_status"].string.map { " · \($0)" } ?? "")")
                            .font(Theme.footnote).foregroundStyle(Theme.muted)
                    }
                }
                if model.project != nil {
                    Text("Deployments").font(Theme.bodySemibold)
                    if model.deployments.isEmpty { Text("None yet.").font(Theme.footnote).foregroundStyle(Theme.muted) }
                    ForEach(Array(model.deployments.enumerated()), id: \.offset) { _, d in EnvoyerDeploymentRow(row: d, model: model) }
                }
            }
            .frame(maxWidth: 900, alignment: .leading)
        }
        .onAppear { model.open() }
    }
}
