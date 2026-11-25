# Claude Profiles — shared spec

What every implementation (`macos/`, `linux/`) must do and look like, so the two stay the same
product. The macOS app is the reference for wording and look; the Linux version is the reference
for behaviour it already had first. When they disagree, ask the owner instead of picking.

Safety limits and import rules live in [CLAUDE.md](CLAUDE.md) and apply here in full.

## 1. Features

| Area | Must have |
|---|---|
| Profile list | main app + every `accN` found on disk; nickname; first 8 chars of the account id; running / stopped, refreshed every 3 s |
| Per-profile actions | Open app / Bring window up · Open in folder… (deep link `claude://code/new?folder=<url-encoded path>&source=desktop_action` into that exact instance) · Restart… · Quit… · Set nickname… · Open config folder · Add profile (next free `accN`, open the app there, user signs in themself) |
| Sessions, "Còn thiếu" | checkbox, title, folder, last activity, MB to copy, source profile, short id; source filter (defaults to the profile itself when it appears as a source); select all (filtered); clear; "Đã chọn n phiên · m MB"; import selected with confirmation showing size |
| Sessions, "Đang có" | title, archived mark, folder, last activity, MB, short id; double-click opens the folder |
| Common | text filter on title or folder; sortable columns; scanning off the UI thread with a spinner; restart only after an explicit click + confirmation |
| Desktop integration | one "Mở <profile>" entry per profile (macOS: Dock menu; Linux: `.desktop` actions) |
| CLI | `--check`, `--missing <profile>`, `--import <profile> <id>… [--allow-deleted]` (section 4) |

Confirm before: Restart, Quit, Import, Add profile. Quit = SIGTERM, wait ≤ 15 s.
Restart / Quit confirmation text: "Các phiên Claude Code đang chạy trong app này sẽ bị ngắt."

## 2. Look and feel

Native look of the platform first (macOS: SwiftUI defaults; Linux: the toolkit's own theme), then
these shared choices:

- **One accent colour:** Claude orange `#d97757` — selection, primary button, the "missing" pill
  when there is something missing. Nothing else is orange.
- **Profile avatar:** round, 26 px. Main app: orange with a white sparkle/star. `accN`: a fixed
  hue per number — blue, purple, teal, pink, indigo, green, mint, cyan, then repeat — with the
  number in white.
- **Running dot:** 7 px green dot with a soft halo when running; grey (35 % opacity) when stopped.
- **Layout:** sidebar of profiles (≈210 px) + content. Profile actions live in the toolbar /
  header and in the profile's right-click menu — not as a block of big buttons.
- **Header line:** title = nickname or profile label; subtitle =
  `[<label> · ]<account 8 chars | chưa đăng nhập> · <đang chạy · PID <pid> | đang tắt>` — the
  label is repeated only when the title is a nickname.
- **Summary pills** under the header: `<n> đang có`, `<n> còn thiếu · <size>`,
  `<n> đã xoá, không nhập`, and `<n> thiếu transcript` only when > 0. Small capsules, secondary
  colour except the missing one.
- **Tables:** no zebra stripes; folder column shows only the last path component (full path on
  hover); dates and sizes use tabular digits, secondary colour, sizes right-aligned; short id last,
  monospace, faint. No horizontal scrolling at the default window size.
- **Empty states:** icon + one short sentence, never an empty striped table.
- **Default window:** about 920 × 560, resizable, remembers its size. Not full screen.
- **Light / dark:** follow the system, with a per-app override (Theo hệ thống / Sáng / Tối).
- Translucent background where the platform supports it well (macOS vibrancy). On Linux use
  the theme's normal background; do not fake blur.

Icon: two people + a small four-point star, white on a rounded orange `#d97757` tile
(`macos/Resources/icon-1024.png`, drawn by `macos/scripts/make-icon.swift`). Reuse that PNG on
Linux (export 48/64/128/256 px) instead of drawing a new one.

## 3. Formats and wording

- Size: `0 MB` for zero; `< 10 MB` → one decimal (`2.8 MB`); `< 1024 MB` → whole MB (`99 MB`);
  otherwise GB with two decimals (`4.41 GB`).
- Date: `dd/MM HH:mm` within the current year, else `dd/MM/yy`.
- Short id: first 8 characters of the uuid after `local_`.
- UI language is Vietnamese, written as plain speech. No countdown-style labels ("Năm việc…"),
  no clipped slogans, no badges that promise or certify things. Multi-line titles keep
  line-height ≥ 1.2 so stacked diacritics do not collide.

Shared strings — use these exact texts so both apps read the same:

| Where | Text |
|---|---|
| Profile labels | `App chính`, `acc1`, `acc2`… |
| Not signed in | `chưa đăng nhập` |
| Open / raise | `Mở app` / `Đưa cửa sổ lên` |
| Open in folder | `Mở ở thư mục…` |
| Restart / quit | `Khởi động lại…` / `Đóng app…` |
| Nickname | `Đặt tên gợi nhớ…` (dialog: `Tên gợi nhớ cho <label>`, hint `Để trống để xoá.`) |
| Config folder | `Mở thư mục cấu hình` |
| Add profile | `Thêm profile` (confirm: `Thêm profile <accN>?`, button `Thêm và mở`) |
| Tabs | `Còn thiếu` / `Đang có` |
| Filter | `Lọc theo tên hoặc thư mục` |
| Source filter | `Nguồn: mọi nguồn` / `Nguồn: <label>` |
| Selection | `Chọn hết`, `Bỏ chọn`, `Chưa chọn phiên nào`, `Đã chọn <n> phiên · <size>` |
| Import button | `Nhập phiên đã chọn` |
| Import confirm | title `Nhập <n> phiên vào <label>?`; body `Sẽ chép <size> transcript sang <config>/projects và thêm <n> bản ghi vào thư mục tài khoản hiện tại. Thư mục tài khoản được sao lưu trước khi ghi; không file nào bị ghi đè.` |
| Import done | `Đã thêm <n> bản ghi và chép <m> mục transcript.` + `Sao lưu ở <path>.`; if running: `Claude ở profile này đang chạy và chỉ đọc bản ghi lúc khởi động, nên cần khởi động lại app mới thấy phiên mới.` with buttons `Khởi động lại…` / `Để sau` |
| Columns | `Tên`, `Thư mục`, `Hoạt động`, `Sẽ chép`, `Dung lượng`, `Nguồn`, `ID` |
| Empty | `Không thiếu phiên nào` (+ `Mọi phiên ở các profile khác đã có ở đây, hoặc đã bị xoá có chủ đích.`), `Chưa có phiên nào`, `Không có phiên nào khớp bộ lọc` |
| Untitled session | `Không tên` |
| Desktop entry | `Mở <label>` (+ ` (<nickname>)` when set) |

## 4. CLI contract

Same commands and the same `--check` layout on both platforms, so output can be compared:

```
Claude.app: <path to the Claude app/binary>
Tổng: <records> bản ghi ở <profiles> profile, <markers> dấu đã xoá, <transcripts> transcript

<label>[ “<nickname>”] — chạy (PID <pid>) | tắt
  userData:   <path>[ (chưa có)][ (chế độ bên thứ ba)]   ← last suffix: Linux only, see linux/README.md
  cấu hình:   <CLAUDE_CONFIG_DIR>
  tài khoản:  <account uuid | chưa đăng nhập>  tổ chức: <org uuid | —>[ (theo <source>)]
  store đích: <userData>/claude-code-sessions/<account>/<org> | —
  đang có <n> · còn thiếu <n> (<size>) · bỏ qua vì đã xoá <n> · không có transcript <n>
```

- `--missing <profile>`: one line per missing session, newest first:
  `<id8>  <yyyy-MM-dd HH:mm>  <size>  <source profile>/<org8>  <title>  — <cwd>`, then
  `<n> phiên, <size>`.
- `--import <profile> <id>…`: ids are 8-char or full; deleted sessions only with
  `--allow-deleted`; prints added records, copied transcript items, backup path, and the
  restart reminder when the profile is running. Exit 0 on success, 1 when nothing matched,
  2 on bad arguments.
- `CLAUDE_PROFILES_ROOT=<dir>` replaces the home folder for all data paths (for testing on a copy).

## 5. Manager's own files

| | macOS | Linux |
|---|---|---|
| Nicknames | `~/Library/Application Support/ClaudeProfiles/profiles.json` | `~/.config/ClaudeProfiles/profiles.json` |
| Import backups | `~/Library/Application Support/ClaudeProfiles/backups/<profile>-<yyyyMMdd-HHmmss>/` | `~/.local/share/ClaudeProfiles/backups/<profile>-<yyyyMMdd-HHmmss>/` |

`profiles.json` schema: `{"nicknames": {"main": "…", "acc1": "…"}}` — keep unknown keys when
writing. If the Linux version already stores nicknames or backups elsewhere, keep its paths and
update this table rather than migrating silently.
