"""Profiles, session records, the "missing" computation and the import (Linux).

Mirrors macos/Sources/ProfilesCore/{Profiles,Sessions}.swift. Rules are in ../../CLAUDE.md.
`CLAUDE_PROFILES_ROOT=<dir>` replaces the home folder for every data path (testing on a copy).
"""
import datetime
import errno
import json
import os
import re
import shutil
import socket

ACC_DIR = re.compile(r"^(?:\.config-acc|\.claude-acc)([0-9]+)$")


# ---------------------------------------------------------------- paths

def home():
    root = os.environ.get("CLAUDE_PROFILES_ROOT")
    return root if root else os.path.expanduser("~")


def is_sandboxed():
    return bool(os.environ.get("CLAUDE_PROFILES_ROOT"))


def manager_config_dir():
    return os.path.join(home(), ".config", "ClaudeProfiles")


def settings_file():
    return os.path.join(manager_config_dir(), "profiles.json")


def backups_dir():
    return os.path.join(home(), ".local", "share", "ClaudeProfiles", "backups")


def normalize(path):
    return os.path.realpath(path)


# ---------------------------------------------------------------- profiles

class AccountInfo:
    def __init__(self, account_id=None, org_id=None, org_source=None):
        self.account_id = account_id
        self.org_id = org_id
        self.org_source = org_source

    @property
    def short_account(self):
        return self.account_id[:8] if self.account_id else "—"


class Profile:
    def __init__(self, number):
        h = home()
        self.number = number
        if number == 0:
            self.id = "main"
            self.xdg = os.path.join(h, ".config")
            self.config_dir = os.path.join(h, ".claude")
        else:
            self.id = f"acc{number}"
            self.xdg = os.path.join(h, f".config-acc{number}")
            self.config_dir = os.path.join(h, f".claude-acc{number}")
        self.user_data_normal = os.path.join(self.xdg, "Claude")
        # Third-party inference mode (gateway, Bedrock, Vertex…) runs the same app from this folder,
        # with its own account folder and its own session records.
        self.user_data_3p = os.path.join(self.xdg, "Claude-3p")
        self.user_data = self._active_user_data()

    def __eq__(self, other):
        return isinstance(other, Profile) and other.id == self.id

    def __hash__(self):
        return hash(self.id)

    @property
    def is_main(self):
        return self.number == 0

    @property
    def label(self):
        return "App chính" if self.is_main else self.id

    @property
    def is_3p(self):
        return self.user_data == self.user_data_3p

    @property
    def all_user_data(self):
        """Both userData folders that exist (normal first). Sessions are read from all of them."""
        return [d for d in (self.user_data_normal, self.user_data_3p) if os.path.isdir(d)]

    @property
    def sessions_root(self):
        """Session records of the folder in use now: "existing" sessions and the import target."""
        return os.path.join(self.user_data, "claude-code-sessions")

    def _active_user_data(self):
        """The folder Claude Desktop uses for this profile now: the one whose SingletonLock points at a
        live Claude process, otherwise the one whose config.json was written last."""
        found = [d for d in (self.user_data_normal, self.user_data_3p) if os.path.isdir(d)]
        if len(found) < 2:
            return found[0] if found else self.user_data_normal
        if not is_sandboxed():   # a copied lock in a sandbox can point at a real, unrelated PID
            for d in found:
                if _live_claude_lock(d):
                    return d
        return max(found, key=lambda d: _mtime(os.path.join(d, "config.json")))

    def account(self):
        """Account/org from the profile's own config.json.

        Reads exactly two values: lastKnownAccountUuid and sshTransportFlagLastAnswer.orgUuid.
        Everything else in that file (oauth token caches included) is dropped unread.
        """
        info = AccountInfo()
        try:
            with open(os.path.join(self.user_data, "config.json")) as handle:
                obj = json.load(handle)
        except (OSError, ValueError):
            return info
        if not isinstance(obj, dict):
            return info
        account = obj.get("lastKnownAccountUuid")
        ssh = obj.get("sshTransportFlagLastAnswer")
        org = ssh.get("orgUuid") if isinstance(ssh, dict) else None
        del obj
        info.account_id = account if isinstance(account, str) else None
        if isinstance(org, str):
            info.org_id, info.org_source = org, "config.json"
        if info.org_id is None and info.account_id:
            # Fall back to the org folder with the most recently written record.
            best = None
            acc_dir = os.path.join(self.sessions_root, info.account_id)
            for org_name in _listdir(acc_dir):
                org_dir = os.path.join(acc_dir, org_name)
                for name in _listdir(org_dir):
                    if name.startswith("local_"):
                        try:
                            mtime = os.path.getmtime(os.path.join(org_dir, name))
                        except OSError:
                            continue
                        if best is None or mtime > best[0]:
                            best = (mtime, org_name)
            if best:
                info.org_id, info.org_source = best[1], "thư mục mới nhất"
        return info

    def store(self, info):
        if not info.account_id or not info.org_id:
            return None
        return os.path.join(self.sessions_root, info.account_id, info.org_id)


def discover():
    """Main app plus every accN that has ~/.config-accN or ~/.claude-accN on disk.

    Claude-3p (third-party inference mode) is not a profile of its own: it is the second userData
    folder of the same profile (see Profile.all_user_data). ~/.claude-profiles is not a profile.
    """
    numbers = set()
    for name in _listdir(home()):
        match = ACC_DIR.match(name)
        if match and int(match.group(1)) > 0:
            numbers.add(int(match.group(1)))
    return [Profile(0)] + [Profile(n) for n in sorted(numbers)]


def next_acc(profiles):
    return Profile(max((p.number for p in profiles), default=0) + 1)


def find_profile(name, profiles=None):
    if not name:
        return None
    key = name.lower()
    for p in profiles or discover():
        if p.id == key or (p.is_main and key in ("chinh", "app chính")):
            return p
    return None


def load_settings():
    try:
        with open(settings_file()) as handle:
            obj = json.load(handle)
            return obj if isinstance(obj, dict) else {}
    except (OSError, ValueError):
        return {}


def save_settings(changes):
    """Merge `changes` into profiles.json, keeping keys this version does not know."""
    obj = load_settings()
    obj.update(changes)
    os.makedirs(manager_config_dir(), exist_ok=True)
    tmp = settings_file() + ".tmp"
    with open(tmp, "w") as handle:
        json.dump(obj, handle, ensure_ascii=False, indent=2, sort_keys=True)
    os.replace(tmp, settings_file())


def nicknames():
    nicks = load_settings().get("nicknames")
    return {k: v for k, v in nicks.items() if isinstance(v, str) and v} if isinstance(nicks, dict) else {}


def set_nickname(profile_id, text):
    nicks = nicknames()
    if text.strip():
        nicks[profile_id] = text.strip()
    else:
        nicks.pop(profile_id, None)
    save_settings({"nicknames": nicks})


# ---------------------------------------------------------------- sessions

class SessionRecord:
    __slots__ = ("id", "cli_session_id", "previous_cli_session_ids", "title", "cwd", "last_activity_at",
                 "completed_turns", "is_archived", "file", "mtime", "profile_id", "account_id", "org_id")

    @property
    def session_id(self):
        return "local_" + self.id

    @property
    def short_id(self):
        return self.id[:8]

    @property
    def store_dir(self):
        return os.path.dirname(self.file)

    @property
    def all_ids(self):
        ids = {self.id, self.session_id}
        if self.cli_session_id:
            ids.add(self.cli_session_id)
        ids.update(self.previous_cli_session_ids)
        return ids

    def sort_key(self):
        """Newest copy wins: lastActivityAt, then completedTurns, then file mtime."""
        return (self.last_activity_at, self.completed_turns, self.mtime)

    @classmethod
    def load(cls, path, profile_id, account_id, org_id):
        name = os.path.basename(path)
        if not (name.startswith("local_") and name.endswith(".json")):
            return None
        try:
            with open(path) as handle:
                obj = json.load(handle)
            mtime = os.path.getmtime(path)
        except (OSError, ValueError):
            return None
        if not isinstance(obj, dict):
            return None
        r = cls()
        sid = obj.get("sessionId")
        r.id = (sid[6:] if sid.startswith("local_") else sid) if isinstance(sid, str) else name[6:-5]
        cli = obj.get("cliSessionId")
        r.cli_session_id = cli if isinstance(cli, str) else None
        prev = obj.get("previousCliSessionIds")
        r.previous_cli_session_ids = [p for p in prev if isinstance(p, str)] if isinstance(prev, list) else []
        r.title = obj.get("title") if isinstance(obj.get("title"), str) else ""
        r.cwd = obj.get("cwd") if isinstance(obj.get("cwd"), str) else ""
        r.last_activity_at = _number(obj.get("lastActivityAt"))
        r.completed_turns = int(_number(obj.get("completedTurns")))
        r.is_archived = obj.get("isArchived") is True
        r.file, r.mtime = path, mtime
        r.profile_id, r.account_id, r.org_id = profile_id, account_id, org_id
        return r


class TranscriptLocation:
    __slots__ = ("config_dir", "project_dir", "jsonl")

    def __init__(self, config_dir, project_dir, jsonl):
        self.config_dir, self.project_dir, self.jsonl = config_dir, project_dir, jsonl

    @property
    def companion(self):
        return self.jsonl[:-len(".jsonl")]


class ExistingSession:
    def __init__(self, record, size, has_transcript):
        self.record, self.bytes, self.has_transcript = record, size, has_transcript


LIVE_WINDOW = 300  # seconds


class MissingSession:
    def __init__(self, record, copies, size):
        self.record, self.copies, self.bytes = record, copies, size

    def is_live(self, now=None):
        """Source written within the last few minutes: the session is probably still running, so a
        copy now would be a cut-off snapshot that is never refreshed (its ids are then "present")."""
        now = now or datetime.datetime.now().timestamp()
        newest = self.record.mtime
        for loc in self.copies:
            for path in (loc.jsonl, loc.companion):
                try:
                    newest = max(newest, os.path.getmtime(path))
                except OSError:
                    pass
        return now - newest < LIVE_WINDOW


class ProfileSessions:
    def __init__(self, profile, account, store, existing, missing, deleted_skipped, no_transcript_skipped):
        self.profile, self.account, self.store = profile, account, store
        self.existing, self.missing = existing, missing
        self.deleted_skipped, self.no_transcript_skipped = deleted_skipped, no_transcript_skipped

    @property
    def missing_bytes(self):
        return sum(m.bytes for m in self.missing)


class SessionWorld:
    """Everything on disk, read once: all records, all delete markers, all transcripts."""

    def __init__(self, profiles):
        self.profiles = profiles
        self.records = []
        self.deleted_ids = set()           # every marker, any profile (statistics only)
        self.deleted_by_profile = {}      # profile id -> {marker id: deleted at (ms)} over all its folders
        self.deleted_by_dir = {}          # store folder -> {marker id: deleted at (ms)}
        self.transcripts = {}
        self._sizes = {}
        self._load()

    def _load(self):
        for p, root in ((p, os.path.join(d, "claude-code-sessions")) for p in self.profiles for d in p.all_user_data):
            for account in _listdir(root):
                acc_dir = os.path.join(root, account)
                for org in _listdir(acc_dir):
                    org_dir = os.path.join(acc_dir, org)
                    for name in _listdir(org_dir):
                        if name.startswith("deleted_"):
                            marker = name[len("deleted_"):]
                            if marker.startswith("local_"):
                                marker = marker[6:]
                            if marker.endswith(".json"):
                                marker = marker[:-5]
                            self.deleted_ids.add(marker)
                            when = _marker_time(os.path.join(org_dir, name))
                            for table, key in ((self.deleted_by_profile, p.id), (self.deleted_by_dir, org_dir)):
                                seen = table.setdefault(key, {})
                                seen[marker] = max(seen.get(marker, 0), when)
                            continue
                        record = SessionRecord.load(os.path.join(org_dir, name), p.id, account, org)
                        if record:
                            self.records.append(record)
        seen = set()
        for p in self.profiles:
            cfg = normalize(p.config_dir)
            if cfg in seen:
                continue
            seen.add(cfg)
            projects = os.path.join(cfg, "projects")
            for project in _listdir(projects):
                pdir = os.path.join(projects, project)
                for name in _listdir(pdir):
                    if name.endswith(".jsonl"):
                        self.transcripts.setdefault(name[:-6], []).append(
                            TranscriptLocation(cfg, project, os.path.join(pdir, name)))

    def is_deleted(self, record, target=None):
        """Deleted as far as importing into `target` (a Profile) goes.

        A marker blocks the import when it sits in the target profile (the user deleted the session
        there; do not bring it back), or in the profile the record comes from (deleted at its source,
        the record is a leftover). A marker in some third profile does not: the session is still alive
        in its source, which is what lets sessions move back and forth between profiles.

        A marker only counts if it is not older than the session's last activity: a session used after
        it was deleted (and later imported again, or kept alive at its source) is not a deleted one.
        """
        tables = [self.deleted_by_dir.get(record.store_dir, {})]
        tables += [self.deleted_by_profile.get(pid, {}) for pid in {record.profile_id, target.id if target else None}
                   if pid]
        return any(t.get(i, -1) >= record.last_activity_at for t in tables for i in record.all_ids)

    def size_of(self, loc):
        return self._size(loc.jsonl) + self._size(loc.companion)

    def _size(self, path):
        if path in self._sizes:
            return self._sizes[path]
        total = 0
        if os.path.isdir(path):
            for root, _dirs, files in os.walk(path):
                for f in files:
                    try:
                        total += os.lstat(os.path.join(root, f)).st_size
                    except OSError:
                        pass
        elif os.path.isfile(path):
            total = os.path.getsize(path)
        self._sizes[path] = total
        return total

    def _location(self, cli_id, config_dir):
        for loc in self.transcripts.get(cli_id, []):
            if loc.config_dir == config_dir:
                return loc
        return None

    def analyze(self, profile, allow_deleted=()):
        """Existing and missing sessions for `profile`.

        `allow_deleted`: ids (full or 8-char) the user named explicitly; only those may pass the
        delete-marker rule.
        """
        info = profile.account()
        store = profile.store(info)
        store_path = normalize(store) if store else None
        cfg = normalize(profile.config_dir)
        source_cfg = {p.id: normalize(p.config_dir) for p in self.profiles}

        existing = [r for r in self.records if store_path and normalize(r.store_dir) == store_path]
        target_ids = set()
        for r in existing:
            target_ids |= r.all_ids
        existing_rows = []
        for r in existing:
            loc = None
            if r.cli_session_id:
                loc = self._location(r.cli_session_id, cfg) or next(iter(self.transcripts.get(r.cli_session_id, [])), None)
            existing_rows.append(ExistingSession(r, self.size_of(loc) if loc else 0, loc is not None))
        existing_rows.sort(key=lambda e: e.record.last_activity_at, reverse=True)

        newest = {}
        for r in self.records:
            if store_path and normalize(r.store_dir) == store_path:
                continue
            old = newest.get(r.id)
            if old is None or r.sort_key() > old.sort_key():
                newest[r.id] = r

        allowed = set(allow_deleted)
        missing, deleted_skipped, no_transcript = [], 0, 0
        taken = set(target_ids)
        for r in sorted(newest.values(), key=SessionRecord.sort_key, reverse=True):
            if not r.all_ids.isdisjoint(taken):
                continue
            if self.is_deleted(r, profile) and not (r.id in allowed or r.short_id in allowed):
                deleted_skipped += 1
                continue
            # Never rebuild a record from a transcript: no transcript means not importable.
            if not r.cli_session_id or not self.transcripts.get(r.cli_session_id):
                no_transcript += 1
                continue
            taken |= r.all_ids
            src = source_cfg.get(r.profile_id)
            copies = []
            for cli_id in [r.cli_session_id] + r.previous_cli_session_ids:
                if self._location(cli_id, cfg):
                    continue
                locs = self.transcripts.get(cli_id)
                if locs:
                    copies.append(next((l for l in locs if l.config_dir == src), locs[0]))
            missing.append(MissingSession(r, copies, sum(self.size_of(c) for c in copies)))
        return ProfileSessions(profile, info, store, existing_rows, missing, deleted_skipped, no_transcript)


# ---------------------------------------------------------------- import

class ImportFailed(Exception):
    pass


class ImportResult:
    def __init__(self, backup_dir, added, copied, skipped):
        self.backup_dir, self.added, self.copied, self.skipped = backup_dir, added, copied, skipped


def import_sessions(chosen, target):
    """Import the chosen sessions into the profile's current account/org folder.

    1. back up the whole target account folder (+ manifest.json of what was added)
    2. copy missing transcripts into the target config dir (copy, never symlink; never overwrite)
    3. write each record with O_CREAT | O_EXCL (never overwrite)
    Never restarts Claude.
    """
    store, account = target.store, target.account.account_id
    if not store or not account:
        raise ImportFailed(f"Profile {target.profile.label} chưa đăng nhập nên chưa biết thư mục tài khoản đích.")
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    backup_dir = os.path.join(backups_dir(), f"{target.profile.id}-{stamp}")
    os.makedirs(backup_dir)
    acc_dir = os.path.join(target.profile.sessions_root, account)
    if os.path.isdir(acc_dir):
        shutil.copytree(acc_dir, os.path.join(backup_dir, account), symlinks=True)

    added, copied, skipped, failure = [], [], [], None
    try:
        os.makedirs(store, exist_ok=True)
        projects = os.path.join(target.profile.config_dir, "projects")
        for m in chosen:
            for loc in m.copies:
                dest_dir = os.path.join(projects, loc.project_dir)
                os.makedirs(dest_dir, mode=0o700, exist_ok=True)
                for src in (loc.jsonl, loc.companion):
                    if not os.path.exists(src):
                        continue
                    dest = os.path.join(dest_dir, os.path.basename(src))
                    if os.path.lexists(dest):
                        skipped.append(dest)
                        continue
                    if os.path.isdir(src):
                        shutil.copytree(src, dest, symlinks=True)
                    else:
                        shutil.copy2(src, dest)
                    copied.append(dest)
        for m in chosen:
            dest = os.path.join(store, f"local_{m.record.id}.json")
            with open(m.record.file, "rb") as handle:
                data = handle.read()
            try:
                fd = os.open(dest, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            except OSError as error:
                if error.errno == errno.EEXIST:
                    skipped.append(dest)
                    continue
                raise
            with os.fdopen(fd, "wb") as out:
                out.write(data)
            added.append(dest)
    except Exception as error:
        failure = error
        raise
    finally:
        manifest = {
            "createdAt": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
            "profile": target.profile.id,
            "targetStore": store,
            "backupOf": acc_dir,
            "addedRecords": added,
            "copiedTranscripts": copied,
            "skipped": skipped,
            "error": str(failure) if failure else None,
        }
        with open(os.path.join(backup_dir, "manifest.json"), "w") as handle:
            json.dump(manifest, handle, ensure_ascii=False, indent=2, sort_keys=True)
    return ImportResult(backup_dir, added, copied, skipped)


# ---------------------------------------------------------------- formats (SPEC §3)

def format_size(size):
    if size == 0:
        return "0 MB"
    mb = size / 1048576
    if mb >= 1024:
        return f"{mb / 1024:.2f} GB"
    if mb >= 10:
        return f"{mb:.0f} MB"
    return f"{mb:.1f} MB"


def format_date(ms, now=None):
    if not ms:
        return ""
    when = datetime.datetime.fromtimestamp(ms / 1000)
    now = now or datetime.datetime.now()
    return when.strftime("%d/%m %H:%M") if when.year == now.year else when.strftime("%d/%m/%y")


# ---------------------------------------------------------------- helpers

def _listdir(path):
    try:
        return sorted(os.listdir(path))
    except OSError:
        return []


def _marker_time(path):
    """When a session was deleted, in ms: Claude writes that into the marker; mtime if it is empty."""
    try:
        with open(path) as handle:
            text = handle.read(32).strip()
        if text.isdigit():
            return int(text)
        return int(os.path.getmtime(path) * 1000)
    except OSError:
        return 0


def _mtime(path):
    try:
        return os.path.getmtime(path)
    except OSError:
        return 0


def _live_claude_lock(user_data):
    """SingletonLock -> "<host>-<pid>" of a live Claude process on this machine."""
    try:
        host, _, pid = os.readlink(os.path.join(user_data, "SingletonLock")).rpartition("-")
        exe = os.readlink(f"/proc/{pid}/exe") if pid.isdigit() and host == socket.gethostname() else ""
    except OSError:
        return False
    return "claude" in os.path.basename(exe).lower()


def _number(value):
    return value if isinstance(value, (int, float)) and not isinstance(value, bool) else 0
