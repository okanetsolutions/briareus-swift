// How the project's code reviews have gone over the last month (`GET /review-quality`), under the Review List.
import Combine
import SwiftUI

@MainActor
final class ReviewQualityModel: ObservableObject {
    @Published private(set) var quality: ReviewQuality?
    @Published private(set) var error: String?

    static var offered: Bool { Store.shared.supports("review_quality") }

    func load(repo: String) async {
        switch await boardCall("review_quality", ["repo": .string(repo)]) {
        case .success(let answer):
            quality = ReviewQuality(answer)
            error = quality == nil ? APIError(.nonJSON).description : nil
        case .failure(let e): if e.kind != .cancelled { error = e.description }
        }
    }
}

struct ReviewQualityCard: View {
    let repo: String
    /// The board's count of refreshes: each reads it again.
    let refreshes: Int
    @StateObject private var model = ReviewQualityModel()

    var body: some View {
        BoardBox(padding: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Review quality").font(Theme.footnoteSemibold).foregroundStyle(Theme.ink)
                if let error = model.error { Notice(message: error) }
                if let quality = model.quality {
                    ForEach(quality.lines, id: \.self) { Text($0).font(Theme.footnote).foregroundStyle(Theme.ink) }
                    ForEach(quality.caveats, id: \.self) { Text($0).font(Theme.caption).foregroundStyle(Theme.muted) }
                } else if model.error == nil { LoadingNote() }
            }
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
        }
        .task(id: refreshes) { await model.load(repo: repo) }
    }
}
