# Briareus for iPhone, iPad, Mac and CarPlay

A native SwiftUI client for [Briareus](https://github.com/nadinyamaui/briareus), the server for running coding agents against your projects. It talks to the server's client API (`/api/v1`), as the Mac and Windows clients do, and works with any Briareus server you can reach over HTTPS. Requires iOS 17 or macOS 14 or later.

## Contents

- [What it does](#what-it-does)
- [Look](#look)
- [Requirements](#requirements)
- [Build and run](#build-and-run)
- [Deploy](#deploy)
  - [1. Prepare the server](#1-prepare-the-server)
  - [2. Make the app yours](#2-make-the-app-yours)
  - [3. Install on your own device](#3-install-on-your-own-device)
  - [4. Distribute through TestFlight or the App Store](#4-distribute-through-testflight-or-the-app-store)
  - [5. Pair the app with the server](#5-pair-the-app-with-the-server)
  - [Releasing an update](#releasing-an-update)
  - [Troubleshooting](#troubleshooting)
- [Project layout](#project-layout)
- [Validation](#validation)
- [Boundaries](#boundaries)
- [Security and privacy](#security-and-privacy)

## What it does

The iPhone and iPad app opens on tabs, the Mac app's sidebar strip laid out for a phone: **Projects** (the projects, their conversations and boards), **Status** (how many conversations need you, are working and are ready, each waiting one's question answered in place with its options or a reply, and what is working now, with links to the server's resources and its CI/CD statistics; the tab's badge is the count needing you), and **Settings**. The **Usage** dashboard is available on iPad only; iPhone never creates its model, loads its cached ledger or starts its requests and polling. Tabs depend on the server's supported routes. It runs on the Mac app's core (`Mac/Core`), so both apps read the server the same way. The screen stays on while the app is open.

**Conversations**

- Lists the projects and conversations the device token permits, with search and status updates. A project's conversations are one plain list, the pinned first and then the newest, each keeping its place while it works. A conversation with a pull request shows it in place of its dot, as Claude's list does: purple once merged, grey when closed, and while open, green, amber or red by its checks.
- Shows incremental transcripts with the time of each message, Markdown replies, agent questions and queued messages. The tools, commands and git steps an agent runs fold into one line between the messages, which opens to show them. A reply's table copies whole as Markdown with Copy table above it, and each cell selects and copies on its own.
- Starts conversations on any project from the Projects tab, or on the one open, on a chosen branch, provider, model and effort or on the project default, with files attached.
- Sends follow-ups with photos and files attached, and renames, stops, closes, reopens, compacts, clears and deletes a session from the conversation's menu.
- Shows a conversation's pull request, checks, reviews and context use in a sheet, as the Mac's panel beside it does.
- Opens the session's shared browser, the headless Chromium its agent drives, full screen from the conversation's menu, or from the 🌐 line over the transcript while it is on: switch it on or off, watch the tab in view live and use it on the same tabs the agent does, with its tabs, an address field, back, forward and reload. A tap clicks, a drag scrolls the page (or, in Drag mode, drags in it), and the keyboard types into it, with Escape, Tab, the arrows and Paste above it.
- With an Admin token, opens a session's ⚡ Webhook from the conversation's menu (● while armed): arm it, set its hourly and turns-in-a-row caps, SSH unattended and the instructions webhook, copy its URLs and keys (hidden until shown), see held deliveries and pauses, and rotate its keys. Going back with changes not saved asks first.
- Records voice notes and has the server transcribe them into the message box, in whichever language was spoken. On a server that cannot transcribe, the microphone says what the server is missing.
- On an iPad, keeps the projects and conversations in a column on the left and the chosen conversation on the right. A window too narrow for both falls back to the phone's single column. Open in New Window, in a conversation's menu or its row's, opens it in a window of its own beside the app's, as the Mac pops one out; Status, Usage and a conversation's shared browser open in one the same way.
- On a Mac, runs as a Mac app of its own (`Mac/`), the twin of [Briareus for Windows](https://github.com/okanetsolutions/briareus-windows): the same screens, layout and features, on the client API (`/api/v1`). See [The Mac app](#the-mac-app).

**Project board**

- Shows open pull requests: labels, whether they conflict with their base, the state of their checks, “assignee @a | author @b | reviewers @c”, linked issues with their project Status (not their open or closed state), and stack position, narrowed by author, reviewer or label, and with Hide later stacked PRs to only the bottom of each stack and the pull requests outside one, as the Mac and Windows do, and Hide failing checks to only those whose checks pass, are still running or have none, as the Mac does.
- Opens a pull request on its description, file changes with diffs, its reviewers and its conversation (comments, reviews and line comment threads with their file and line, in Markdown, oldest first, every page read), the issues it closes (this repository's open on the app's issue screen), the project boards those issues are on with their Status and fields, its code reviews, the conversations already run on it and its ▶ Run preview in an embedded browser.
- Shows the code reviews Briareus ran on a pull request, newest first: each run's status, whether it was handled, provider, model, cost and summary, and every finding with its severity, place and its fix, optional or dismiss verdict. A token that may write marks a finished review handled or reopens it, and overrules a finding's verdict with the reason (`PATCH /pulls/{number}/code-reviews/{id}` and `.../findings/{id}`); a finding left unfixed needs the reason. Merges when the server offers it, saying first what stands in the way. A pull request on the board's list merges from its row too (swipe it left, or hold it): the row's conflicts and checks are named first, and the head the pull request is read at is the one merged.
- Serves a project's default branch from its screen (Run Default Branch, in its ⋯ menu), as a pull request's ▶ Run does: in a fresh workspace with the project's run commands, its setup's log until the page is up, then the page in an embedded browser, with the run profile, Reload, Safari and Delete this run in its menu.
- On either Run screen, a preview whose app or Cloudflare tunnel is not up yet (502, 504, 520 to 530, a 503 Cloudflare wrote itself, or no connection) says so in place of the error page and is tried again every few seconds for two minutes (a try with no answer is given up after 40 seconds), then offers Try again; with a page already loaded before it, Back to the page returns to that one. Only its own host is tried again, only while the screen is on show (on the Mac, in a pane or in a window of its own), and never a form that was sent. The app's own errors, its maintenance page included, show as they are. The Mac's Run tabs do the same.
- Starts the board's errands on a pull request: run, code review, solve conflicts, fix failing checks, implement feedback (on a pull request labelled `feedback-given`), test sheet, record QA, PR body and delete my comments. The one the pull request's state asks for is marked as suggested, named on its row in the list and offered as a button above Squash and merge.
- Lists the repository's open issues, sub-issues nested under their epic, with the pull requests answering each, narrowed by author, assignee (No assignee among them) or label, starts a session on an issue and closes one as completed or not planned. A board read from GitHub lists only the 100 most recently updated; Load more issues reads the rest a page at a time (`GET /issues`), each reaching back over the last few rows in case the list moved, as the Mac's Issues tab does.
- Opens an issue as the Mac does: its state and who opened it, the body, every sub-issue of an epic, the sessions started on it, its assignees, labels, type, project fields, milestone, parent and, under Development, the pull requests linked to close it, then its timeline, a page at a time with Show more activity. A session starts on it at a tap: the page already says it is paid and whether one is at work.
- Edits an issue or a pull request on GitHub: its title and Markdown description, its labels as a comma-separated list, and its assignees, Assign me included (the GitHub login you give the first time is kept on the phone). A pull request's Update branch merges its base into it at the head that was read, once you confirm.
- The GitHub Projects board stays on the Mac app.
- With an Admin token, lists the Laravel Forge servers the project may use from the project screen's menu, each with its sites, the project's own first. A site opens on its overview, its deploy script and its `.env`, which is read only on Show .env; both are edited and saved to Forge, and replacing the `.env` asks first.

**Recent server features**

- Pin or unpin a conversation from its actions; pinned conversations lead the project's list, including live updates.
- Code reviews are stored on the server and read per pull request (`GET /pulls/{number}/code-reviews`) in its Code reviews tab, where a review is marked handled and a finding's verdict overruled; the review loop, findings triage and feedback assessments are gone, as the server dropped them. Implement feedback is back as a plain errand, suggested on a pull request labelled `feedback-given`.
- CI/CD statistics (`GET /stats/ci`, `GET /ci/runs`) open from Status: totals, success rate and durations over 7, 30 or 90 days, per day, per repository and per check, and the runs themselves, for every project or one.
- Project settings keep the PR actions' runtime and PR author (renamed from the code review's), and set how many Local mode sessions may share the local checkout. Providers can run DeepSeek Harness (`dsh`) and Qwen Code (`qwen`).
- Settings → Accounts and access connects your own GitHub and Home Assistant, opens the admin Sharing form, and lists registered SSH hosts with current resources and rolling 24-hour history; monitoring credentials can be issued, rotated or revoked by admins, and missing samples remain gaps.
- The board's pull requests are searched by number, title, author, branch or label, and a row says when Briareus is reviewing it or implementing its feedback.
- A video linked in Markdown shows as a tile: the Mac plays it in a window of its own, the iPhone and iPad open its page in Safari.
- Project settings can opt interactive sessions into printing through the server’s CUPS printers and into their owner’s connected email accounts, which mail wake needs.

**Usage and Settings**

- On iPad, shows what the projects spent over a window, by project, activity, provider and model, with the costliest sessions; an admin token sees every project's, others this month's for their own. Above it, every provider account's login and quota windows, as the Mac shows them.
- With an admin token, edits the server's settings as the Mac app does: projects (active or not, their GitHub Projects board, PR actions' runtime and local session limit) and their order, providers and their logins, SSH servers with the database login each stores, GitHub accounts (a label, its write-only token and the projects it serves, with the login, id and scopes GitHub verified), Forge accounts, and Slack workspaces with the channels each project may post to. Each field's hint is behind an ⓘ beside it.
- With an admin token, a project's settings show which GitHub account the server reads and writes GitHub with for it, or the server's `GITHUB_TOKEN` when no account serves it (`GET /github/account`), with Check GitHub account, which checks that account against GitHub on a tap (`GET /settings/github/health`): the token, its scopes (a fine-grained token reports none, which is not the same as missing them), each repository's access and the REST and GraphQL budgets with their resets. Any token that can read a project sees that account too, read when Show GitHub account is tapped: under the board's lists (every tab, so a project with nothing open shows it as well) and under a pull request's description. GitHub's refusals on the board, an issue or a pull request name the project's GitHub account (read once, only when a refusal is shown), and a project whose account has no usable token, or with neither an account nor `GITHUB_TOKEN`, says so instead of failing.

**In the car**

- Runs in CarPlay as a voice-based conversational app, on iOS 26.4 or later. A car has no keyboard, so what the agent is told is dictated; what was understood is shown and sent on a yes. The app listens and never speaks.
- Chooses a project, a conversation, a pull request or an issue from lists, and keeps the one chosen in hand on the voice screen.
- Starts a conversation from a dictated task, on a chosen branch, model and effort or on the project default. Sends follow-ups, answers an agent's question with one of the answers it offers, renames by dictation, stops, closes, reopens and deletes and removes queued messages.
- Shows a pull request's state, checks and reviews, merges it, and starts the board's errands on it. Starts a session on an issue, and closes one.
- Asks before every paid or destructive action. Revokes the token or forgets the connection; pairing takes the phone.

**Connection**

- Pairs with a per-device token stored in Keychain, and revokes it remotely or forgets the local connection.
- Hides write controls on a Read-only token. The route catalog the server publishes (`/api/v1/openapi.json`) keeps what it does not offer unavailable, so the app adapts to older and newer servers.
- Saves projects, conversations, transcripts and pull requests on the device. A screen opens on what it last showed and then asks the server only for what changed; a saved transcript resumes from its last event, and pulling down reads it again in full.
- Updates the conversation lists and an open transcript live while the app is in front, over the server's event streams (`GET /events`, `GET /sessions/{id}/events`), as the Mac does: a dropped stream comes back with a backoff from its last event, and a server without them, or a stream that keeps failing, leaves the app polling as before. Polling slows to a safety read every minute (every 30 seconds for a transcript) while a stream flows.
- Closes the streams and pauses polling in the background, catching up on return, and covers the app switcher snapshot.
- Copes with a weak or lost connection, as on a train: one notice at the top of the window says it is offline or cannot reach the server, and since when what is on screen was saved. Offline, polling and the streams pause; on a poor link or in Low Data Mode, polling slows down (an active conversation every 10 seconds instead of 2); and when the link comes back, every screen asks again at once. A read that got no answer because the link dropped is tried again once or twice, and identical reads at once share one request; a write is never sent again on its own.

## The Mac app

The Mac app is built from `Mac/` by the **Briareus Mac** scheme and does what [Briareus for Windows](https://github.com/okanetsolutions/briareus-windows) does, screen for screen: the sidebar with the ＋ New session strip (WhatsApp, ◉ Status, 📊 Usage) and ⚙ Settings at its foot, and the player for what Spotify or Music is playing; conversations with Markdown replies, tool clusters, attachments and voice notes, beside the pull request panel; the project board with pull requests, issues, errands, the pull request page with its Code reviews and its Run tab in an embedded browser; the ◉ Status screen, with how many conversations need you, are working and are ready, each waiting one's question answered in place (its options as buttons, or a reply) and what is working now, its badge the count needing you, with the server's resources and its CI/CD statistics a click away; the 📊 Usage screen; ⚙ Settings for projects, providers, SSH servers (with the database login each stores, on a Database tab); and SSH and SFTP sessions on a project's servers, run by this Mac's own `ssh` and `sftp`, so `~/.ssh` applies. A project that names a GitHub Projects board (in ⚙ Settings → Projects, by pasting its address) gets a ▦ Board tab after Issues, as GitHub's board view draws it: the view's columns side by side, each scrolling on its own above a sideways bar, with their counts and Story Points totals, only the project's own cards, an assignee picker that narrows cards, counts and totals, and on each issue card the pull requests closing it; a card opens its issue or pull request, and one dragged to another column moves there at once and on GitHub (`POST /project-board/move`), put back with the reason when GitHub refuses. The issues a pull request closes carry their GitHub project fields: on the board each linked issue line ends with its project Status as a chip, read in the background one issue at a time, and the pull request's sidebar lists their boards under Projects, with Status, priority, iteration and the rest. The Mac app is built from `Mac/` by the **Briareus Mac** scheme and does what [Briareus for Windows](https://github.com/okanetsolutions/briareus-windows) does, screen for screen: the sidebar with the ＋ New session strip (WhatsApp, ◉ Status, 📊 Usage) and ⚙ Settings at its foot, and the player for what Spotify or Music is playing, with the Mac's output volume under it (the speaker mutes, the slider sets it, the wheel over the player steps it); conversations with Markdown replies, tool clusters, attachments and voice notes, beside the pull request panel; the project board with pull requests, issues, errands, the pull request page with its Code reviews and its Run tab in an embedded browser; the 📊 Usage screen; ⚙ Settings for projects (each switched active or not from its form, with its PR actions' runtime and author on the PR actions tab, and moved up and down the list with the ↑ and ↓ on its row), providers, SSH servers (with the database login each stores, on a Database tab), GitHub accounts (a label, its write-only token and the projects it serves, with the login, id and scopes GitHub verified), Laravel Forge accounts (an organization, its write-only token and the projects it serves) and Slack workspaces (who they send as, the Request URL to copy for Slack's Event Subscriptions, and each project's channels, direct messages and approval); and SSH and SFTP sessions on a project's servers, run by this Mac's own `ssh` and `sftp`, so `~/.ssh` applies. The Mac app is built from `Mac/` by the **Briareus Mac** scheme and does what [Briareus for Windows](https://github.com/okanetsolutions/briareus-windows) does, screen for screen: the sidebar with the ＋ New session strip (WhatsApp, ◉ Status, 📊 Usage) and ⚙ Settings at its foot, and the player for what Spotify or Music is playing; conversations with Markdown replies, tool clusters, attachments and voice notes, beside the pull request panel; the project board with pull requests, issues, errands, the pull request page with its Code reviews and its Run tab in an embedded browser; the 📊 Usage screen; ⚙ Settings for projects, providers, SSH servers (with the database login each stores, on a Database tab); and SSH and SFTP sessions on a project's servers, run by this Mac's own `ssh` and `sftp`, so `~/.ssh` applies; and beside those on the board, a ▶ Run tab that serves the project's default branch with a run profile, a ⛁ Database tab that browses a server's MySQL databases, tables and rows through that same `ssh`, and a ☁ Forge tab with the Laravel Forge servers and sites the project may use, each site's deploy script and `.env` editable. A 🗂 Files tab browses the project's repository as PhpStorm's project view does: the tree at a branch (the default one, or any from its ▾) down the left, Go to File (⇧⌘O) over it, and the files opened from it as tabs on the right, read-only with line numbers, their language's colours and the find bar (⌘F); a binary file or one over 1 MB opens on GitHub instead. The server reads GitHub for it (`GET /repo/tree`, `GET /repo/file`), pinned to the commit the branch was at, so the tab shows only on a server that has those routes. Once the tree is read, the repository at that commit is downloaded (`GET /repo/archive`) and unpacked into the app's caches without `vendor/` and `node_modules/`, and indexed on the Mac for PhpStorm's navigation: Search Everywhere (⇧⇧, Tab moves through its Classes, Files, Symbols and Actions), Go to Class (⌘O), Go to File (⇧⌘O), Go to Symbol (⌥⌘O), Find Action (⇧⌘A), Find in Files (⇧⌘F, with match case, words and regular expressions), File Structure (⌘F12), and in the editor Go to Declaration (⌘-click or ⌘B, a PHP `use` choosing among classes of the same name), the declaration and its comment on hover, and Find Usages (⌥F7). The index reads declarations with a pattern per language family (PHP, JavaScript and TypeScript, Swift, Python, Go, Ruby, Java, Kotlin and C#, Rust, C), not a compiler, so an unusual layout can hide one. A pull request's errands include 📋 Test sheet and 🎬 Record QA, which runs the sheet in a fresh workspace and records a video of each scenario. The Issues tab is narrowed by assignee too, No assignee among them, and past the 100 issues a board read from GitHub lists, Load more reads the rest a page at a time (`GET /issues`), each reaching back over the last few rows in case the list moved. A pull request’s row reads its facts split by pipes, with “assignee @a”, “author @b” and its reviewers, and no branch or closing issue state; its ↳ Merge button confirms, reads the pull request and squash-merges it at the head that read returns. A pull request’s closing issue, under Development, opens in the app. On the pull request page’s tabs with the sidebar, the title and tabs stay at the top while the tab scrolls, and the sidebar stays in view beside it, scrolling on its own. An issue opens as GitHub lays it out: its state and who opened it, the body, every sub-issue, the conversations started on it and its timeline a page at a time (`GET /issues/{n}`, `GET /issues/{n}/timeline`), beside a sidebar with its actions, assignees, labels, type, Projects fields, milestone, parent and, under Development, its linked pull requests. An open pull request or issue is edited on GitHub from the app: Edit beside its title changes the title and the Markdown description, Edit labels… sets its labels as a comma-separated list, and Edit assignees ▾ assigns or unassigns you (the GitHub login you give the first time, kept in the app’s defaults) or sets the list; a pull request’s Update branch merges its base into it at the head that was read, once you confirm (`PATCH /pulls/{n}`, `PATCH /issues/{n}`, `POST /pulls/{n}/update-branch`). The Mac app is built from `Mac/` by the **Briareus Mac** scheme and does what [Briareus for Windows](https://github.com/okanetsolutions/briareus-windows) does, screen for screen: the sidebar with the ＋ New session strip (WhatsApp, ◉ Status, 📊 Usage) and ⚙ Settings at its foot, and the player for what Spotify or Music is playing; conversations with Markdown replies, tool clusters, attachments and voice notes, beside the pull request panel; the project board with pull requests, issues, errands, the pull request page with its Code reviews and its Run tab in an embedded browser; the 📊 Usage screen; ⚙ Settings for projects, providers, SSH servers (with the database login each stores, on a Database tab); and SSH and SFTP sessions on a project's servers, run by this Mac's own `ssh` and `sftp`, so `~/.ssh` applies. The Mac app is built from `Mac/` by the **Briareus Mac** scheme and does what [Briareus for Windows](https://github.com/okanetsolutions/briareus-windows) does, screen for screen: the sidebar with the ＋ New session strip (WhatsApp, ◉ Status, 📊 Usage) and ⚙ Settings at its foot, and the player for what Spotify or Music is playing; conversations with Markdown replies, tool clusters, attachments and voice notes, beside the pull request panel; the project board with pull requests, issues, errands, the pull request page with its Code reviews and its Run tab in an embedded browser; the 📊 Usage screen; ⚙ Settings for projects, providers, SSH servers (with the database login each stores, on a Database tab); and SSH and SFTP sessions on a project's servers, run by this Mac's own `ssh` and `sftp`, so `~/.ssh` applies. 🌐 Browser in a conversation's header (● while it runs) docks the session's shared browser, the headless Chromium its agent drives, as a column beside the conversation in the panel's place: switch it on or off, watch the tab in view live (`GET /sessions/{id}/browser/stream`) and click, drag, scroll, type and paste into it (⌘ acts as the page's Ctrl) on the same tabs the agent uses, with its tabs, an address field (⌘L), back, forward and reload above it; drag its divider to resize it, expand it over the conversation, or pop it out into a window of its own that docks back. A reply's table copies whole as Markdown with Copy table above its right edge, and its cells select and copy with the rest of the text, tab-separated, a line per row. An Admin token gets ⚡ Webhook in a conversation's header (● while armed): arm the session's webhook, set its hourly and turns-in-a-row caps, SSH unattended and the instructions webhook, copy its URLs and keys (hidden until shown), see held deliveries and pauses, and rotate its keys. It talks to the client API (`/api/v1`) with a device token, as the Windows client does, and is not sandboxed, since the SSH and SFTP sessions read `~/.ssh`. It keeps itself up to date from this repository's releases: it checks GitHub shortly after launch and every six hours, and when a newer release is out, downloads its `Briareus-mac.zip` (redirects followed only to GitHub's own hosts), checks it against the size and SHA-256 GitHub records for it, unpacks it and moves the new `Briareus.app` in place of the running one (kept beside it as `Briareus.app.old` until the next start); the version at the foot of the sidebar then turns into the new one, in the accent colour, and opens a menu to restart into it, check now, read the release notes or turn off “Install updates automatically” (off by default in a Debug build, so a release does not replace it). With an Admin token, a project's settings show which GitHub account the server reads and writes GitHub with for it, or the server's `GITHUB_TOKEN` when no account serves it (`GET /github/account`), with Check GitHub account, which checks that account against GitHub on a click (`GET /settings/github/health`): the token, its scopes (a fine-grained token reports none, which is not the same as missing them), each repository's access and the REST and GraphQL budgets with their resets. Any token that can read a project sees that account too, under GitHub account, read when Show GitHub account is clicked: under the board's pull request, issue and Review List lists, and in a pull request's sidebar. GitHub's refusals on the board, an issue, a pull request or the ▦ Board tab name the project's GitHub account, and a project whose account has no usable token, or with neither an account nor `GITHUB_TOKEN`, says so instead of failing. On a weak or lost connection it behaves as the iPhone app does, with the same notice across the top of the window. ⌘N (File → New Session) opens ＋ New session on the current project from any of its windows, the cursor in the composer: the project open in the sidebar, else the one the page on show belongs to, else the first. Its core (`Mac/Core`), which the iPhone and iPad app compiles too, is tested with `swift test`.

It also has, each shown only when the server offers its routes:

- **On a pull request**: every check behind the counts, with its time and its page; the commits; what Briareus decided about each review finding, which a token that may write overrules; and Download archive for the repository at the commit on show, as the 🗂 Files tab has for its branch. The Code reviews' quality figures are on the board's review list.
- **Security**, from ◉ Status: how the security review of every open pull request across the projects stands, worst first, up to 100 of them. The Code reviews tab shows each pass in full: what it covered, how its findings stand and what it examined.
- **In a conversation**: Preview ↗ opens the page its work is served on, and Tools holds a side question (/btw), answered beside the turn and never seen by the agent, the session's alarms (once or every day, never on a closed session), Publish a file (anyone with the link downloads it, up to 500 MiB) and the pull request attached by hand.
- **Notifications** for the pinned conversations, when one needs your answer, finishes its turn or fails. macOS asks for permission the first time there is one to follow; a click opens the conversation. They come from the live events the app follows while it runs, behind other apps too, so there are none once it is quit.
- **Smart home** (⚙ Settings → Accounts and access): the devices of your own Home Assistant and their states, the actions it offers and the events its automations listen for. An action or event is sent once and never again on its own; when its outcome is unknown, the devices are read before another can go.
- **For admins**: the server's CI rates (Server settings) and a project's database backup (its settings).

## Look

The Mac app and the iPhone and iPad app share one look with Briareus for Windows and Quest: the same warm palette (canvas, sidebar, raise, field, sunken, line, ink, muted and the clay accent), the same colour for each session status (working in the accent, idle green, waiting, interrupted or cancelled amber, failed red, closed grey), light or dark as the system says. The colours, text sizes, column widths and working indicator come from [briareus-contracts](https://github.com/okanetsolutions/briareus-contracts), whose generated `Mac/Core/BriareusTokens.swift` both apps compile; `Mac/App/Theme.swift` and `App/Theme.swift` only turn its values into SwiftUI colours and fonts. Don't edit that file here: change the tokens in briareus-contracts, then copy its `dist/swift/BriareusTokens.swift` over this one, and regenerate the project if the file is new. The iPhone and iPad app keeps the system's text styles, so Dynamic Type goes on working; the Mac uses the tokens' pixel sizes, as Windows does.

## Requirements

| To | You need |
| --- | --- |
| Build and run in the simulator | A Mac with Xcode 16 or later |
| Run the Mac app | macOS 14 or later, and an Apple developer account signed in to Xcode |
| Install on your own device | A free or paid Apple developer account signed in to Xcode |
| Distribute through TestFlight or the App Store | [Apple Developer Program](https://developer.apple.com/programs/) membership |
| Use the app in a car | iOS 26.4 or later, and a build made with Xcode 26.4 or later and signed with the CarPlay entitlement Apple granted to your team |
| Use the app | A Briareus server with the client API (`/api/v1`), reachable over HTTPS, and a token |
| Run the core tests only | Swift 5.9 or later, on macOS or Linux |

## Build and run

1. Clone this repository.
2. Open `Briareus.xcodeproj` and select the **Briareus** scheme.
3. Select an iPhone or iPad simulator and Run. The simulator needs no signing team.
4. For the Mac app, select the **Briareus Mac** scheme and **My Mac**, and Run. It keeps its token in the keychain under the team's access group, so it needs a signing team.

The checked-in project works without installing a generator. After adding or removing source files, regenerate it and commit the result:

```sh
python3 scripts/generate-project.py
```

The generator rewrites the project's build settings, so lasting changes to the bundle identifier, team or version belong in [scripts/generate-project.py](scripts/generate-project.py), not in Xcode's settings pane. CI fails when the checked-in project differs from what the generator produces.

## Deploy

A deployment has two halves: a Briareus server exposing the client API, and a signed build of this app on the device. Signing identities and provisioning profiles are intentionally not in this repository.

### 1. Prepare the server

1. Deploy a recent version of [Briareus](https://github.com/nadinyamaui/briareus) and publish it on an HTTPS hostname. Plain HTTP is refused by the app.
2. Issue the first token on the server with `npm run create-token -- --label Phone` (restart once if that run wrote `AUTH_SECRET`). The client API fails closed until then.
3. For voice notes, set `OPENAI_TRANSCRIBE_API_KEY` and `OPENAI_TRANSCRIBE_MODEL` on the server. Without them everything else works and the microphone explains what is missing.
4. If an access proxy such as Cloudflare Access protects the server, exempt only `/api/v1` and `/api/v1/*` from its interactive login. The token still guards every request. Do not exempt the whole hostname. The server's [client API guide](https://github.com/nadinyamaui/briareus/blob/main/docs/api-v1.md) has the exact steps.
5. Check the endpoint from outside your network, without cookies:

   ```sh
   curl -i https://briareus.example.com/api/v1/
   ```

   A `401` with `application/json` means the endpoint is reachable and waiting for a token. A redirect or an HTML page means a proxy still intercepts the path.

The app never changes server or proxy settings.

### 2. Make the app yours

The project ships with its maintainers' bundle identifier and signing team. To sign it with your own account, edit these values in [scripts/generate-project.py](scripts/generate-project.py):

| Setting | Where | Set it to |
| --- | --- | --- |
| `PRODUCT_BUNDLE_IDENTIFIER` | app and UI test targets | An identifier you own, such as `com.example.briareus` and `com.example.briareus.uitests` |
| `DEVELOPMENT_TEAM` | app and UI test targets | Your ten-character Apple team ID |
| `MARKETING_VERSION` | app target | The version users see, such as `1.0` |
| `CURRENT_PROJECT_VERSION` | app target | The build number; raise it for every upload |

Then regenerate the project:

```sh
python3 scripts/generate-project.py
```

Your team ID is under **Membership details** in the [Apple developer account](https://developer.apple.com/account). For a one-off build you can instead override the values on the `xcodebuild` command line, as the examples below do, and leave the repository untouched.

### 3. Install on your own device

1. Connect the iPhone or iPad, unlock it and trust the Mac. Turn on **Settings → Privacy & Security → Developer Mode** on the device.
2. In Xcode, check that your team appears under **Signing & Capabilities** with automatic signing on.
3. Select the device as the destination and Run.

With a free Apple account the build expires after seven days and must be reinstalled; a paid membership lasts a year.

### 4. Distribute through TestFlight or the App Store

One-time setup:

1. Register the bundle identifier under **Certificates, Identifiers & Profiles** in the developer account, or let Xcode's automatic signing do it.
2. Create the app in [App Store Connect](https://appstoreconnect.apple.com) with the same bundle identifier.

From Xcode:

1. Select **Any iOS Device (arm64)** as the destination.
2. **Product → Archive**.
3. In the Organizer, **Distribute App → App Store Connect → Upload**.

From the command line, archive first:

```sh
xcodebuild -project Briareus.xcodeproj -scheme Briareus -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/Briareus.xcarchive \
  DEVELOPMENT_TEAM=YOURTEAMID PRODUCT_BUNDLE_IDENTIFIER=com.example.briareus \
  CURRENT_PROJECT_VERSION=2 -allowProvisioningUpdates archive
```

Save this as `ExportOptions.plist`, outside the repository or left uncommitted:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>method</key><string>app-store-connect</string>
    <key>destination</key><string>upload</string>
    <key>teamID</key><string>YOURTEAMID</string>
    <key>signingStyle</key><string>automatic</string>
</dict></plist>
```

Then export and upload:

```sh
xcodebuild -exportArchive -archivePath build/Briareus.xcarchive \
  -exportOptionsPlist ExportOptions.plist -exportPath build/export \
  -allowProvisioningUpdates
```

Set `destination` to `export` to get an `.ipa` in `build/export` instead of uploading. On a machine without a signed-in Xcode, such as a CI runner, add `-authenticationKeyPath`, `-authenticationKeyID` and `-authenticationKeyIssuerID` with an [App Store Connect API key](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api), kept in the runner's secrets.

Once the build finishes processing in App Store Connect:

- **TestFlight, internal**: add members of your team under **TestFlight → Internal Testing**. They get the build at once.
- **TestFlight, external**: create a group and submit the build for beta review. Reviewers need a server address and a device token to get past pairing; put them in the test information.
- **App Store**: fill in the listing and the privacy answers, then submit for review with the same demo access.

The app declares that it uses no non-exempt encryption (`ITSAppUsesNonExemptEncryption` is false), so uploads are not held for export compliance. Microphone use starts on request for dictation or a hands-free walk.

### 5. Pair the app with the server

1. Issue a token: the first with `npm run create-token` on the server, later ones the same way. Give the device a name, choose the projects it may see, **Read**, **Manage** or **Admin**, and an expiry.
2. In the app, enter the public HTTPS server address (or its `/api/v1` URL) and the one-time token.

Issue one token per device. **Manage** permits paid agent starts, messages, GitHub changes and session deletion on the chosen projects; **Read** permits none of them; **Admin** reaches every project and the server's settings.

A revoked or expired token returns the app to pairing; issue a replacement. Forgetting the connection removes local credentials and saved conversations only. It does not revoke the server token or stop running agents.

### CarPlay

CarPlay lists an app only when it is signed with a CarPlay entitlement, and Apple grants those to a team on request. Briareus asks for the one for voice-based conversational apps, `com.apple.developer.carplay-voice-based-conversation`.

1. Request the entitlement for your team at [developer.apple.com/contact/carplay](https://developer.apple.com/contact/carplay/), in the voice-based conversational category.
2. Once granted, add the CarPlay capability to the app's identifier under **Certificates, Identifiers & Profiles**.
3. Set `CARPLAY_ON_DEVICE = True` in [scripts/generate-project.py](scripts/generate-project.py) and regenerate the project. Builds for a device are then signed with [App/Briareus-CarPlay.entitlements](App/Briareus-CarPlay.entitlements).

Until then the flag stays off: a build that asks for an entitlement its team does not have fails to sign. Builds for the simulator always carry it, since the simulator asks for no grant.

Pair on the phone first. With transcription off on the server the car still works through its lists, but nothing can be dictated.

### Releasing an update

1. Raise `CURRENT_PROJECT_VERSION`, and `MARKETING_VERSION` for a user-visible release, in the generator.
2. Regenerate the project and commit it.
3. Run the [validation](#validation) commands.
4. Archive and upload as above.

App Store Connect rejects an upload whose build number it has already seen for that version.

### Troubleshooting

| Symptom | Cause |
| --- | --- |
| The app shows a redirect or an HTML page while pairing | An access proxy still intercepts `/api/v1`, or the address points at the wrong host |
| The address is rejected | It is not HTTPS |
| Pairing reappears during use | The token was revoked or expired, or the server's `AUTH_SECRET` was rotated |
| A project is missing | The token does not include it |
| Write controls are missing | The token is Read only, or the server does not offer that operation |
| Briareus is missing from the CarPlay home screen | The build is not signed with the CarPlay entitlement, or the phone runs an iOS before 26.4 |
| The car says to connect on the iPhone | The phone is not paired, or was restarted and not unlocked since |
| The microphone explains that transcription is off | The server lacks the transcription settings from step 1 |
| Signing fails with "no profiles found" | The bundle identifier belongs to another team; choose your own in step 2 |
| Xcode changes disappear after regenerating | They were made in Xcode instead of in the generator |

## Project layout

| Path | Contents |
| --- | --- |
| `App/` | The iPhone and iPad app: the store, navigation and theme (the shared palette, see [Look](#look)) at the top, and the screens by tab in `Conversations/`, `Board/`, `Findings/` (Status and Usage), `Stats/`, `Settings/` and `Car/` (the CarPlay scene) |
| `Mac/` | The Mac app (`Mac/App`) and the core both apps compile (`Mac/Core`): the client API, models, saved-response cache, board, diff, Markdown and settings logic, what a car's screen says, and the design tokens from briareus-contracts (`BriareusTokens.swift`, generated, not edited here). No UIKit, AppKit or SwiftUI in the core |
| `MacTests/` | Core tests, run with `swift test` |
| `UITests/` | The pairing UI test, run in the simulator |
| `scripts/generate-project.py` | Generates `Briareus.xcodeproj` |
| `scripts/check_escape_hatches.py` | The structure ratchet CI runs (see [Validation](#validation)) |
| `CLAUDE.md`, `.ai/rules/`, `.claude/skills/` | How the apps are structured: layers, small views, shared components and tokens, with the architecture map and the review gate |
| `.github/workflows/ios.yml` | Continuous integration |

## Validation

```sh
swift test
```

```sh
xcodebuild -project Briareus.xcodeproj -scheme Briareus \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Briareus.xcodeproj -scheme "Briareus Mac" \
  -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build
```

```sh
xcodebuild -project Briareus.xcodeproj -scheme Briareus \
  -destination 'platform=iOS Simulator,name=iPhone 16' CODE_SIGNING_ALLOWED=NO test
```

Choose an installed simulator for the last command (`xcrun simctl list devices available`).

The GitHub Actions workflow runs on every pull request and on pushes to `main`, as parallel jobs:

| Job | What it checks |
| --- | --- |
| Core tests | The checked-in project matches the generator, then `swift test` |
| Structure guardrails | `scripts/check_escape_hatches.py` against the base: no new or growing view file over 300 lines, no more hard-coded radii, font sizes or colours, no networking in views, no UI framework in `Mac/Core` |
| Simulator build | Builds for the simulator and uploads a simulator `.app` zip |
| iPhone build | Builds the Release configuration for a physical device, unsigned |
| Mac build | Builds the Mac app, unsigned |
| Pairing UI test | Boots a simulator, runs the UI test and uploads the results |
| ios | Passes only when every job above passed; the one check to require in branch protection |
| Retry jobs without a runner | Skipped unless GitHub dropped a job for lack of a macOS runner and no other job failed or was cancelled |

The simulator artifact is not an installable IPA, and the workflow neither signs nor uploads to App Store Connect.

When GitHub has no macOS runner to give, it drops a job before its first step with the result `abandoned`. Both this workflow and **Release** then start `retry-runners.yml`, which runs those jobs again, up to five attempts in total, unless a newer run already covers the branch or another job in the run failed or was cancelled. A release of a tag pushed by hand is not retried.

A second workflow, **Release**, runs on every push to `main`, so each merged pull request becomes a [release](https://github.com/okanetsolutions/briareus-swift/releases), as Briareus for Windows does. It tags the merged commit with the next minor version (`v1.1.0`, `v1.2.0`, …) and builds with that version and the commit count as the build number, without committing them back. The release attaches `Briareus-mac.zip` and `Briareus-iphone-simulator.zip`. The Mac app is signed ad hoc: macOS asks to confirm the first launch (right-click → Open), and without the team's keychain access group the app keeps its token in the login keychain. Pushing a `v*` tag by hand releases that tag as it is.

Tests exercise the saved-response cache, origin validation, credential headers, operation bodies, redirect rejection, non-JSON responses, expiry, rate limiting, write timeouts without retry, revocation, response compatibility, transcript cursor and deduplication, runtime selection, the link's state on a weak or lost connection with the poll intervals and read retries it sets, pull request file paging, diff line numbering, board rows, filters, errands, issue nesting, and conversations and pull requests as a car's screen words them. The simulator test verifies pairing and HTTP rejection without a live server or a real token.

Manual acceptance with a deployed test project:

- Pair with a Read-only token; verify only its projects appear and mutation controls are absent.
- Pair with Manage, start a conversation, send a follow-up and check the Mac app sees it once.
- Open a conversation whose agent ran tools, commands and git steps; verify the transcript shows only the messages, questions and turn endings.
- Background/foreground and leave/reopen the conversation; verify it opens at once on the saved transcript, then shows incremental updates and no duplicate events.
- Quit and relaunch the app; verify projects appear before the server answers and refresh afterwards.
- Test a question, queued follow-up, stop, rename, close and reopen; confirm before deleting a disposable session.
- Open the pull requests and compare labels, conflicts, checks and filters against the Mac app's board; open a pull request and compare checks, reviews and code reviews. The actions start paid agents and may write to GitHub.
- Open CI/CD statistics from Status on both apps, switch the window, project and checks or statuses, load more runs, and compare the figures.
- Revoke the token on the server (`npm run create-token -- --revoke`) during polling and verify pairing appears; also test self-revocation and local-only forgetting.
- Record a voice note in a conversation and in a new one; verify its text lands at the end of the box, that discarding sends nothing, that a Read-only token shows no microphone, and that a server without transcription explains what it is missing when the microphone is pressed.
- Lose networking during a write; refresh and check the outcome before submitting it again.
- With the Network Link Conditioner on 100% Loss, verify the offline notice appears on both apps, saved screens stay readable and nothing is asked; switch it off and verify the notice goes and screens refresh within seconds. On Very Bad Network, verify a conversation still updates, more slowly.
- Open a Run screen on both apps with the served app stopped: check the message and its code replace Cloudflare's page and that starting the app shows its page without a reload. Leave it stopped for two minutes and check Try again; leave the screen meanwhile and check nothing is asked. With the page up, stop the app and send a form: check it is not sent again, that Return while the message shows sends nothing, and that Back to the page brings the form back. With a page at an address with a `#fragment`, reload it with the app stopped and start the app: the page comes back at the same fragment. On the Mac, detach the Run tab while it is being tried and check it goes on in its window and, when that closes, stops unless the tab goes back to a pane on show.
- Test Dynamic Type, VoiceOver, landscape, dark mode, an iPad and a physical iPhone.
- On an iPhone with headphones, start Modo paseo from Status, confirm the paid call, lock the phone and ask for a session by name and a follow-up about its latest answer. Change a session to waiting from another client and check for one announcement. Check “Terminar paseo”, closing the screen, unplugging headphones and revoking the token all release the microphone.
- In CarPlay, with the phone locked: choose a project and a conversation, dictate a message, answer no and yes when it is shown, and check the Mac app sees it once. Start a conversation, stop the agent, look at a pull request's checks, start an errand on it, check that music comes back after each dictation and that the app never speaks. Check that every list opens from the voice screen and that none goes deeper than two screens.
- On a Mac, choose a project and a conversation, resize the window, and check the conversation goes on updating with another app in front.

## Boundaries

The iPhone and iPad app has what the Mac app has, except what needs the Mac itself and the lighter lists below: SSH and SFTP sessions (run by the Mac's own `ssh` and `sftp`), the music player and WhatsApp Web. The API offers no push notifications.

- Only iPhone offers **Status → Modo paseo → Iniciar paseo con GPT-Live** for walks with the screen locked. It needs Manage or Admin, microphone access, internet and a server offering `POST /live-voice` with `OPENAI_LIVE_API_KEY` in the server process. The server account pays for the call and tool delegation. The iPhone uses WebRTC to speak Spanish and reads the latest session states about every 30 seconds. Ask follow-ups naturally or say “Terminar paseo”. It cannot send instructions to agents or approve actions. The Mac, iPad and CarPlay interfaces stay unchanged.
- A project's conversation list on the iPhone and iPad is kept light: a row opens its conversation (on an iPad, holding it also offers Open in New Window), and there is no ☑ Select for closing or deleting several at once, as the Mac's sidebar has. A conversation's own menu renames, pins, closes, reopens and deletes it.
- A conversation keeps its place in that list while it works, so one working beyond the first 50 rows shows after Show more; the Status tab lists every working conversation.
- These stay on the Mac, to keep the iPhone and iPad app light: a pull request's checks one by one, its commits, the decisions on its review findings, the security pass in full and the review quality figures; the Security screen; archive downloads; a session's alarms (a message that starts with `/btw` asks a side question there too), published files, linked pull request and preview link; CI rates and database backups; Smart home; and notifications of pinned conversations.
- When a new conversation's start is not answered, the Mac checks on that page whether it began; the iPhone and iPad send you back to the project's list, which shows it if it did.
- In a car the agent's replies are not shown or read aloud: the screen says what a conversation is doing and what it asks, and the transcript, file changes and diffs stay on the phone. Search, and a branch that is not on the list, need the phone too, as does pairing.
- CarPlay lists show as many rows as the car allows, fewer while it moves; the rest are on the phone.
- Diffs GitHub does not return (binary or very large files) open on GitHub instead.
- Review and the board's other errands always use the runtime configured on the server.
- A pull request's labels and conflicts come from the board, which lists open pull requests only, so a merged or closed one shows neither.
- Starting an epic, which picks an orchestrator's and its workers' models, is not offered by the apps.
- On the iPhone and iPad, 📚 beside 📎 in a conversation and a new conversation (and Saved prompts in an errand's sheet) adds a saved prompt to the box; saving the text as a prompt, editing and deleting prompts are on the Mac's 📚.
- A project's GitHub account health check runs only when an admin taps (or, on the Mac, clicks) Check GitHub account, and its answer is kept only while that project's settings are open, across their tabs: nothing polls it or caches it, on the iPhone and iPad as on the Mac. The check is one request; leaving or covering the screen while it runs does not cancel it, and its answer is there on return.
- Project settings, and with them the GitHub account check, are for admin tokens. Any token that can read a project sees which GitHub account serves it on its board, under the lists, and on each pull request (the iPhone and iPad under its description, the Mac in its sidebar), read only on a tap or click (`GET /github/account`, which asks GitHub nothing), at most once per screen (a refusal on the same screen shares the read), and never polled or kept once the screen goes.
- GitHub's refusals on the board, an issue or a pull request name the project's GitHub account once it is read (`GET /github/account`, which asks GitHub nothing): only while a refusal is shown, once, and never polled or kept, on the iPhone and iPad as on the Mac. Until then, or without that route, they say "the project's GitHub account".
- A project whose GitHub account has no usable token, or with neither an account nor `GITHUB_TOKEN`, is told apart only by the core's own 503 `no GitHub token for <repo>`, which is the same for both; the phone and the Mac say which once the project's account is read on that screen, and both causes until then, and point to ⚙ Settings → GitHub accounts. CarPlay says it in a few words, in a list's "Could not load" and in the alert after a merge, a comment or any other car action.

## Security and privacy

- HTTPS is required. The transport has no cookies or HTTP cache, [refuses all redirects](https://developer.apple.com/documentation/foundation/urlsessiontaskdelegate/urlsession(_:task:willperformhttpredirection:newrequest:completionhandler:)), and never automatically retries a write.
- No shared secret is built into the app. Each device holds its own token, in Keychain, scoped by canonical server origin and never leaving the device. On a Mac it is readable [while unlocked](https://developer.apple.com/documentation/security/ksecattraccessiblewhenunlockedthisdeviceonly); on an iPhone or iPad [from the first unlock after a restart](https://developer.apple.com/documentation/security/ksecattraccessibleafterfirstunlockthisdeviceonly), since in a car the app runs with the phone locked.
- Only the server origin is saved in UserDefaults; the privacy manifest declares that use.
- Saved responses live in the app's Caches directory, [protected until the first unlock after a restart](https://developer.apple.com/documentation/foundation/fileprotectiontype/completeuntilfirstuserauthentication) for the same reason, and are left out of backups. They are erased when the connection is forgotten, revoked, expired or replaced by another device token, and entries untouched for 30 days are dropped.
- During a confirmed walk, microphone audio goes directly to OpenAI over WebRTC. GPT-Live also receives brief status reports, scoped session metadata and, on a detail lookup, excerpts of the latest assistant text and pending question. Treat this as sharing work data with OpenAI. The phone keeps captions in memory for the call. The OpenAI key stays on the server and the Briareus token stays out of the voice channel.
- Voice notes, and what is dictated in a car, are sent to your server for transcription and nowhere else by the app.
- No analytics or third-party tracking SDK is included. Your server processes conversations under its own policies.
