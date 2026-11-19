# Claude Profiles for macOS

A small native macOS app for running several Claude Desktop accounts side by side and importing
missing Claude Code sessions from one profile into another. It never stores passwords or tokens
and never signs in for you: it only reads the profiles already on disk.

The interface is in Vietnamese. The shared product spec is in [../SPEC.md](../SPEC.md).

## Requirements

- macOS 13 Ventura or later
- Xcode Command Line Tools (`xcode-select --install`); full Xcode is not needed
- Claude Desktop installed in `/Applications` or `~/Applications`

## Install

```bash
cd macos
./install.sh
```

The script builds a release binary with Swift, bundles `ClaudeProfiles.app` (icon, `Info.plist`,
ad-hoc signature) and copies it to `~/Applications`. No administrator rights are needed. To pin it,
drag the app from `~/Applications` to the Dock.

To build without installing:

```bash
swift build -c release
.build/release/ClaudeProfiles --check
```

## Interface

Plain SwiftUI (macOS 13+) with no third-party dependencies. The window is a
`NavigationSplitView` over an `NSVisualEffectView` (sidebar material, blended with what is behind
the window, always `active`), so it stays translucent when the window is not focused. Tables and
the bottom bar have no solid background, so the glass runs edge to edge.

- **View → Giao diện** switches the app between system, light and dark appearance.
- Right-clicking the Dock icon lists an "Mở <profile>" entry for each profile.

## Profiles

| Profile | Claude Desktop data | Claude Code config |
|---|---|---|
| Main app | `~/Library/Application Support/Claude` | `~/.claude` |
| accN | `~/Library/Application Support/Claude-accN` | `~/.claude-accN` |

An accN profile is launched with
`open -n -a Claude --env CLAUDE_CONFIG_DIR=… --args --user-data-dir=…`. Going through
LaunchServices means the Claude process is fully detached from the manager. Every `CLAUDE_*` and
`CLAUDECODE*` variable is removed from the environment first, so launching from inside a Claude
Code session cannot leak that session's account.

"Thêm profile" (Add profile) only picks the next free accN name and opens Claude there; you sign
in yourself.

### Differences from the Linux version

- Claude on macOS does not create a `SingletonLock`. A profile counts as running when a
  `Claude.app/Contents/MacOS/Claude` process has a matching `--user-data-dir` argument.
- All instances write to one shared log, `~/Library/Logs/Claude/main.log`, so the account is read
  from each profile's own `config.json` (`lastKnownAccountUuid`,
  `sshTransportFlagLastAnswer.orgUuid`). When the organization is missing, the organization folder
  with the most recent record is used.
- `open claude://…` picks an instance by bundle id, and every profile shares the same bundle. The
  app therefore sends deep links as an Apple Event straight to the PID of the right instance. The
  first time, macOS asks you to allow Claude Profiles to control Claude.

## Importing sessions

The "Còn thiếu" (Missing) tab lists `local_*.json` records found in other account or
organization folders, across all profiles, that the selected profile does not have yet. A session
is listed only when all three hold:

- none of its ids (`sessionId`, `cliSessionId`, `previousCliSessionIds`) matches an existing
  session;
- it has no `deleted_` marker in the target profile or in the profile it comes from (a marker in a
  third profile does not count, nor does one older than the session's last activity);
- its transcript exists somewhere. The app never builds a record from a transcript.

When the same session exists in several places, the newest copy wins, by `lastActivityAt`, then
`completedTurns`, then file modification time.

"Nhập phiên đã chọn" (Import selected) then:

1. backs up the whole target account folder to
   `~/Library/Application Support/ClaudeProfiles/backups/<profile>-<timestamp>/`, with a
   `manifest.json`;
2. copies the missing transcripts into `<target config>/projects/…` (a copy, never a symlink);
3. writes each record with exclusive create, so no file is ever overwritten.

Claude Desktop reads session records only at startup, so a running profile needs a restart to
show the new sessions. The app restarts it only after you click the button and confirm.

## Command line

```bash
APP=~/Applications/ClaudeProfiles.app/Contents/MacOS/ClaudeProfiles

$APP --check
$APP --missing acc1
$APP --import acc1 1c9b65cf 421da5ed
```

`--check` prints, for each profile: running state and PID, account, target store, sessions present,
sessions missing and their size, and sessions skipped because they were deleted. `--import`
imports only the ids given; a session with a deleted marker needs `--allow-deleted`. Set
`CLAUDE_PROFILES_ROOT=<dir>` to run against a copy of your data instead of your home folder.

## Files

Nicknames are stored in `~/Library/Application Support/ClaudeProfiles/profiles.json`, and import
backups in `~/Library/Application Support/ClaudeProfiles/backups/`.
