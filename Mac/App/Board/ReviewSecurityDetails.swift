// A code review's security pass in full: the pull request's under its review outcome (ReviewOutcomeCard) and a stored
// review's own, folded in its card (PullCodeReviewsTab). What asked for it and what it covered, how its findings stand and
// why, the findings it recorded, and folded under them what it examined. The words and tones are ReviewSecurityLogic's.
import SwiftUI

struct ReviewSecurityDetails: View {
    let security: ReviewSecurity

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach([security.riskNote, security.scopeLine].compactMap { $0 }, id: \.self) { SecurityLine(text: $0, font: Theme.caption) }
            if let findings = security.findingsLine { SecurityLine(text: findings, color: Theme.ink) }
            if let claims = security.claimsLine { SecurityLine(text: claims) }
            ForEach(security.listedReasons) { reason in
                SecurityLine(text: reason.message, color: reason.isNote ? Theme.muted : Theme.color(reason.tone))
            }
            if let coverage = security.coverage {
                if !coverage.entries.isEmpty { SecurityEntries(coverage: coverage) }
                if coverage.examined {
                    SecurityFold(title: "What the pass examined") { SecurityCoverage(coverage: coverage) }.padding(.top, 4)
                }
            }
        }
        .textSelection(.enabled)
    }
}

/// A stored review's own pass, folded to its result.
struct ReviewSecuritySection: View {
    let security: ReviewSecurity

    var body: some View {
        SecurityFold(title: "Security review \u{00B7} \(security.line)", color: Theme.color(security.tone)) {
            ReviewSecurityDetails(security: security)
        }
    }
}

/// A wrapped line of the pass.
private struct SecurityLine: View {
    let text: String
    var font = Theme.footnote
    var color = Theme.muted

    var body: some View {
        Text(text).font(font).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }
}

/// A line that opens what is under it.
private struct SecurityFold<Content: View>: View {
    let title: String
    var color = Theme.ink
    @ViewBuilder let content: Content
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { open.toggle() } label: {
                HStack(spacing: 6) {
                    Image(systemName: open ? "chevron.down" : "chevron.right").font(Theme.caption2).foregroundStyle(Theme.muted).frame(width: 16)
                    Text(title).font(Theme.footnoteSemibold).foregroundStyle(color)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).handCursor()
            .accessibilityLabel("\(title), \(open ? "collapse" : "expand")")
            if open { content.padding(.leading, 22) }
        }
    }
}

/// Each finding the pass recorded: its severity and title, where it is and the earlier claim it raises again.
private struct SecurityEntries: View {
    let coverage: ReviewSecurity.Coverage

    var body: some View {
        Text("Findings the pass recorded (\(coverage.recorded))").font(Theme.captionSemibold).foregroundStyle(Theme.muted).padding(.top, 6)
        ForEach(coverage.entries) { entry in
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let severity = entry.severity { Badge(text: severity, color: Theme.muted) }
                    Text(entry.title).font(Theme.footnoteSemibold).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
                if let location = entry.location { SecurityLine(text: location, font: Theme.monoSmall) }
                if let claim = entry.claim { SecurityLine(text: "Raises \(claim) again", font: Theme.caption) }
            }
        }
    }
}

/// The kinds of risk it looked at, the earlier claims it checked and what it widened to.
private struct SecurityCoverage: View {
    let coverage: ReviewSecurity.Coverage

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(coverage.categories) { category in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(category.title).font(Theme.footnoteSemibold).foregroundStyle(Theme.ink)
                        Text(category.line).font(Theme.footnote).foregroundStyle(Theme.color(category.tone))
                    }
                    if let assessment = category.assessment { SecurityLine(text: assessment) }
                }
            }
            if !coverage.claims.isEmpty {
                Text("Earlier claims checked").font(Theme.captionSemibold).foregroundStyle(Theme.muted)
                ForEach(coverage.claims) { SecurityLine(text: $0.line, color: Theme.color($0.tone)) }
            }
            if let widened = coverage.widened { SecurityLine(text: "Widened to: \(widened)") }
        }
    }
}
