// What each CI runner group costs an hour, on the Server settings page: the rates the CI/CD statistics price their runs with
// (`/settings/ci-rates`). The groups are those that ran lately and those already priced (Core's CIRatesForm).
import Combine
import SwiftUI

@MainActor
final class CIRatesModel: ObservableObject {
    @Published var form: CIRatesForm?
    @Published private(set) var error: String?
    @Published private(set) var saving = false
    private var stats: JSON = .null

    static var offered: Bool { Store.shared.isAdmin && Store.shared.supports("ci_rates") }
    var saves: Bool { Store.shared.supports("set_ci_rates") }
    var canSave: Bool { saves && !saving && form?.canSave == true }

    func load() async {
        if Store.shared.supports("ci_stats") { stats = await boardCall("ci_stats").value ?? stats }
        switch await boardCall("ci_rates") {
        case .success(let answer): take(answer)
        case .failure(let e): if e.kind != .cancelled { error = e.description }
        }
    }
    /// The rates as the server has them, unless some are being typed.
    private func take(_ rates: JSON) {
        guard let read = CIRatesForm(rates: rates, stats: stats) else { error = unexpectedResponse; return }
        error = nil
        if form?.isDirty != true { form = read }
    }
    func save() {
        guard canSave, let form else { return }
        saving = true; error = nil
        Task {
            defer { saving = false }
            switch await boardCall("set_ci_rates", form.arguments) {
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
    @StateObject private var model = CIRatesModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("CI rates").font(Theme.bodySemibold).foregroundStyle(Theme.ink)
            if let error = model.error { Notice(message: error) }
            if let form = model.form {
                Text("\(form.currency) per runner-hour. Leave blank for unpriced groups.").font(Theme.footnote).foregroundStyle(Theme.muted)
                if form.rows.isEmpty { Text("No runner groups have run yet.").font(Theme.footnote).foregroundStyle(Theme.muted) }
                ForEach(form.rows) { row in
                    HStack(spacing: 10) {
                        Text(row.group).font(Theme.footnote).foregroundStyle(row.isValid ? Theme.ink : Theme.danger).lineLimit(1).frame(width: 220, alignment: .leading)
                        TextField("Unpriced", text: text(row.group)).dashField().frame(width: 120).disabled(!model.saves || model.saving)
                    }
                }
                if let group = form.invalidGroup { Notice(message: "The rate of \(group) has to be a number, 0 or more.") }
                if model.saves {
                    Button(model.saving ? "Saving\u{2026}" : "Save rates") { model.save() }.dashButton(.prominent).disabled(!model.canSave)
                }
            } else if model.error == nil { LoadingNote() }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: BriareusRadius.lg).fill(Theme.raise))
        .overlay(RoundedRectangle(cornerRadius: BriareusRadius.lg).strokeBorder(Theme.line, lineWidth: 1))
        .padding(.bottom, 20)
        .task { await model.load() }
    }

    private func text(_ group: String) -> Binding<String> {
        Binding(get: { model.form?.rows.first { $0.group == group }?.text ?? "" }, set: { typed in
            guard let i = model.form?.rows.firstIndex(where: { $0.group == group }) else { return }
            model.form?.rows[i].text = typed
        })
    }
}
