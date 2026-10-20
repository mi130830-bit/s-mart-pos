"""Atomic JSON access shared by the Telegram and S-Link API processes."""
import contextlib
import json
import os
from pathlib import Path
import tempfile
import threading

LOCK = threading.RLock()


@contextlib.contextmanager
def locked(path):
    with LOCK:
        path = Path(path)
        path.parent.mkdir(parents=True, exist_ok=True)
        with open(str(path)+'.lock', 'a+b') as handle:
            if os.name == 'posix':
                import fcntl
                fcntl.flock(handle, fcntl.LOCK_EX)
            try:
                yield
            finally:
                if os.name == 'posix':
                    fcntl.flock(handle, fcntl.LOCK_UN)


def read(path):
    p = Path(path)
    return json.loads(p.read_text(encoding='utf-8')) if p.exists() else {}


def write(path, data):
    path = Path(path)
    fd, name = tempfile.mkstemp(dir=path.parent, suffix='.paint-tmp')
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as handle:
            json.dump(data, handle, ensure_ascii=False, indent=2)
        os.replace(name, path)
    finally:
        if os.path.exists(name):os.unlink(name)


def update(path, key, fn):
    with locked(path):
        data = read(path)
        result = fn(data.get(key))
        data[key] = result
        write(path, data)
        return result
