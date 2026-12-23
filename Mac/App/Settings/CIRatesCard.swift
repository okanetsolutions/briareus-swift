// What each CI runner group costs an hour, on the Server settings page: the rates the CI/CD statistics price their runs with
// (`/settings/ci-rates`). The groups are those that ran lately and those already priced (Core's CIRatesForm).
import Combine
import SwiftUI

@MainActor
final class CIRatesModel: ObservableObject {
    @Published private(set) var form: CIRatesForm?
    @Published private(set) var error: String?
    @Published private(set) var saving = false
    private var stats: JSON = .null
    /// A read that a save overtook may predate it.
    private var writes = WriteMarks()

    /// Kept while the Server page is on the stack, so the rates being typed are still there on the way back to it.
    private static let keeper = ScreenKeeper<CIRatesModel>(.serverSettings)
    static func kept() -> CIRatesModel { keeper.obtain(CIRatesModel.init) { _ in } }

    static var offered: Bool { Store.shared.isAdmin && Store.shared.supports("ci_rates") }
    var saves: Bool { Store.shared.supports("set_ci_rates") }
    var dirty: Bool { form?.isDirty == true }
    var canSave: Bool { saves && !saving && form?.canSave == true }

    func text(of group: String) -> String { form?.text(of: group) ?? "" }
    func type(_ text: String, for group: String) { form?.type(text, for: group) }

    func load() async {
        let mark = writes.mark
        if Store.shared.supports("ci_stats") { stats = await boardCall("ci_stats").value ?? stats }
        let read = await boardCall("ci_rates")
        guard writes.holds(mark) else { return }
        switch read {
        case .success(let answer): take(answer)
        case .failure(let e): if e.kind != .cancelled { error = e.description }
        }
    }
    /// The rates as the server has them, unless some are being typed.
    private func take(_ rates: JSON) {
        guard let read = CIRatesForm(rates: rates, stats: stats) else { error = unexpectedResponse; return }
        error = nil
        if !dirty { form = read }
    }
    func save() {
        guard canSave, let form else { return }
        saving = true; error = nil
        writes.begin()
        Task {
            defer { saving = false }
            let saved = await boardCall("set_ci_rates", form.arguments)
            writes.end()
            switch saved {
            case .success(let answer):
                self.form = nil
                // An answer without the rates is read again rather than trusted.
                if CIRatesForm(rates: answer, stats: stats) != nil { take(answer) } else { await load() }
            case .failure(let e): if e.kind != .cancelled { error = SettingsWritePolicy.failureText(e.description, e) }
            }
        }
    }
}

struct CIRatesCard: View {
    @StateObject private var model = CIRatesModel.kept()

    var body: some View {
        Card(padding: 14) { rates }
            .padding(.bottom, 20)
            .task { await model.load() }
            .onChange(of: model.dirty, initial: true) { _, dirty in
                if dirty { guardLeaving { !model.dirty || confirmDiscard("Discard the unsaved CI rates?") } }
            }
    }

    private var rates: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CI rates").font(Theme.bodySemibold).foregroundStyle(Theme.ink)
            if let error = model.error { Notice(message: error) }
            if let form = model.form {
                Text("\(form.currency) per runner-hour. Leave blank for unpriced groups.").font(Theme.footnote).foregroundStyle(Theme.muted)
                if form.rows.isEmpty { Text("No runner groups have run yet.").font(Theme.footnote).foregroundStyle(Theme.muted) }
                ForEach(form.rows) { row in
                    HStack(spacing: 10) {
                        Text(row.group).font(Theme.footnote).foregroundStyle(row.isValid ? Theme.ink : Theme.danger).lineLimit(1).frame(width: 220, alignment: .leading)
                        TextField("Unpriced", text: Binding(get: { model.text(of: row.group) }, set: { model.type($0, for: row.group) }))
                            .dashField().frame(width: 120).disabled(!model.saves || model.saving)
                    }
                }
                if let group = form.invalidGroup { Notice(message: "The rate of \(group) has to be a number, 0 or more.") }
                if model.saves {
                    Button(model.saving ? "Saving\u{2026}" : "Save rates") { model.save() }.dashButton(.prominent).disabled(!model.canSave)
                }
            } else if model.error == nil { LoadingNote() }
        }
    }
}
