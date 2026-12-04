"""Start dev's login shell with a byte-preserving environment from the fixed export."""

import os
import pwd
import re
import stat
import sys

MOUNT = "/run/nixarchy-secrets"


def read_secrets():
    fd = os.open(MOUNT, os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        return _read_export(fd)
    finally:
        os.close(fd)


def _read_export(fd):
    with open(f"/proc/self/fdinfo/{fd}") as info:
        mount_id = next(line.split()[1] for line in info if line.startswith("mnt_id:"))
    with open("/proc/self/mountinfo") as mounts:
        for line in mounts:
            mount, fs = line.rstrip().split(" - ", 1)
            fields = mount.split()
            if (fields[0] == mount_id and fields[3:5] == ["/", MOUNT]
                    and "ro" in fields[5].split(",") and fs.split()[:2] == ["virtiofs", "secrets"]):
                break
        else:
            sys.exit("nixarchy-secrets-shell: read-only secrets export is missing")

    env = {}
    for entry in os.listdir(fd):
        if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", entry):
            raise ValueError
        with os.fdopen(os.open(entry, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd), "rb") as value:
            info = os.fstat(value.fileno())
            if (not stat.S_ISREG(info.st_mode) or info.st_uid != 1000 or info.st_nlink != 1
                    or stat.S_IMODE(info.st_mode) != 0o600):
                raise ValueError
            env[entry.encode("ascii")] = value.read()
    return env


def main():
    env = os.environb.copy()
    env.update(read_secrets())
    shell = os.fsencode(pwd.getpwnam("dev").pw_shell)
    os.execve(shell, [shell, *map(os.fsencode, sys.argv[1:])], env)


if __name__ == "__main__":
    try:
        main()
    except FileNotFoundError:
        sys.exit("nixarchy-secrets-shell: export or guest shell is missing")
    except (OSError, ValueError, StopIteration):
        sys.exit("nixarchy-secrets-shell: invalid export or shell launch failed")
