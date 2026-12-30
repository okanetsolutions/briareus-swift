---
name: briareus-architecture
description: "Reference map of this repository, behind the always-loaded rules in CLAUDE.md: what each target compiles, where each feature lives in both apps, the catalog of shared components and Core view-logic, the known duplicates between the apps, and the recipe for splitting an oversized screen. Read it before locating existing code, adding a screen or component, or refactoring a large view."
---

# Briareus Architecture

Reference map of the codebase. `CLAUDE.md` holds the non-negotiable rules; this file holds the detail they refer to.

## Targets

| Target | Sources | Notes |
| --- | --- | --- |
| Briareus (iPhone, iPad, CarPlay) | `App/` + `Mac/Core/` | Cannot see `Mac/App/`. |
| Briareus Mac | `Mac/` | AppKit available; not sandboxed (SSH, SFTP). |
| BriareusMacCore (`swift test`) | `Mac/Core/` + `MacTests/` | Foundation only. |

Because the iPhone app cannot see `Mac/App/`, the only code both apps share is `Mac/Core`. Sharing behaviour between the apps means putting it in Core as data; sharing drawing between screens of one app means its shared layer (`Mac/App/Shared`, `Mac/App/Components.swift`; `App/Theme.swift` and, once created, `App/Shared/`).

## Layers

View (`App/**`, `Mac/App/**`) -> Model (`@MainActor ObservableObject`, `*Model.swift`, `Store`) -> Core (`Mac/Core`: `API.swift` with its routes in `APIRoutes.swift`, `JSON.swift`, `Cache.swift`, `*Logic.swift`).

## Features in each app

| Feature | iPhone (`App/`) | Mac (`Mac/App/`) | Core |
| --- | --- | --- | --- |
| Projects, conversations | `Conversations/` | `Sidebar/`, `Conversation/` | `ConversationLogic.swift`, `PhoneConversations.swift`, `SessionOverview.swift`, `LiveEvents.swift`, `EventStream.swift`, `WebhookLogic.swift`, `MailWakeLogic.swift` (Mac only: the iPhone app has no mail) |
| Board, pull requests, issues | `Board/` | `Board/` | `Board.swift`, `BoardAction.swift` (errands), `BoardLogic.swift`, `BoardEdits.swift`, `ProjectBoard.swift`, `IssuePage.swift`, `IssuePages.swift`, `PullFiles.swift`, `Diff.swift` |
| Status, Usage | `Status/` (Status), `Findings/` (Usage) | `Findings/` | `AttentionLogic.swift`, `PhoneUsage.swift`, `UsageLogic.swift` |
| Code reviews (a pull request's tab) | `Board/` | `Board/` | `CodeReviewLogic.swift` |
| Server resources, SSH monitoring, CI/CD | `Stats/` | `Stats/` | `StatsLogic.swift`, `SSHMonitoringLogic.swift`, `CILogic.swift` |
| Settings | `Settings/` | `Settings/` | `SettingsLogic.swift`, `SSHServerLogic.swift` (the SSH server form), `AccountSettingsLogic.swift`, `GithubAccountLogic.swift` (the GitHub account form), `GithubAccountHealthLogic.swift` (a project's GitHub account, its health check and `ProjectGithubAccountState`, which identity a screen keeps), `GithubRefusalLogic.swift` (what a GitHub refusal or a missing token says) |
| Forge | `Forge/` | `Board/ProjectForgeTab.swift`, `Board/ForgeSiteView.swift` | `Forge.swift` |
| Shared browser | `Conversations/SharedBrowserScreen.swift` | `Conversation/SharedBrowserScreen.swift` | `SharedBrowser.swift` |
| Voice notes | `Conversations/ComposerVoiceNote.swift` | `Conversation/VoiceNote.swift` | n/a |
| CarPlay | `Car/` | n/a | `CarText.swift` |
| SSH, SFTP, DB, terminal | n/a | `Remote/` | `SFTP*.swift`, `SQL.swift`, `VT.swift`, `TerminalInput.swift` |
| Files tab | n/a | `Board/ProjectFilesTab.swift`, `Board/FilesNavigator.swift` | `RepoFiles.swift`, `RepoIndex.swift`, `CodeSymbols.swift`, `CodeHighlight.swift` |
| A pull request's checks, commits and finding decisions, review quality | n/a | `Board/PullChecksItem.swift`, `PullCommitsList.swift`, `CodeReviewDecisionsCard.swift`, `ReviewQualityCard.swift` | `PullDetailsLogic.swift`, `CodeReviewDecisions.swift`, `ReviewQualityLogic.swift` |
| Security passes: one in full, and every open pull request's | the result and its reasons in `Board/ReviewOutcomeSection.swift` | `Board/ReviewSecurityDetails.swift`, `Findings/SecurityScreen.swift` | `ReviewSecurityLogic.swift` |
| A session's Tools (side question, alarms, published files, linked pull request) | n/a | `Conversation/SessionToolsScreen.swift` | `SessionToolsLogic.swift` |
| Notifications of pinned conversations | n/a | `Shared/SessionNotifier.swift`, fed by `ProjectsModel` | `SessionNotices.swift` |
| Smart home | n/a | `SmartHome/` | `HomeAssistantLogic.swift` |
| A project's jobs: its checkout's update and its database's backup | n/a | `Settings/ProjectJobRows.swift` | `ServerAdminLogic.swift` |
| CI rates | n/a | `Settings/CIRatesCard.swift` | `ServerAdminLogic.swift` |
| Mail accounts | n/a | `Settings/MailSettingsScreen.swift` | `Mail.swift` |

## Component catalog

Search here before writing a component.

**Mac primitives** (`Mac/App/Components.swift`): `DashButtonStyle` with `ButtonKind` (prominent, bordered, plain, destructive), `IconButtonStyle`, `GlyphButton`, `StatusDot`, `Badge`, `Chip`, `Notice`, `NoticeBox`, `EmptyNote`, `SectionTitle`, `LabeledRow`, `Card`, `Segments`, `TabNav`/`TabNavItem`, `FieldStyle`, `FlowLayout`, `Clipboard`, `openWebURL`. Shared progress: `LoadingNote` in `Mac/App/Shared/LoadingNote.swift`. The box that narrows a list: `SearchField` in `Mac/App/Shared/SearchField.swift`. Windows for an image or a video: `MediaWindows` with `ImageViewer` and `VideoViewer`.

**Mac shared rows** (`Mac/App/Shared/Rows.swift`): `Badges` from `pullBadges(_:stack:) -> [BadgeSpec]`, `LabelChips`, `SessionRow`, `LinkedRow`, `MetaLine`/`MetaPart`, `PullRow`, `EpicProgress`, `IssueRowView`; glyph helpers `labelColor`, `reviewGlyph`. Also `MarkdownView`/`CodeBlock`, `SelectableText`, `BrowserView`, and `ScreenKeeper` (a screen's model kept while another is pushed over it).

**Mac board kit** (`Mac/App/Board/BoardKit.swift`): `boardCall`, `BoardPopupMenu`, `ActionInputDialog`, `BoardRule`, `BoardBox`, `StatePill`, `BranchChip`, `WordFlow`, `CommentHead`, `CheckCounts`, `GlyphLabel`; `DiffBox` (a file's diff), `RepoArchiveButton` (the Files tab and a pull request's files), `SidebarSection` (an item of a pull request's or an issue's sidebar) and `FoldSection` (a line that opens what is under it), each in its own file. The project's GitHub account on the board's screens (`Mac/App/Board/GithubAccountPieces.swift`): `GithubAccountItem` (in the pull request's sidebar), `BoardGithubAccountBox` (under the board's lists), `GithubRefusalNote` (given the screen's `ProjectGithubAccountModel`; `boxed` for the ▦ Board tab) and `StandaloneGithubRefusalNote` (owning its own, for a screen that keeps none). The pull request page's sidebar is `PullSidebar` (`Mac/App/Board/PullSidebar.swift`). The Run tabs (`Mac/App/Board/RunPieces.swift`): `RunLogBox`, `RunWaitingNote` and `watchesPreview`. Its errands (`Mac/App/Board/BoardErrands.swift`): `actionIcon`, `ErrandLabel`, `rowActions`, `afterThisEvent`.

**Mac settings kit** (`Mac/App/Settings/SettingsKit.swift`): `SettingsPage`, `SettingsTabs`, `SettingsFieldBox`, `SettingsFieldLabel`, `SettingsTextArea`, `SettingsCheck`, `SettingsSelect`, `SettingsLabeledSelect`, `SettingsPair`, `SettingsStatusRow`, `SettingsHint`, `SettingsNote`, `SettingsHelpIcon`, `PopupMenu`.

**iPhone primitives** (`App/Theme.swift`): `StatusDot`, `StatusLabel`, `ErrorNotice`, `MarkdownText`, `CodeBlock`; otherwise system controls and `ContentUnavailableView`.

**iPhone shared** (`App/Shared/`): `StatTiles`/`StatTileView` (Core's `StatTile`, with an optional value tone per tile id), `StatGauge`, `SavedPrompts`, `ProjectGithubAccountModel` (a project's GitHub identity and health check), `GithubHealthLine` (one toned line of the account or its check) `ConnectivityBanner` (the notice at the top while the link is lost) and `ImageViewer` (a Markdown preview's image opened larger: full screen on the iPhone, hosted by `hostsImageViewer()`, a window of its own through `MediaWindows` on the Mac), each also in `Mac/App/Shared/`.

**iPhone board pieces** (`App/Board/BoardPieces.swift`): `BoardPullRow`, `BoardIssueRow`, `BoardSessionRow`, `BoardLinkedRow`, `BoardLabelChips`, `BoardBadge`, `ChecksBadge`, `BoardEpicProgress`, `BoardUpdated`, `ErrandNotice`, `BoardFlowLayout`; what its list opens with (`App/Board/BoardListPieces.swift`): `BoardTabPicker`, `BoardNarrowedRow`. The project's GitHub account on the board's screens (`App/Board/GithubAccountPieces.swift`, the Mac's twins): `GithubAccountSection` (under the board's lists and a pull request's description), `GithubRefusalNote` and `StandaloneGithubRefusalNote`. The Run screens (`App/Board/RunPieces.swift`, the Mac's twins): `RunLogBox`, `RunWaitingNote` and `watchesPreview`. Its errands (`App/Board/BoardErrands.swift`): `ErrandCatalog`, `boardErrands`, `errandSymbol`, `ErrandRunner`.

**iPhone transcript pieces**: `SideQuestionRow` and `SideAnswerRow` (`App/Conversations/SideAnswerViews.swift`), a side question and its answer, whose line is Core's `sideAnswerLine`.

**iPhone settings kit** (`App/Settings/SettingsFormKit.swift`): `SettingsFormChrome`, `SettingsTextRow`, `SettingsValueRow`, `SettingsLabel`, `SettingsInfoButton`, `SettingsVerdict`, `SettingsErrorSection`, `SettingsUnavailableView`.

**Core view logic** (shared by both apps): `LinkedState`, `Session.isClosed`, `workingLineText` with `Session.backgroundTasks` (the transcript's working line), `ProjectField.note(on:)` (what a project switch's note says), `newSessionRepo(sidebar:shown:first:)` (the project the Mac's ⌘N starts a session on), `BoardAction.startable`/`isSuggested(for:)`/`isDestructive`, `PullRecord`, `PullSnapshot`, `RunServe`, `previewVerdict` with `RunPreview` and `PreviewRetrier` (a Run page that is not up yet), `SettingsRecordForm`, `IssueRowContent` with `RowFact` and `SubIssueProgress`, `PullRowContent` with `PullMark`, `ChecksState` and `RowTone` (each app maps a tone with `Theme.color(_:)`; the reference for converging the rest), `BoardRow`, `BoardFilter`, `pullSearchMatches` with `PullListing`, `ErrandPill`, `readableColor`, `recentStarts` and `confirmsWrite` (a write whose outcome is unknown), `BoardAction`, `ReviewStatus`, `StackPosition`, `mergeWarnings`, `issuesNested`, `issuePrompt`, `SettingsField` and the settings form bodies, `githubRefusal(_:error:account:)` with `missingGithubTokenRepo` and `APIError.githubRead(refused:)` (what GitHub's refusals and the core's missing token say; `CarText.missingGithubToken` is the car's short form), `CarText`, `ImageZoom` with `ImageFit` (an opened image's zoom and how far it moves), `Connectivity` with `ConnectivityNotice` and `pollDelay` (the link's state, poll intervals and the lost-connection notice; each Store's `LinkWatch` keeps it, and `poll`/`untilActive` wait on it).

## Known duplicates to converge

These exist because the iPhone app cannot see `Mac/App/Shared`. Do not add to the list. When you touch one, move its decisions into Core (a function or type returning plain values, tested in `MacTests`) and leave each app only the drawing.

| iPhone | Mac | Status |
| --- | --- | --- |
| `BoardFlowLayout` | `FlowLayout` | Open. A pure `Layout` with nothing to decide; sharing it needs a source file both app targets compile, which does not exist yet. |

Converged, for reference when a similar pair appears:

| Pair | Core now decides |
| --- | --- |
| `BoardPullRow` / `PullRow` | `PullRowContent`: marks (`PullMark`), their tones and symbols, the who line |
| `BoardIssueRow` / `IssueRowView`, both epic bars | `IssueRowContent` (`RowFact`), `SubIssueProgress` |
| Session and linked rows | `Session.isClosed`, `LinkedState`; the rest was already Core (`displayTitle`, `sessionSubtitle`, `BoardLink.reference`) |
| `BoardLabelChips` / `LabelChips` | `PullLabel.readableHex(on:)`; each `Theme.color(_ label:)` draws it |
| `reviewStyle` / `reviewGlyph` | `ReviewStatus.symbol` and `.tone` (the Mac's symbol set, which mirrors Windows) |
| `boardErrands` / `rowActions`, suggested and destructive errands | `BoardAction.startable`, `isSuggested(for:)`, `isDestructive`. The errand symbols stay per app: the Mac's are emoji that mirror Windows, and iPhone menus need SF Symbols |
| The two `PullModel`s | `PullRecord` (reads, merge and branch-update gating and bodies, edit echo), `PullSnapshot`, `RunServe` (the Run tab) |
| The six `*SettingsScreen.swift` pairs | Their `*FormState`s, and `SettingsRecordForm` for operations, the save body's id, the answer and the discard message |
| `WorkingIndicator` / `WorkingLine` | `workingLineText`: queued, starting up, waiting on background work, or the spinning verb |

Next: the pull request screens still read the `pr` JSON directly (`model.pr["..."]`, about 34 reads across both). Read those through `PullRecord` when splitting `PullScreen`.

## Oversized files

The ratchet blocks growth above 300 lines. The largest at the time of writing: `Mac/App/Board/ProjectFilesTab.swift` (1114), `Mac/App/Conversation/SharedBrowserScreen.swift` (989), `Mac/App/Board/PullScreen.swift` (956), `Mac/App/Conversation/ConversationScreen.swift` (811), `App/Board/IssueScreen.swift` (798), `App/Conversations/SharedBrowserScreen.swift` (780), `App/Board/PullScreen.swift` (778). Run `find App Mac/App -name '*.swift' | xargs wc -l | sort -n | tail -30` for the current list.

## Recipe: splitting an oversized screen

1. List the screen's sections (header, each tab, sidebar, toolbar, sheets) and the state each one reads.
2. Move non-drawing logic first: parsing, filtering, labels and request bodies to the domain's `Mac/Core/*Logic.swift` with tests; state and side effects to the screen's model.
3. Extract each section into a `View` struct taking only what it reads, in `<Screen>+<Section>.swift` beside the screen (or the feature kit if another screen uses it).
4. Replace any copied primitive with the catalog's component and literal styling with tokens.
5. Leave the screen file as the outline. Regenerate the project (`python3 scripts/generate-project.py`), build both schemes, run `swift test` and the ratchet.
6. Do the iPhone and Mac twins of the screen together when they share decisions, so the Core function lands once.
