// What a pull request's code review amounts to, at the top of its Code reviews tab (the iPhone's ReviewOutcomeSection):
// the outcome and the rounds used, whether it is ready, stale or still to reach GitHub, why, and the security pass in full
// (ReviewSecurityDetails). The approvals the change's risk asks for follow in ReviewApprovalsCard. The words and tones are
// ReviewOutcomeLogic's.
import SwiftUI

struct ReviewOutcomeCard: View {
    var outcome: ReviewOutcome

    var body: some View {
        BoardBox(padding: 12, radius: BriareusRadius.lg) {
            HStack(spacing: 8) {
                Text("Review outcome").font(Theme.footnoteSemibold).foregroundStyle(Theme.ink)
                Badge(glyph: outcome.outcome.symbol, text: outcome.outcome.title, color: Theme.color(outcome.outcome.tone))
                Spacer(minLength: 8)
                if let rounds = outcome.rounds {
                    Text(rounds.line).font(Theme.caption).foregroundStyle(Theme.color(rounds.tone)).lineLimit(1)
                }
            }
            ForEach([outcome.readyNote, outcome.staleNote, outcome.statusNote].compactMap { $0 }, id: \.self) { note in
                Text(note).font(Theme.footnote).foregroundStyle(Theme.muted).padding(.top, 6)
            }
            if !outcome.listedReasons.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(outcome.listedReasons) { reason in
                        Text(reason.message).font(Theme.footnote).textSelection(.enabled)
                            .foregroundStyle(reason.isNote ? Theme.muted : Theme.color(reason.tone))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 8)
            }
            if let security = outcome.security, security.shown {
                HStack(spacing: 6) {
                    Text("Security").font(Theme.footnoteSemibold).foregroundStyle(Theme.ink)
                    Text(security.line).font(Theme.footnote).foregroundStyle(Theme.color(security.tone))
                }
                .padding(.top, 8).padding(.bottom, 2)
                ReviewSecurityDetails(security: security)
            }
        }
    }
}
