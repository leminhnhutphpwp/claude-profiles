# Bringing the Linux version into this repo

Instructions for the agent on the owner's Linux Mint machine. The Linux version already exists
and works there; this folder is its new home. Goal: move it in with as little rewriting as
possible, check it against [../SPEC.md](../SPEC.md), and leave a clear README.

Read first: [../CLAUDE.md](../CLAUDE.md) (safety limits and import rules — non-negotiable) and
[../SPEC.md](../SPEC.md) (features, look, strings, CLI contract). Do not touch `macos/`.

## Steps

1. **Get the repo.** Clone or pull `git@github.com:leminhnhutphpwp/claude-profiles.git` on the
   Linux machine. Work on a branch, e.g. `linux-import`.

2. **Copy the Linux source into `linux/`.** Keep its own structure under `linux/` (do not mix files
   into the repo root). If it has its own git history the owner wants to keep, use
   `git subtree add --prefix=linux <its repo> <branch>` instead of a plain copy — ask first.

3. **Leave out what must not be committed.** Virtualenvs, `__pycache__`, build output, logs,
   caches, local config with machine paths. Add matching patterns to the root `.gitignore`.

4. **Secret and privacy scan before the first commit.** The app must never hold credentials, but
   check anyway, and stop and tell the owner if anything turns up:
   - grep for `token`, `oauth`, `cookie`, `password`, `passwd`, `secret`, `api_key`, `sk-ant`,
     `Bearer`, `keyring`, `Authorization`;
   - no copied Claude data (`config.json`, `Cookies`, `Local Storage`, `IndexedDB`,
     `claude-code-sessions`, `*.jsonl` transcripts) and no real account/org uuids in fixtures;
   - no hard-coded home paths other than via `~` / `$HOME` / XDG variables.

5. **Check the safety limits in the code** (CLAUDE.md, "What this app is — and is not"): no
   network calls, no reading `oauth:*` keys from `config.json`, no copying login state between
   profiles, no auto login or account switching. Report any you find; do not "fix" them by
   adding features.

6. **Check the import rules** against CLAUDE.md "Import rules": missing = not in target by any id
   (`local_<uuid>`, uuid, `cliSessionId`, `previousCliSessionIds`); no `deleted_` marker in the target
   profile or the record's source profile (a third profile's marker does not count, nor one older than the session's last activity) unless named; transcript must exist, never build a record from one; newest copy wins;
   backup + `manifest.json` first, copy (never symlink) transcripts, exclusive-create records,
   never auto-restart. Note any difference in the README section "Khác bản macOS" rather than
   silently changing behaviour the owner relies on.

7. **Align with SPEC where it is cheap.** In this order, and only if it does not mean a rewrite:
   1. CLI: `--check` layout and the `--missing` / `--import` commands (SPEC §4). This is the one
      that matters most — the owner compares outputs across machines.
   2. Strings: use the shared Vietnamese texts (SPEC §3).
   3. Formats: sizes and dates (SPEC §3).
   4. Look: accent colour, avatars, running dot, empty states (SPEC §2) — within the toolkit's
      native theme.
   5. Icon: export `macos/Resources/icon-1024.png` to the sizes the `.desktop` file needs.
   List anything you skipped, with the reason, in the README.

8. **Fill in `linux/README.md`.** Replace every `<!-- TODO … -->` with real content: how to install
   and run, dependencies, where profiles live, desktop actions, CLI, and differences from macOS.
   Vietnamese, plain speech (SPEC §3). Then update the `linux/` row in the root `README.md`
   ("Built with" column, and set "Status" to "Available") with the real language/toolkit. That README is in English.

9. **Update CLAUDE.md** with a short "Layout (Linux app, under `linux/`)" section mirroring the
   macOS one: files, how to build/run, how to run `--check`. Keep it in English.

10. **Verify on the Linux machine.**
    - Run the app's `--check` on real data (read-only) and paste the output into your report.
    - Test an import only on a copy of the data (`CLAUDE_PROFILES_ROOT` if supported, or a copied
      home), never on a running real profile.
    - Open the UI, take a screenshot, look at it.

11. **Commit, do not push.** One commit, message in English, e.g.
    `Add Linux version under linux/`. Push only when the owner asks.

## Done when

- `linux/` holds the working Linux app and nothing secret or machine-specific.
- `linux/README.md` has no TODO markers left.
- Root `README.md` and `CLAUDE.md` describe both apps.
- `--check` output follows SPEC §4 (or the README says exactly where it differs and why).
- The report to the owner lists: what was moved, what was aligned, what was skipped, the
  `--check` output, and what was not tested.
