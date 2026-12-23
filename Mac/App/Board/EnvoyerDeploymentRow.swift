// A deployment in a project's Envoyer tab: how it went, its commit and branch on a line, which opens its facts and how each
// step went on each server (Core's EnvoyerDeployment).
import SwiftUI

struct EnvoyerDeploymentRow: View {
    let row: JSON
    @ObservedObject var model: ProjectEnvoyerModel
    @ObservedObject private var store = Store.shared

    var body: some View {
        let id = store.supports("envoyer_deployment") ? row["id"].int : nil
        let open = id != nil && model.opened == id
        VStack(alignment: .leading, spacing: 8) {
            if let id {
                Button { model.toggle(id) } label: { line(open: open).contentShape(Rectangle()) }.buttonStyle(.plain).handCursor()
            } else { line(open: nil) }
            if open { details.padding(.leading, 18) }
        }
    }

    private func line(open: Bool?) -> some View {
        let status = row["status"].string ?? ""
        return HStack(spacing: 8) {
            if let open { Image(systemName: open ? "chevron.down" : "chevron.right").font(Theme.caption2).foregroundStyle(Theme.muted).frame(width: 10) }
            Text(status).font(Theme.caption2).foregroundStyle(Theme.color(EnvoyerDeployment.tone(status))).frame(width: 64, alignment: .leading)
            Text(String((row["commit_hash"].string ?? row["commitHash"].string ?? "").prefix(8))).font(Theme.monoSmall)
            Text(row["commit_message"].string ?? row["commitMessage"].string ?? "").font(Theme.footnote).lineLimit(1)
            Spacer()
            Text(row["commit_branch"].string ?? row["branch"].string ?? "").font(Theme.caption).foregroundStyle(Theme.muted)
            Text(row["created_at"].string ?? row["createdAt"].string ?? "").font(Theme.caption).foregroundStyle(Theme.muted)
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
