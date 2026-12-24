// The verdicts standing on a pull request's claims, under its code reviews: they outlive the review that gave them, so a
// claim no finding stands for any more is settled here, in an editor under it (Core's CodeReviewDecisionEdit).
import SwiftUI

struct CodeReviewDecisionsCard: View {
    @ObservedObject var model: CodeReviewsModel

    var body: some View {
        if let decisions = model.decisions, !decisions.isEmpty || model.decisionError != nil {
            BoardBox(padding: 12, radius: BriareusRadius.lg) {
                Text("Review decisions").font(Theme.footnoteSemibold).foregroundStyle(Theme.ink)
                if model.ruling == nil, let error = model.decisionError { Notice(message: error).padding(.top, 8) }
                ForEach(decisions) { decision in
                    BoardRule().padding(.vertical, 10)
                    CodeReviewDecisionRow(decision: decision, busy: model.busy,
                                          change: model.canRule(on: decision) ? { model.rule(on: decision) } : nil)
                    if let edit = model.ruling, edit.id == decision.id {
                        CodeReviewDecisionEditor(model: model, edit: edit).padding(.top, 8)
                    }
                }
            }
        } else if let error = model.decisionsError { Notice(message: error) }
    }
}

/// A claim: its verdict and evidence, title, place and the reason given.
private struct CodeReviewDecisionRow: View {
    let decision: CodeReviewDecision
    let busy: Bool
    let change: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Badge(text: decision.verdict?.title ?? "Undecided", color: decision.verdict.map { Theme.color($0.tone) } ?? Theme.muted)
                if let verification = decision.verification { Badge(text: verification.title, color: Theme.color(verification.tone)) }
                Text(decision.title).font(Theme.callout).foregroundStyle(decision.superseded ? Theme.muted : Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let change { Button("Change decision", action: change).dashButton(.bordered).disabled(busy) }
            }
            if let location = decision.location {
                Text(location).font(Theme.monoSmall).foregroundStyle(Theme.muted).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            if decision.superseded { Text("A later thread rules on this claim now.").font(Theme.caption).foregroundStyle(Theme.muted) }
            if let rationale = decision.rationale { MarkdownView(source: visibleMarkdown(rationale), size: .footnote) }
        }
    }
}

private struct CodeReviewDecisionEditor: View {
    @ObservedObject var model: CodeReviewsModel
    @State var edit: CodeReviewDecisionEdit
    @FocusState private var focused: Bool
    /// A decision always carries a verdict, so none is not offered.
    private let verdicts = CodeReviewVerdict.choices.compactMap { $0 }
    private let levels = CodeReviewVerification.choices

    var body: some View {
        BoardBox(padding: 10, fill: Theme.canvas, radius: BriareusRadius.md) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Verdict").font(Theme.captionSemibold).foregroundStyle(Theme.muted)
                Segments(titles: verdicts.map(\.title), selected: verdicts.firstIndex { $0 == edit.verdict }) { edit.verdict = verdicts[$0] }
                Text("Evidence").font(Theme.captionSemibold).foregroundStyle(Theme.muted)
                Segments(titles: levels.map(CodeReviewVerification.choiceTitle), selected: levels.firstIndex(of: edit.verification)) { edit.verification = levels[$0] }
                TextField("Why the verdict is what it is", text: $edit.rationale, axis: .vertical)
                    .lineLimit(2...8).focused($focused).dashField(focused: focused)
                if let hint { Text(hint).font(Theme.footnote).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
                if let error = model.decisionError { Notice(message: error) }
                HStack(spacing: 8) {
                    Button(model.busy ? "Saving\u{2026}" : "Save") { model.save(edit) }
                        .dashButton(.prominent).disabled(!model.canSave(edit) || model.busy).keyboardShortcut(.return, modifiers: .command)
                    Button("Cancel") { model.rule(on: nil) }.dashButton(.bordered).disabled(model.busy).keyboardShortcut(.cancelAction)
                }
            }
        }
        .onAppear { focused = true }
    }

    /// What Save waits for.
    private var hint: String? {
        edit.hint ?? (edit.canSave && !model.canSave(edit) ? "The code review holding this claim is still running." : nil)
    }
}
