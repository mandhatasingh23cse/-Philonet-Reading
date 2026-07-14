# Philonet Reading Timer (iOS)

A read-it-later app: share an article from Safari, read it in-app, and the
app tracks how long you actually spend reading it — pausing when you leave
the app and resuming when you come back, with time persisted safely across
backgrounding, force-quits, and crashes.

## Repo layout

```
PhilonetReadingTimer/
├── PhilonetReadingTimer/        Main app target (SwiftUI)
│   ├── PhilonetApp.swift        App entry point, scenePhase → pause/resume wiring
│   └── Views/
│       ├── ArticleListView.swift    Home screen (list of saved articles)
│       ├── ArticleRowView.swift     One row: title, host, accumulated time
│       ├── ArticleReaderView.swift  WebView + timer HUD + debug button
│       ├── WebView.swift            WKWebView wrapper
│       └── DebugPanelView.swift     Disk/memory state + merge event log
├── PhilonetShared/              Code shared by the app and the extension
│   ├── Models/
│   │   ├── Article.swift            Saved-article metadata
│   │   └── ReadingTimeRecord.swift  Authoritative on-disk time record
│   ├── Persistence/
│   │   ├── ArticleStore.swift       Article list, App-Group JSON file
│   │   └── ReadingTimeStore.swift   ★ the merge rules live here
│   └── Timer/
│       └── ReadingTimerEngine.swift ★ tick/flush/reload policy
└── PhilonetShareExtension/      Share Extension target
    ├── ShareViewController.swift    Extracts URL from Safari's share sheet
    ├── ShareView.swift              Title-confirmation UI
    └── Info.plist                   NSExtensionActivationRule (web URLs only)
```

## The merge rules (the actual point of this assignment)

Reading time is tracked with a strict split between **memory** and **disk**:

- **Disk** (`ReadingTimeRecord.committedSeconds`, in `ReadingTimeStore`) is
  the single source of truth for "how long has this article accumulated
  in total." It is written to an App-Group-shared JSON file, one per
  article, using write-temp-then-`replaceItemAt` so a crash mid-write can
  never leave a torn/corrupt file.
- **Memory** (`ReadingTimerEngine.pendingDelta`) only ever holds "seconds
  elapsed *since the last flush*" — never a total of its own. It ticks up
  once a second while a session is active.

Every 5 seconds, and immediately whenever the app is about to leave the
foreground (`scenePhase` → `.inactive`/`.background`) or the reader view
disappears, the pending delta is **flushed**: added to disk, then reset to
zero in memory.

That shape gives the two required guarantees almost for free:

1. **Time never jumps backward.** The only place `committedSeconds` is
   ever written is `record.committedSeconds = before + delta`, and
   `delta` is always `>= 0`. There is no code path that assigns a smaller
   value. If the app crashes, the unflushed in-memory delta (at most 5s)
   is simply lost — disk is untouched, so the next thing anyone reads is
   still `>=` the last value ever shown to the user.

2. **Time is never counted twice.** Every flush carries a fresh,
   unique `flushToken` (UUID). Before applying a delta, `commitDelta`
   checks it against the `lastFlushToken` already on disk; a match means
   this exact flush was already applied (e.g. a retried call after a
   write actually succeeded but the in-process acknowledgment was lost),
   and it's a no-op. Because `pendingDelta` resets to `0` the instant a
   flush is accepted, the same wall-clock seconds can never appear in two
   different flushes either.

On a cold launch — including recovering from a crash mid-session — the
app does **not** try to reconstruct the lost in-memory delta. It just
calls `reload()`, which reads `committedSeconds` from disk as the new
baseline and starts a fresh session with `pendingDelta = 0`. This is the
simplest rule that still satisfies both guarantees above; the tradeoff is
a bounded, explicit worst-case loss window (`flushInterval`, 5s) rather
than an attempt at heroic recovery that could risk double-counting.

The **Debug Panel** (bug icon in the reader toolbar) surfaces this
directly: committed-on-disk vs. pending-in-memory vs. displayed total,
the last flush token/session id, and a live, timestamped log of every
flush/skip/reload decision as it happens — so you can background the app
mid-read, kill it from the app switcher, relaunch, and watch the log
explain exactly what was kept and what was (intentionally) dropped.

## Building and demoing with no Mac (GitHub Actions + Appetize.io)

The whole project is set up so you never need to open Xcode locally. The
`.xcodeproj` isn't checked in at all — instead `project.yml`
([XcodeGen](https://github.com/yonaskolb/XcodeGen) format) describes both
targets, App Groups, and how the extension embeds into the app, and
`.github/workflows/build-for-appetize.yml` generates the project and
builds it **for the iOS Simulator** (no code signing needed at all) on
GitHub's free hosted macOS runners.

1. Push this repo to GitHub.
2. Go to the **Actions** tab → "Build for Appetize" → **Run workflow**
   (or just push to `main`, which triggers it automatically).
3. When it finishes (a few minutes), open the run → the
   `philonet-simulator-build` artifact is a zipped `.app` built for
   `iphonesimulator`.
4. Download and unzip it, then go to **[appetize.io](https://appetize.io)**
   → "Upload your app or game" → upload the `.app` folder (re-zip it if
   the site asks for a `.zip`/`.app.zip`) → choose an iPhone device and
   iOS version. Appetize gives you a **public URL** that streams a real,
   interactive iOS Simulator running your app, fully in the browser —
   no Mac or iPhone involved on your end.
5. In that streamed session: open Safari (it's a full simulator image,
   so all system apps are present), navigate to an article, tap **Share**
   → **Save to Philonet** to test the share flow; then switch to the
   Philonet app to see it in the list, open it, and let it run to watch
   the timer/debug panel. Appetize also lets you record the session
   directly, or you can screen-record the browser tab — either works for
   the demo video deliverable.

Optional: if you create a free Appetize account and add its API token as
a GitHub Actions secret named `APPETIZE_API_TOKEN` (repo **Settings →
Secrets and variables → Actions**), the workflow's last step uploads the
build to Appetize automatically and prints the public URL in the job log
— skips step 4's manual upload on every run.

**If you ever do get access to a Mac later:** the same `project.yml`
works locally — install XcodeGen (`brew install xcodegen`), run
`xcodegen generate` in the repo root, and open the resulting
`PhilonetReadingTimer.xcodeproj` directly; no manual target/App-Group
setup needed, it's all declared in `project.yml`.

## Known simplifications / explicit scope cuts

- No article content caching — reader always loads live over the
  network via `WKWebView`.
- No auth/sync — everything is local to the device via the App Group
  container.
- Title on share is whatever Safari hands over (or the URL itself);
  there's no article-metadata scraping (og:title, Readability, etc).
- One flush interval (5s) is used everywhere rather than being
  configurable; called out here because it's the actual knob that trades
  off "possible data loss on crash" vs. "disk write frequency."
