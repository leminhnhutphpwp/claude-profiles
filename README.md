<p align="center">
  <img src="macos/Resources/icon-1024.png" width="112" alt="Claude Profiles icon">
</p>

<h1 align="center">Claude Profiles</h1>

<p align="center">
  Run several Claude Desktop profiles side by side, and bring Claude Code sessions from one profile into another.
</p>

---

## Overview

Claude Desktop keeps all of its state in a single data folder, so one installation normally means
one signed-in account. Claude Profiles manages several of these folders on the same machine. Each
profile is a separate data folder that you sign into yourself in the official Claude app.

From one window you can:

- see every profile on disk, which account it belongs to and whether it is running;
- open, bring to front, restart or quit the Claude instance for a specific profile;
- open a new Claude Code session in a chosen folder, inside the right instance;
- list the Claude Code sessions a profile has, and the ones that exist only in other profiles;
- import selected sessions into a profile, with a backup taken first.

## Scope and privacy

Claude Profiles is a local profile manager. It only reads what Claude Desktop has already written
to disk, and it starts and stops the official, unmodified `Claude.app`.

It does **not**:

- store, read or copy passwords, OAuth tokens, cookies or Keychain items;
- sign in for you, switch accounts automatically or pool accounts;
- copy login state from one profile to another;
- make any network request;
- patch, re-sign or duplicate `Claude.app`.

From each profile's `config.json` it reads only the account id and the organization id.

## Platforms

| Platform | Folder | Built with | Status |
|---|---|---|---|
| macOS 13+ | [`macos/`](macos/) | SwiftUI, Swift Package Manager | Available |
| Linux | [`linux/`](linux/) | Python 3, GTK 3 (PyGObject) | Available, used on Linux Mint |

The two implementations are kept separate because profile isolation, process detection and deep
linking work differently on each OS. Both follow the same [product spec](SPEC.md): the same
session data format, import rules, UI wording and command-line output.

## Getting started (macOS)

Requirements: macOS 13 or later and the Xcode Command Line Tools. Full Xcode is not needed.

```bash
git clone https://github.com/leminhnhutphpwp/claude-profiles.git
cd claude-profiles/macos
./install.sh
```

`install.sh` builds a release binary, bundles `ClaudeProfiles.app` with an ad-hoc signature and
copies it to `~/Applications`. No administrator rights are needed.

The first time you open a folder or bring a window to front, macOS asks for permission to let
Claude Profiles control Claude. This is needed to send the request to the exact running instance.

See [`macos/README.md`](macos/README.md) for details (in Vietnamese).

## Getting started (Linux)

Requirements: Python 3 with `python3-gi` and `gir1.2-gtk-3.0`. Linux Mint ships both; on other
Debian-based systems:

```bash
sudo apt install python3-gi gir1.2-gtk-3.0
```

Then install the command, icons and menu entry:

```bash
cd claude-profiles/linux
./install.sh
```

This links `~/.local/bin/claude-profiles` to the checkout and adds a `.desktop` entry with one
`Mở <profile>` action per profile. Run `./install.sh` again after adding a profile or changing a
nickname so the actions stay current. To run without installing: `./claude-profiles`.

See [`linux/README.md`](linux/README.md) for details (in Vietnamese).

## Command line

Both apps share the same command-line interface and `--check` output. On macOS the app binary is
the CLI; on Linux it is `claude-profiles`:

```bash
APP=~/Applications/ClaudeProfiles.app/Contents/MacOS/ClaudeProfiles   # Linux: APP=claude-profiles

$APP --check                       # every profile: running state, account, session counts
$APP --missing acc1                # sessions acc1 does not have yet, newest first
$APP --import acc1 1c9b65cf 421da5ed
```

`--import` exits with `0` on success, `1` when no id matched and `2` on bad arguments. Set
`CLAUDE_PROFILES_ROOT=<dir>` to run against a copy of your data instead of your home folder.

## How session import works

A session is offered for import only when it:

1. is not already in the target profile under any of its ids;
2. has not been deleted in any profile;
3. still has its transcript on disk.

When several copies of a session exist, the most recent one is used. On import, Claude Profiles:

1. backs up the target account folder, with a `manifest.json` of everything it is about to add;
2. copies the missing transcripts into the target's Claude Code folder, never overwriting a file;
3. writes each session record with exclusive create, so an existing record is never replaced.

Claude Desktop reads session records only at startup. A profile that is already running needs a
restart to show the new sessions, and Claude Profiles restarts it only when you confirm.

## Repository layout

```
.
├── README.md      this file
├── SPEC.md        shared product spec: features, look, wording, CLI output
├── CLAUDE.md      brief for coding agents: safety limits, import rules, platform notes
├── macos/         macOS app (SwiftUI)
└── linux/         Linux app (Python, GTK 3)
```

## Contributing

Changes to features, wording or CLI output go into [SPEC.md](SPEC.md) together with the code, on
both platforms where possible. The safety limits and import rules in [CLAUDE.md](CLAUDE.md) are
not up for loosening.
