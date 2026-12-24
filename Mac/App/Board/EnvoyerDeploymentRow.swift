// A deployment in a project's Envoyer tab: how it went, its commit and branch on a line, which opens its facts and how each
// step went on each server (Core's EnvoyerDeployment).
import SwiftUI

struct EnvoyerDeploymentRow: View {
    let row: EnvoyerDeploymentSummary
    @ObservedObject var model: ProjectEnvoyerModel
    @ObservedObject private var store = Store.shared

    var body: some View {
        if store.supports("envoyer_deployment"), let id = row.id {
            FoldSection(open: Binding(get: { model.opened == id }, set: { _ in model.toggle(id) }),
                        name: "\(row.status) \(row.commit) \(row.message)") { line } content: { details }
        } else { line }
    }

    private var line: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(row.status).font(Theme.caption2).foregroundStyle(Theme.color(row.tone)).frame(width: 64, alignment: .leading)
            Text(row.commit).font(Theme.monoSmall)
            Text(row.message).font(Theme.footnote).lineLimit(1)
            Spacer()
            Text(row.branch).font(Theme.caption).foregroundStyle(Theme.muted)
            Text(row.created).font(Theme.caption).foregroundStyle(Theme.muted)
        }
    }

    @ViewBuilder private var details: some View {
        if let error = model.detailError { Notice(message: error) }
        else if let detail = model.detail {
            BoardBox(padding: 12) {
                ForEach(detail.facts, id: \.label) { SettingsStatusRow(label: $0.label, value: $0.value) }
                if !detail.steps.isEmpty { BoardRule().padding(.vertical, 8) }
                ForEach(Array(detail.steps.enumerated()), id: \.offset) { _, step in
                    HStack(spacing: 8) {
                        Text(step.title).font(Theme.footnote).foregroundStyle(Theme.ink)
                        Spacer(minLength: 8)
                        Text(step.status).font(Theme.caption).foregroundStyle(Theme.color(step.tone))
                    }
                    .padding(.vertical, 2)
                }
            }
        } else { LoadingNote() }
    }
}
