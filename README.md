# BCTask

A native macOS menu-bar todo app with near-opaque graphite panels and muted teal
accents. The panels stay dark in either Mac appearance. The controls use Liquid
Glass on macOS 26+ with the current SDK and native frosted material on earlier
systems. Increase Contrast and Reduce Transparency give the panels an opaque background.
It lives in the menu bar, toggles a movable main surface on repeated menu-bar
clicks, supports list and kanban views, keeps a free-form note (with
automatically detected, clickable links) on every task, archives completed
tasks after one hour, exposes the archive, and shows every pinned task as
a scrolling ticker in the menu bar.

## Requirements

- macOS 13.0 or later
- Apple Swift toolchain (developed and verified with Command Line Tools only;
  no full Xcode required)
- Swift Package Manager downloads the pinned Sparkle framework for app updates.

## Download and update

Open the **BCTask .dmg** from [GitHub Releases](https://github.com/gustavocaiano/bctask/releases/latest).
Drag BCTask onto the Applications folder in the installer window, eject the
disk image and open BCTask from Applications. Quit an older running copy
before replacing it. If you installed it in `~/Applications`, drag the new
copy into that folder. The download supports Apple silicon and Intel.
Task data stays in `~/Library/Application Support/BCTask/`.

Right-click the BCTask checkmark in the menu bar and choose **Check for Updates…**.
Sparkle checks the signed feed and offers to install a newer version and
relaunch. Checks are manual by default. These builds are ad-hoc signed.
macOS may require first-launch approval in System Settings → Privacy & Security.

## Build and test

- `scripts/test.sh` — canonical test runner. Bare
  `swift test` silently discovers zero tests on CLT-only machines because the
  Swift Testing framework lives outside the SDK; the script derives the needed
  framework/plugin paths from the active developer directory, passes them to
  every target, and fails unless both discovery canaries actually ran and the
  summary clearly reports a passing nonzero test count.
- CLT-only retry policy: on a CommandLineTools developer dir, the SwiftPM test
  helper can lose the trailing summary after the test process exits normally
  (`swift test` status 0, no `Test run with N tests` line — the known helper
  stream-loss defect, see `.slim/debug/swift-testing-midrun-exit.md`). The
  wrapper retries ONLY that shape of run, up to 12 attempts total, labeling
  each retry `CLT transport retry N/12`. A nonzero `swift test` status, a
  zero/nonpassing summary, or a complete summary missing a discovery canary
  fails immediately with no retry. A full-Xcode (or unknown) developer dir
  runs exactly one attempt. GitHub Actions uses full Xcode.
- `swift build` — debug build.
- `swift build -c release` — release build.

## Install and run the app

- `scripts/install-app.sh` — one-command user-local install (default
  `release`). It builds, assembles, and signs the bundle via the canonical
  `scripts/make-app.sh`, then installs (or replaces) it at
  `${BCTASK_INSTALL_DIR:-$HOME/Applications}/BCTask.app` without sudo. It
  never deletes anything outside that exact destination bundle, keeps paths
  with spaces working, requests Spotlight metadata import and
  LaunchServices registration when those system tools are present
  (nonfatal if the indexing tool declines), and prints exact
  launch/reinstall guidance.
- `scripts/install-app.sh debug` — install a debug build instead.
- `scripts/make-app.sh [debug|release]` — only assemble the `.app` bundle
  in `.build/BCTask.app` (asserts `LSUIElement=true`, the plist minimum OS
  (13.0), the executable's Mach-O minimum OS, and strict signature
  verification) without installing it.

Launch the installed app:

```sh
open -a BCTask
# or, explicitly:
open "$HOME/Applications/BCTask.app"
```

Behavior notes:

- **Spotlight discovers only the installed app.** A bundle left in
  `.build/` is not registered with LaunchServices and will not appear in
  Spotlight search; install with `scripts/install-app.sh` so Spotlight and
  `open -a` both find it.
- **Reopening while running surfaces the main panel.** Launching BCTask
  again while an instance is already running (Spotlight, Finder double
  click, or `open -a BCTask`) now brings the already-running instance's
  main task surface forward instead of doing nothing; no second process is
  started.
- **Menu-bar-only live feel.** Launching the app shows and focuses the main
  surface immediately; there is no Dock icon and no app-switcher entry, and
  the menu-bar item is an image-only checkmark (a checkmark SF Symbol with
  "BCTask" as its accessibility label/tooltip, no visible title text next
  to the icon).

CI produces one ad-hoc signed bundle for Apple silicon and Intel. Update
archives and the appcast are additionally signed with the project's Ed25519
release key.

## Using BCTask

- An image-only checkmark appears in the menu bar (its accessibility
  label and tooltip are "BCTask"). **Left-click** toggles the main task
  surface; **right-click** (or Control-click) opens a small menu with
  Show/Hide, Check for Updates and Quit. The app is menu-bar-only: no Dock icon, no app
  switcher entry.
- The main surface is one retained, movable, resizable window (minimum
  720×520, opening at 860×680). Its position and size persist between
  launches. Hiding it does not rebuild its content, so draft text and
  focus survive toggles.
- The archival catch-up sweep runs at launch, periodically while running,
  when the app becomes active, and when the Mac wakes or the session becomes
  active, so completed tasks archive on time even after sleep.
- Pin/unpin any task to show it in the menu bar as a fixed-width (160 pt)
  ticker, one per pinned task, next to the checkmark. A title that fits sits
  still, centered; a longer one scrolls right to left in a loop, like an LED
  sign, pausing briefly at its start on every pass. Click a ticker to drop
  the task's card (notes, links, status) just below it; click the ticker
  again, or close the card, to hide it. Hiding never unpins the task and
  never drops an open notes draft; pinning never opens a card by itself.
  While shown, a card floats above other windows and stays visible across
  Spaces and full-screen apps. Pin state persists across launches.
  `Command-P` pins or unpins the focused task.
- Select part of a task title or note with the pointer and press `Command-C`
  to copy that exact text. The ellipsis menu also offers **Copy title** and
  **Copy note**, including text clipped in previews. The status pill opens
  the available moves.
- Any task (active or archived) can be deleted permanently from its ellipsis
  menu, or with `Command-Delete` for the focused active task. Deletion
  is immediate — there is no archive step and no undo. Deleting a pinned task
  also removes its ticker (and closes its card).
- The pin now mirrors "currently in Doing": moving a task to Doing pins it
  automatically and its ticker appears; moving it to Todo or Done unpins it,
  and its ticker (with any open card) goes away. Manual pin/unpin (button or
  `Command-P`) still works and lasts until the task's next status change.
- In Kanban, the ellipsis menu also contains note editing and pinning.
  Drag the three-line handle onto any part of another Todo, Doing, or Done column
  to change its status. Empty columns and the whitespace below cards are drop
  targets. Dragging never manually reorders cards within a column; the existing
  most-recently-updated ordering remains authoritative. The status menu also
  moves cards between columns.
- Every task can carry a **note**: a free-form description where URLs
  (web links, mail addresses) are detected automatically and open in your
  default browser when clicked. Open the editor from the note button in the
  list or pinned card, or from the ellipsis menu in Kanban. Click **Done**
  or press `Escape` to save and close. Notes show as a clipped preview in the
  list (3 lines), on Kanban cards (2 lines), in archive rows (2 lines), and
  scrollable in the pinned task's card — always with working links.
- Notes commit only when the editor closes — typing never saves
  per keystroke, and closing an unchanged editor writes nothing, so the
  most-recently-updated ordering never shuffles from a note you merely
  glanced at. Editing notes bumps the task to the top of the list, like any
  other change. Archived tasks are immutable, so their notes stay read-only
  (restoring the task makes them editable again). Notes persist in the task
  file at document schema 2. Data from older builds still loads — pre-notes
  files come up with empty notes — and the first change rewrites the file at
  the new version. An older app build refuses a schema-2 file outright
  (its locked state) instead of re-saving it without the notes key and
  silently deleting every note. Concurrent editors are guarded too: the
  main surface and a pinned task's card can both edit one task's notes, and a
  close whose stored text has moved underneath it is refused with an error
  — the editor stays open, and closing it again overwrites deliberately.

### Keyboard shortcuts (while the main surface is key)

- `Command-N` — focus the new-task field
- `Escape` — while editing, leave the new-task field without clearing its
  draft; while the notes editor is focused, save and close the notes editor;
  otherwise hide the main panel (the app remains available in the menu
  bar)
- `Tab` — toggle List ↔ Kanban while viewing active tasks
  - While typing a new task, Tab is intentionally ignored. Press `Escape`
    first, then `Tab` to switch views.
- `Up` / `Down` — move task focus
- `Command-Left` / `Command-Right` — move the focused task backward/forward
  through Todo → Doing → Done
- `Command-P` — pin or unpin the focused task
- `Command-Delete` — delete the focused task (while typing a new task,
  Command-Delete keeps its standard text behavior and is not a delete
  shortcut)
- While the **notes editor** holds keyboard focus, every shortcut above is
  suspended: arrow keys move the caret, `Tab` and `Escape` keep their text
  meanings, and `Command-Delete` / `Command-Left` / `Command-Right` stay
  standard text edits. One editor is open at a time; opening another row's or
  card's editor saves the current draft first.

## Project layout

- `Sources/BCTaskCore` — domain and persistence (`TaskStore`, `TaskItem`,
  document codec, file store).
- `Sources/BCTask` — application: SwiftUI views, `AppModel`, and the AppKit
  status-item/panel/lifecycle controller (`StatusItemPanelsController`,
  `KeyCommandTranslator`).
- `Tests/BCTaskCoreTests`, `Tests/BCTaskAppTests` — domain, persistence, and
  app-behavior tests (Swift Testing).
- `scripts/test.sh`, `scripts/make-app.sh`, `scripts/install-app.sh` —
  canonical test runner, bundle assembly, and user-local installer.

## Publishing

Increase `CFBundleShortVersionString` and `CFBundleVersion` in
`Support/Info.plist` for each release. After integration, push a matching
`vX.Y.Z` tag. CI tests the universal app, rehearses a signed upgrade and
builds the Finder installer from the release zip. A hosted Mac mounts the
DMG, drags the app into Applications and exercises the installed copy.
The tag job publishes the DMG for first installs and the zip and signed
`appcast.xml` for Sparkle updates.

To package an existing release, manually run the **macOS installer** workflow
on a ref with the matching app version. It reads the published zip and
produces the verified **BCTask-DMG** artifact for attachment to that release.

The tag job reads the GitHub Actions secret `SPARKLE_PRIVATE_KEY`.
Its public counterpart is `SUPublicEDKey` in the bundle. Keep the original
private key in secure backup storage for future updates.
