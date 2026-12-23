// A pull request's stored code reviews (the iPhone's CodeReviewsModel): the `code_reviews` list as read and saved with
// the pull request, and the writes a person makes on it: marking a review handled (or reopening it), overruling a finding's
// verdict with the reason, ruling on a claim directly and approving. CodeReviewLogic words the bodies and folds each answer
// back into the list; the decisions standing on the claims are read beside it.
import Combine
import Foundation

@MainActor
final class CodeReviewsModel: ObservableObject {
    let repo: String
    let number: Int
    /// The stored code reviews, newest first, and the `code_reviews` list as read, which is saved with the pull request.
    @Published private(set) var reviews: [CodeReview] = []
    private(set) var raw: JSON = []
    /// What the reviews amount to (`ReviewOutcome`), and the outcome and rounds it was read from, saved with the
    /// pull request; nil before a server sends one.
    @Published private(set) var outcome: ReviewOutcome?
    private(set) var outcomeRaw: JSON = .null
    /// The code reviews have been read (or restored) once, and why the last read failed.
    @Published private(set) var read = false
    @Published private(set) var error: String?
    /// The review or finding being saved (`review:5`, `finding:7`).
    @Published private(set) var saving: String?
    /// Why the last Mark handled or Reopen failed, shown on the tab.
    @Published private(set) var saveError: String?
    /// The finding whose verdict is being overruled, in its editor under the finding; nil when none is open.
    @Published private(set) var editing: CodeReviewFindingEdit?
    /// Why the last approval or withdrawal failed, shown under the approvals.
    @Published private(set) var approvalError: String?
    /// Why the last verdict save failed, shown in the editor.
    @Published private(set) var editError: String?
    /// The verdicts standing on the pull request's claims, once read; nil when this server does not list them.
    @Published private(set) var decisions: [CodeReviewDecision]?
    /// Why they could not be read, while there are none to show.
    @Published private(set) var decisionsError: String?
    /// The claim being ruled on, in its editor under it, and why the last ruling was not saved.
    @Published private(set) var ruling: CodeReviewDecisionEdit?
    @Published private(set) var decisionError: String?
    /// Each write's start and end. A `code_reviews` read that began before a write, or while one was under way, may
    /// predate it and would put back what it changed; the mark it began at tells (`take(_:readAt:)`).
    private(set) var writes = WriteMarks()
    /// Called once a write changed the list, so the pull request's snapshot keeps it.
    var changed: @MainActor () -> Void = {}

    /// `changed` is called once a write changed the list; the Status screens pass one that reads their inbox again.
    init(repo: String, number: Int, changed: @escaping @MainActor () -> Void = {}) {
        self.repo = repo; self.number = number; self.changed = changed
    }

    /// The server offers each write and this token may make it.
    private var canHandle: Bool { Store.shared.supports("update_code_review") }
    private var canEditFindings: Bool { Store.shared.supports("update_code_review_finding") }
    /// The user this token acts as, which tells one's own approvals from other people's.
    private var me: Int? { Store.shared.device?.userId }

    /// What the tab says went wrong: the read first, then the last handling save.
    var notice: String? { error ?? saveError }
    /// Mark handled or Reopen, when this token and server can change the review's handling.
    func handlingAction(for review: CodeReview) -> CodeReviewHandlingAction? { canHandle ? review.handlingAction : nil }
    func isSaving(_ review: CodeReview) -> Bool { saving == "review:\(review.id)" }
    /// Change verdict is offered on a stopped review's findings; `busy` holds it while another save is under way.
    func canEdit(_ review: CodeReview) -> Bool { canEditFindings && review.canEditFindings }
    var busy: Bool { saving != nil }
    /// Save is offered while this token may write verdicts, the edit can be saved and its review has not started again.
    func canSave(_ edit: CodeReviewFindingEdit) -> Bool { canEditFindings && reviews.allowsSaving(edit) }
    /// The open editor, when it is on this finding of this review.
    func editor(for finding: CodeReviewFinding, of review: CodeReview) -> CodeReviewFindingEdit? {
        guard let editing, editing.reviewID == review.id, editing.findingID == finding.id else { return nil }
        return editing
    }

    /// Approve is offered while this token may record one and the requirement waits on a person for a reviewed head.
    var canApprove: Bool { Store.shared.supports("approve_pull") && outcome?.approvals?.canApprove(me: me) == true }
    func canWithdraw(_ approval: ReviewApproval) -> Bool {
        Store.shared.supports("withdraw_pull_approval") && approval.canWithdraw(me: me)
    }
    var isApproving: Bool { saving == "approve" }
    func isWithdrawing(_ approval: ReviewApproval) -> Bool { saving == "approval:\(approval.id)" }

    // MARK: Reading

    /// The list as read or restored; an answer that is not a list leaves the reviews as they were. A read that began at
    /// a `writes` mark since passed is dropped. Taking the list clears what the last read or handling save said went wrong.
    func take(_ list: JSON, answer: JSON? = nil, readAt mark: Int? = nil) {
        guard list.isArray, writes.holds(mark) else { return }
        raw = list
        if let answer { takeOutcome(answer, from: .read) }
        read = true
        error = nil; saveError = nil
        let parsed = CodeReview.parse(["codeReviews": list])
        if parsed != reviews { reviews = parsed }
    }
    /// The outcome and rounds `answer` carries (a read, a restored snapshot or a save's answer), over the ones kept.
    private func takeOutcome(_ answer: JSON, from source: ReviewOutcome.Source) {
        outcomeRaw = ReviewOutcome.state(answer, from: source, over: outcomeRaw)
        let parsed = ReviewOutcome(outcomeRaw)
        if parsed != outcome { outcome = parsed }
    }
    func failed(_ message: String) { error = message; read = true }
    /// The pull request itself could not be read: there is nothing more to wait for.
    func gaveUp() { read = true }

    // MARK: Writing

    func setHandled(_ review: CodeReview) {
        guard saving == nil, let action = handlingAction(for: review) else { return }
        let args = review.handlingArguments(repo: repo, number: number, action)
        write("review:\(review.id)", "update_code_review", args, failure: \.saveError) {
            CodeReview.replacing(review: $0["review"], in: $1)
        }
    }

    /// Opens the editor on a finding of a review that has stopped running.
    func edit(_ finding: CodeReviewFinding, of review: CodeReview) {
        guard canEdit(review), !busy else { return }
        editError = nil
        editing = CodeReviewFindingEdit(finding, review: review.id)
    }
    func cancelEdit() {
        guard saving == nil else { return }
        editing = nil; editError = nil
    }
    /// Saves an overruled verdict; the editor closes once the server took it, and stays open with the reason when not.
    func save(_ edit: CodeReviewFindingEdit) {
        guard saving == nil, canSave(edit) else { return }
        editing = edit
        let args = edit.arguments(repo: repo, number: number)
        write("finding:\(edit.findingID)", "update_code_review_finding", args, failure: \.editError, fold: {
            CodeReview.replacing(finding: $0["finding"], inReview: edit.reviewID, in: $1)
        }, done: { [weak self] saved in
            if saved, self?.editing?.id == edit.id { self?.editing = nil }
        })
    }

    // MARK: Decisions

    func canRule(on decision: CodeReviewDecision) -> Bool {
        !decision.superseded && Store.shared.supports("update_code_review_decision")
    }
    func rule(on decision: CodeReviewDecision?) {
        guard saving == nil else { return }
        ruling = decision.map(CodeReviewDecisionEdit.init); decisionError = nil
    }
    /// What the ruling sends; nil while the review that holds the claim has not finished.
    private func arguments(_ edit: CodeReviewDecisionEdit) -> JSON? {
        edit.arguments(repo: repo, number: number, decisions: decisions ?? [], reviews: raw,
                       governing: outcomeRaw["reviewOutcome"]["reviewId"].truncatedInt)
    }
    func canSave(_ edit: CodeReviewDecisionEdit) -> Bool { edit.canSave && arguments(edit) != nil }
    /// Saves a ruling. The claim's finding may carry the new verdict too, so the reviews are read again with it.
    func save(_ edit: CodeReviewDecisionEdit) {
        guard saving == nil, edit.canSave, let args = arguments(edit) else { return }
        ruling = edit
        write("decision:\(edit.id)", "update_code_review_decision", args, failure: \.decisionError, fold: { $1 }, done: { [weak self] saved in
            guard let self else { return }
            if saved, ruling?.id == edit.id { ruling = nil }
            Task { await self.loadDecisions(); if saved { await self.reread() } }
        })
    }
    /// Reads the decisions; a failed read keeps those shown.
    func loadDecisions() async {
        guard Store.shared.supports("code_review_decisions") else { return }
        let mark = writes.mark
        switch await boardCall("code_review_decisions", ["repo": .string(repo), "pr": JSON(number)]) {
        case .success(let answer):
            guard writes.holds(mark), let parsed = CodeReviewDecision.parse(answer) else { return }
            decisionsError = nil
            if parsed != decisions { decisions = parsed }
        case .failure(let e): if e.kind != .cancelled && decisions == nil { decisionsError = e.description }
        }
    }

    /// Records this person's approval of the head the requirement names; `done` says whether the server took it.
    func approve(note: String, done: @escaping @MainActor (Bool) -> Void = { _ in }) {
        guard saving == nil, canApprove, let head = outcome?.approvals?.headSha else { return }
        let args = ReviewApprovalWrite.approveArguments(repo: repo, number: number, headSha: head, note: note)
        write("approve", "approve_pull", args, failure: \.approvalError, fold: { $1 }, done: done)
    }
    /// Withdraws one of this person's approvals; it stays on record and no longer counts.
    func withdraw(_ approval: ReviewApproval, note: String, done: @escaping @MainActor (Bool) -> Void = { _ in }) {
        guard saving == nil, canWithdraw(approval) else { return }
        let args = ReviewApprovalWrite.withdrawArguments(repo: repo, number: number, approval: approval, note: note)
        write("approval:\(approval.id)", "withdraw_pull_approval", args, failure: \.approvalError, fold: { $1 }, done: done)
    }

    /// One write, its answer folded into the list, then `done` with whether the server took it; a failure lands on
    /// `failure`. It counts as saving from the click, so a second click waits.
    private func write(_ key: String, _ call: String, _ args: JSON, failure: ReferenceWritableKeyPath<CodeReviewsModel, String?>,
                       fold: @escaping (JSON, JSON) -> JSON, done: @escaping @MainActor (Bool) -> Void = { _ in }) {
        saving = key; saveError = nil; editError = nil; approvalError = nil; decisionError = nil
        writes.begin()
        Task {
            let sent = await send(call, args, failure: failure, fold: fold)
            if ReviewApprovalWrite.rereads(after: sent.refusal) { await reread() }
            done(sent.saved)
        }
    }
    /// The write and whether the server took it, with the refusal's code when it gave one.
    private func send(_ call: String, _ args: JSON, failure key: ReferenceWritableKeyPath<CodeReviewsModel, String?>,
                      fold: (JSON, JSON) -> JSON) async -> (saved: Bool, refusal: String?) {
        defer { saving = nil; writes.end() }
        switch await boardCall(call, args) {
        case .success(let answer):
            take(fold(answer, raw))
            takeOutcome(answer, from: ReviewOutcome.source(after: call))
            changed()
            return (true, nil)
        case .failure(let e):
            if e.kind != .cancelled { self[keyPath: key] = SettingsWritePolicy.failureText(e.description, e) }
            return (false, e.code)
        }
    }
    /// Reads the reviews and outcome on their own, for a screen that shows them without the pull request (◉ Status).
    func load() async {
        guard Store.shared.supports("code_reviews") else { gaveUp(); return }
        let mark = writes.mark
        switch await boardCall("code_reviews", ["repo": .string(repo), "pr": JSON(number)]) {
        case .success(let v): take(v["codeReviews"], answer: v, readAt: mark)
        case .failure(let e): if e.kind != .cancelled { failed(e.description) }
        }
    }
    /// Reads the reviews and outcome again after a refusal said the kept ones are out of date; the refusal stays shown.
    private func reread() async {
        guard Store.shared.supports("code_reviews") else { return }
        let mark = writes.mark
        guard case .success(let v) = await boardCall("code_reviews", ["repo": .string(repo), "pr": JSON(number)]) else { return }
        take(v["codeReviews"], answer: v, readAt: mark)
        changed()
    }
}
