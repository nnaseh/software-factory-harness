"""Small cross-platform helpers for the factory scripts."""

import errno
import time

try:
    import fcntl
except ImportError:  # Windows
    fcntl = None
    import msvcrt


def lock_exclusive(f):
    """Block until this process holds an exclusive lock on open file `f`.

    Held until `f` is closed or the process exits.
    """
    if fcntl:
        fcntl.flock(f, fcntl.LOCK_EX)
        return
    while True:
        f.seek(0)
        try:
            msvcrt.locking(f.fileno(), msvcrt.LK_LOCK, 1)  # gives up after ~10s
            return
        except OSError as e:
            if e.errno not in (errno.EACCES, errno.EDEADLK):
                raise
            time.sleep(0.05)
