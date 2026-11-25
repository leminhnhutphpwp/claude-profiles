"""Command line mode (SPEC §4), so the core can be checked without the window.

    claude-profiles --check
    claude-profiles --missing <profile>
    claude-profiles --import <profile> <id> [<id>…] [--allow-deleted]
"""
import datetime
import os
import sys

from . import core, processes

USAGE = """\
claude-profiles --check                        trạng thái từng profile
claude-profiles --missing <profile>            liệt kê phiên còn thiếu
claude-profiles --import <profile> <id>…       nhập phiên đã chọn (id = 8 ký tự hoặc đủ)
                [--allow-deleted]              cho phép id đã nêu dù có dấu deleted_
Đặt CLAUDE_PROFILES_ROOT=<thư mục> để chạy trên một bản sao dữ liệu thay cho ~."""


def run(args):
    """Exit code when `args` ask for a command line mode, None to start the window."""
    cmd = next((a for a in args if a.startswith("--") and a != "--allow-deleted"), None)
    if cmd is None:
        return None
    rest = [a for a in args[args.index(cmd) + 1:] if not a.startswith("--")]
    if cmd == "--check":
        check()
        return 0
    if cmd == "--missing":
        return missing(rest)
    if cmd == "--import":
        return import_cmd(rest, "--allow-deleted" in args)
    if cmd in ("--help", "-h"):
        print(USAGE)
        return 0
    return None


def check():
    profiles = core.discover()
    world = core.SessionWorld(profiles)
    nicks = core.nicknames()
    if core.is_sandboxed():
        print(f"(dữ liệu ở {core.home()})")
    print(f"Claude.app: {processes.claude_binary()}")
    print(f"Tổng: {len(world.records)} bản ghi ở {len(profiles)} profile, "
          f"{len(world.deleted_ids)} dấu đã xoá, {len(world.transcripts)} transcript")
    print()
    for p in profiles:
        s = world.analyze(p)
        pid = processes.running_pid(p)
        state = f"chạy (PID {pid})" if pid else "tắt"
        nick = f" “{nicks[p.id]}”" if p.id in nicks else ""
        print(f"{p.label}{nick} — {state}")
        mode = " (chế độ bên thứ ba)" if p.is_3p else ""
        print(f"  userData:   {p.user_data}{'' if os.path.isdir(p.user_data) else ' (chưa có)'}{mode}")
        print(f"  cấu hình:   {p.config_dir}")
        source = f" (theo {s.account.org_source})" if s.account.org_source else ""
        print(f"  tài khoản:  {s.account.account_id or 'chưa đăng nhập'}  tổ chức: {s.account.org_id or '—'}{source}")
        print(f"  store đích: {s.store or '—'}")
        print(f"  đang có {len(s.existing)} · còn thiếu {len(s.missing)} ({core.format_size(s.missing_bytes)}) · "
              f"bỏ qua vì đã xoá {s.deleted_skipped} · không có transcript {s.no_transcript_skipped}")
        print()


def missing(rest):
    profile = core.find_profile(rest[0] if rest else None)
    if not profile:
        print("Thiếu hoặc sai tên profile (main, acc1…)", file=sys.stderr)
        return 2
    s = core.SessionWorld(core.discover()).analyze(profile)
    for m in sorted(s.missing, key=lambda m: m.record.last_activity_at, reverse=True):
        r = m.record
        when = datetime.datetime.fromtimestamp(r.last_activity_at / 1000).strftime("%Y-%m-%d %H:%M")
        print(f"{r.short_id}  {when}  {core.format_size(m.bytes):<9}  {r.profile_id}/{r.org_id[:8]}  {r.title}  — {r.cwd}{'  [đang ghi]' if m.is_live() else ''}")
    print(f"{len(s.missing)} phiên, {core.format_size(s.missing_bytes)}")
    return 0


def import_cmd(rest, allow_deleted):
    profile = core.find_profile(rest[0] if rest else None)
    if not profile:
        print("Thiếu hoặc sai tên profile", file=sys.stderr)
        return 2
    ids = set(rest[1:])
    if not ids:
        print("Chưa nêu id nào; mặc định chỉ liệt kê.", file=sys.stderr)
        return 2
    s = core.SessionWorld(core.discover()).analyze(profile, allow_deleted=ids if allow_deleted else ())
    chosen = [m for m in s.missing if m.record.id in ids or m.record.short_id in ids]
    found = {x for m in chosen for x in (m.record.id, m.record.short_id)}
    for i in sorted(ids - found):
        print(f"bỏ qua {i}: không nằm trong danh sách còn thiếu")
    if not chosen:
        return 1
    for m in chosen:
        if m.is_live():
            print(f"cảnh báo {m.record.short_id}: vừa được ghi trong vài phút qua, bản chép có thể cụt", file=sys.stderr)
    try:
        result = core.import_sessions(chosen, s)
    except Exception as error:  # noqa: BLE001 - report any failure, the manifest has details
        print(f"Lỗi: {error}", file=sys.stderr)
        return 1
    print(f"Đã nhập {len(result.added)} bản ghi, chép {len(result.copied)} mục transcript "
          f"({core.format_size(sum(m.bytes for m in chosen))}).")
    if result.skipped:
        print(f"Đã có sẵn, không ghi đè: {len(result.skipped)}")
    print(f"Sao lưu: {result.backup_dir}")
    if processes.running_pid(profile):
        print(f"Profile {profile.label} đang chạy: cần khởi động lại app để thấy phiên mới.")
    return 0
