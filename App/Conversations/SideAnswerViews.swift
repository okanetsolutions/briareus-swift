// A side question (/btw) in the transcript and its answer, set apart from the conversation: the agent sees neither. The
// Mac's TranscriptEventView draws the same two events; the line under the answer is Core's `sideAnswerLine`.
import SwiftUI

struct SideQuestionRow: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("By the way", systemImage: "bubble.left.and.text.bubble.right").font(.caption).foregroundStyle(.secondary)
            FindMarkedText(text: text).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityHint("The agent does not see it or its answer")
    }
}

/// The answer, or in the danger tone why there is none.
struct SideAnswerRow: View {
    let event: Event

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if event.isError == true {
                Label { FindMarkedText(text: event.text ?? "No answer").textSelection(.enabled) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                    .font(.callout).foregroundStyle(Theme.danger)
            } else { MarkdownText(event.text ?? "").equatable() }
            HStack(spacing: 6) {
                Text(sideAnswerLine(event)).font(.caption2).foregroundStyle(.secondary)
                EventTimeText(event: event)
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.sunken, in: RoundedRectangle(cornerRadius: BriareusRadius.xxl))
    }
}
