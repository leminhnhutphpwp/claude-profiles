# Claude Profiles

Manages several Claude Desktop profiles on one machine: runs them side by side and imports
missing Claude Code sessions from one profile into another. Two independent implementations live
here:

- `macos/` — native macOS app (SwiftUI, macOS 13+). Most of this file describes it.
- `linux/` — the Linux version the owner runs on Linux Mint (Python 3 + GTK 3). It came first;
  the macOS app ports its behaviour. Do not convert one app into the other or share code between
  them unless asked; the platform mechanics differ (see "Profiles").

[SPEC.md](SPEC.md) is the shared product spec — features, look, exact Vietnamese strings, size
and date formats, and the `--check` CLI contract. Change it together with the code, on both
platforms, or note the difference in that platform's README.

Both follow the same session data format, the same import rules and the same safety limits below.
The root `README.md` (GitHub landing page) and `macos/README.md` are in English;
`linux/README.md` is in Vietnamese; this file is the English brief for agents. Talk to the owner in Vietnamese; code,
comments and commit messages stay in English.

## What this app is — and is not

It is a **profile manager**. Each profile is a separate Claude Desktop data folder that the user
signed into by hand. The app only reads what is already on disk and starts/raises/stops the
official Claude.app.

It is **not** an account pool, rotator or login helper. Never add any of the following, even if a
task seems to ask for it — stop and ask the owner instead:

- storing, reading, copying or forwarding passwords, OAuth tokens, cookies, session keys or
  anything from the Keychain (`config.json` holds `oauth:tokenCache*`: never read those keys);
- signing in on the user's behalf, switching accounts automatically, or spreading work across
  accounts to get around usage limits;
- copying login state between profiles (Cookies, Local Storage, IndexedDB, `config.json`);
- any network call. The app has no networking code and should stay that way;
- patching, re-signing or duplicating `Claude.app`, or changing system settings, SIP or Gatekeeper.

From `config.json` the code reads exactly two values: `lastKnownAccountUuid` and
`sshTransportFlagLastAnswer.orgUuid`. Keep it that way.

## Layout (macOS app, under `macos/`)

```
Package.swift                 SwiftPM: library ProfilesCore + executable ClaudeProfiles
Sources/ProfilesCore/
  Profiles.swift              Paths, Profile (main / accN), account lookup, nicknames
  Processes.swift             find running instances, launch, raise, deep link, quit
  Sessions.swift              read session records/transcripts, compute missing, import
  CommandLine.swift           --check / --missing / --import
Sources/ClaudeProfiles/
  main.swift                  CLI dispatch, App scene, Dock menu, appearance menu
  Model.swift                 AppModel (ObservableObject), confirmations, actions
  Views.swift                 NavigationSplitView UI, glass background, tables
scripts/make-icon.swift       draws Resources/icon-1024.png
install.sh                    build, bundle (.icns, Info.plist, ad-hoc sign), copy to ~/Applications
```

Build and check without the UI:

```bash
cd macos
swift build -c release
.build/release/ClaudeProfiles --check
```

Only Command Line Tools are installed (no full Xcode); `swift build` works, `xcodebuild` does not.
The `xcrun: unable to lookup item 'PlatformPath'` lines during a build are harmless.

## Layout (Linux app, under `linux/`)

```
claude-profiles               entry script: CLI flags, otherwise the GTK window
claude_profiles/
  core.py                     paths, Profile (main / accN), account lookup, nicknames,
                              SessionWorld (records, markers, transcripts, missing), import, formats
  processes.py                running detection, clean env, launch / raise / deep link, quit
  cli.py                      --check / --missing / --import
  gui.py                      GTK 3 window: sidebar, header bar, tabs, dialogs
icons/                        claude-profiles-{48,64,128,256}.png, exported from macos/Resources/icon-1024.png
tests/test_core.py            import rules on a fake home (CLAUDE_PROFILES_ROOT)
install.sh                    ~/.local/bin link, hicolor icons, .desktop entry with one action per profile
```

Run and check without the UI (no build step; needs python3-gi and gir1.2-gtk-3.0):

```bash
cd linux
./claude-profiles --check
python3 -m unittest discover -s tests
```

Linux facts the Linux app depends on: `SingletonLock` in userData points to `<host>-<pid>`; a
profile runs if that PID is Claude **and** holds open files under that userData folder
(`/proc/<pid>/environ` is useless: Chromium overwrites it). Launching `claude-desktop` with the
profile's `XDG_CONFIG_HOME` hands the command line (deep link or nothing) to the running instance,
which raises its window. In a `CLAUDE_PROFILES_ROOT` sandbox every profile shows as stopped.

## Profiles

| Profile | macOS userData | Linux userData | Claude Code config |
|---|---|---|---|
| main | `~/Library/Application Support/Claude` | `~/.config/Claude` | `~/.claude` |
| accN | `~/Library/Application Support/Claude-accN` | `~/.config-accN/Claude` (via `XDG_CONFIG_HOME`) | `~/.claude-accN` |

On Linux, `SingletonLock` in userData tells whether a profile runs, and deep links reach the
right instance through the command line. None of that holds on macOS:

`~/.claude-profiles/*` (the owner's older CLI-only setup) is not a profile of this app; leave it alone.

`Claude-3p` (Claude's own third-party inference mode: gateway, Bedrock, Vertex…) is not a separate
profile either. On Linux it is the **second userData folder of the same profile**
(`<xdg>/Claude-3p`, with its own `config.json`, account folder and session records; transcripts stay
in the same Claude Code config dir). The Linux app: a profile runs if either folder holds a live
`SingletonLock`; the folder in use (the "existing" list and the import target) is the one with a live
lock, otherwise the one whose `config.json` was written last; records and delete markers are read from
both folders of every profile, so sessions move between normal and third-party mode like between
profiles. The macOS app does not handle `Claude-3p` yet.

macOS facts the macOS app depends on (verified on Claude Desktop 5.11492):

- No `SingletonLock` on macOS. A profile is "running" if a process whose executable ends in
  `.app/Contents/MacOS/Claude` has a matching `--user-data-dir` (none = main). Read argv with
  `KERN_PROCARGS2`. Never start a second process on a folder that is already running.
- Every instance writes to the same `~/Library/Logs/Claude/main.log` without a PID, so logs
  cannot identify a profile's account. Use the profile's own `config.json`.
- Launch through LaunchServices: `open -n -a Claude.app --env CLAUDE_CONFIG_DIR=… --args
  --user-data-dir=…`, with an environment stripped of `CLAUDE_CONFIG_DIR`, `CLAUDECODE*` and
  every other `CLAUDE_*` variable. The child is then owned by launchd, not by this app, and a
  launch from inside a Claude Code session does not leak that session's account.
- All instances share one bundle id, so `open claude://…` goes to whichever instance
  LaunchServices picks. Deep links are sent as a `GURL` Apple Event to the exact PID; "bring to
  front" sends `aevt/rapp` to the PID. This needs the user's Automation permission once.
- Quit = SIGTERM, then wait up to 15 s for the process to exit.

## Session data

- Records: `<userData>/claude-code-sessions/<accountId>/<orgId>/local_<uuid>.json`. Fields used:
  `sessionId`, `cliSessionId`, `previousCliSessionIds`, `title`, `cwd`, `lastActivityAt` (ms),
  `completedTurns`, `isArchived`.
- Deleted marker: `deleted_<id>` in the same folder (`<id>` may be the local uuid or a CLI id).
- Transcripts: `<config>/projects/<encoded cwd>/<cliSessionId>.jsonl`, plus an optional folder of
  the same name. Found by scanning, not by re-encoding the cwd.
- Claude Desktop reads records only at startup.

## Import rules (do not loosen)

A session is "missing" for a target profile if a `local_*.json` exists in any account/org folder
of any profile other than the target folder, and:

- none of its ids (`local_<uuid>`, uuid, `cliSessionId`, `previousCliSessionIds`) is already in
  the target;
- it has no `deleted_` marker in the target profile, in the profile it comes from, or in its own
  folder (a marker in some third profile does not count: the session is still alive in its source,
  which is what lets sessions move back and forth). A marker holds the deletion time in ms; one
  older than the record's `lastActivityAt` does not count (the session was used after it was
  deleted) — unless the user named that id explicitly
  (`--allow-deleted`); the UI never offers deleted sessions;
- its transcript exists somewhere. Never build a record from a transcript: a transcript without
  a record is usually a branch of another session.

Duplicates: keep the newest by `lastActivityAt`, then `completedTurns`, then file mtime.

Import, in this order:

1. back up the whole target account folder to
   `~/Library/Application Support/ClaudeProfiles/backups/<profile>-<timestamp>/` with a
   `manifest.json` of everything added;
2. copy missing transcripts into the target config dir — copy, never symlink, so two accounts
   never write the same file; never overwrite an existing file;
3. write each record with `O_CREAT | O_EXCL` (never overwrite).

Default is list-only; import only ids the user chose. Never restart Claude by yourself after an
import — tell the user, and restart only from an explicit button press plus confirmation.

## Testing safely

The owner's real profiles hold live sessions, possibly including the one you are running in.

- Do not import into, restart or quit a real running profile to test. Use a copy:
  set `CLAUDE_PROFILES_ROOT=<dir>` and the core treats `<dir>` as the home folder. Build the copy
  with APFS clones (`cp -c -R`) so 6+ GB of transcripts cost no space.
- Running-state detection always looks at the real disk, so in a sandbox every profile shows as
  stopped. Do not click Open / Restart / Quit in a sandboxed UI: they act on the real Claude.app.
- UI screenshots: launch with `-select acc1` and/or `-tab existing` to preselect a profile or tab,
  `-appearance light|dark` to force the look; capture the window with `screencapture -l <id>`.

## Working agreements

- Do not commit or push unless the owner asks in that request.
- After changing macOS code: `cd macos && swift build -c release`, run `--check` on real data (read-only), and for
  UI changes rebuild with `macos/install.sh` and look at a screenshot.
- UI text is Vietnamese, written as plain speech; no countdown labels, slogans or badges that
  promise things.
