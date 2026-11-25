"""Find, launch, raise and quit Claude Desktop instances on Linux.

One instance per profile: Claude Desktop is a single-instance Electron app per userData folder.
Starting `claude-desktop` again with the same XDG_CONFIG_HOME hands its command line (a deep
link, or nothing) to the running instance, which focuses its window. That is how "bring to
front" and "open in folder" reach the right instance.
"""
import os
import shutil
import signal
import socket
import subprocess
import time
import urllib.parse

from . import core

APP_BINARY = "claude-desktop"


def claude_binary():
    found = shutil.which(APP_BINARY)
    return os.path.realpath(found) if found else APP_BINARY


def clean_env(profile):
    """Environment for a Claude Desktop child: nothing from the session that launched us.

    Drops XDG_CONFIG_HOME, CLAUDE_CONFIG_DIR and every CLAUDE* variable (CLAUDECODE,
    CLAUDE_CODE_*, ...) so a launch from inside a Claude Code session cannot leak its account,
    then sets the profile's own folders.
    """
    env = {k: v for k, v in os.environ.items()
           if k != "XDG_CONFIG_HOME" and not k.startswith("CLAUDE")}
    if not profile.is_main:
        env["XDG_CONFIG_HOME"] = profile.xdg
        env["CLAUDE_CONFIG_DIR"] = profile.config_dir
    return env


def running_pid(profile):
    """PID of the instance using this profile, or None.

    Checks both userData folders: Claude (normal) and Claude-3p (third-party inference mode,
    where the same app runs from a separate folder).

    SingletonLock in userData points to "<host>-<pid>". A copied or stale lock (sandbox, crash,
    PID reuse) can point at an unrelated live PID, so the process must also be Claude and hold
    open files inside this userData folder. (/proc/<pid>/environ cannot be used: Chromium
    overwrites it when it sets the process title.)
    """
    for user_data in (profile.user_data_normal, profile.user_data_3p):
        pid = _pid_in(user_data)
        if pid:
            return pid
    return None


def _pid_in(user_data):
    try:
        target = os.readlink(os.path.join(user_data, "SingletonLock"))
    except OSError:
        return None
    host, _, pid = target.rpartition("-")
    if not pid.isdigit() or host != socket.gethostname():
        return None
    try:
        exe = os.readlink(f"/proc/{pid}/exe")
    except OSError:
        return None
    if "claude" not in os.path.basename(exe).lower():
        return None
    prefix = core.normalize(user_data) + os.sep
    try:
        fds = os.listdir(f"/proc/{pid}/fd")
    except OSError:
        return None
    for fd in fds:
        try:
            if os.readlink(f"/proc/{pid}/fd/{fd}").startswith(prefix):
                return int(pid)
        except OSError:
            continue
    return None


def launch(profile, folder=None):
    """Start the profile's app detached, or hand a deep link / focus request to the running one."""
    args = [APP_BINARY]
    if folder:
        encoded = urllib.parse.quote(os.path.abspath(folder), safe="")
        args.append(f"claude://code/new?folder={encoded}&source=desktop_action")
    subprocess.Popen(args, env=clean_env(profile), cwd=os.path.expanduser("~"),
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True)


def quit_app(profile, timeout=15):
    """SIGTERM, then wait up to `timeout` seconds. True when the instance is gone."""
    pid = running_pid(profile)
    if not pid:
        return True
    try:
        os.kill(pid, signal.SIGTERM)
    except ProcessLookupError:
        return True
    deadline = time.time() + timeout
    while time.time() < deadline:
        if running_pid(profile) is None:
            return True
        time.sleep(0.3)
    return False
