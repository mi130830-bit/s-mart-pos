"""Deploy this staged overlay only after offline tests and smoke_import pass.

Production files are compared to the captured backup before any replacement.
On failure restore all changed files and restart the original service.
"""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tarfile
import time

LIVE = Path('/opt/smartpos_ai')
STAGE = Path(__file__).parent
SOURCE = STAGE / 'runtime'
BACKUP = Path('/root/jennie_before_20261010_refactor.tar.gz')
SERVICE = 'smartpos-telegram-ai.service'


def run(*args):
    subprocess.run(args, check=True)


def wait_running():
    time.sleep(5)
    return subprocess.run(['systemctl', 'is-active', '--quiet', SERVICE]).returncode == 0


if __name__ == '__main__':
    files = sorted(SOURCE.rglob('*.py'))
    originals = {}
    with tarfile.open(BACKUP) as archive:
        members = {m.name: m for m in archive.getmembers()}
        for source in files:
            relative = source.relative_to(SOURCE)
            target = LIVE / relative
            assert target.resolve().is_relative_to(LIVE), target
            member = 'opt/smartpos_ai/' + relative.as_posix()
            if target.exists():
                assert member in members, f'Unexpected existing file: {target}'
                old = archive.extractfile(members[member]).read()
                assert target.read_bytes() == old, f'Live file changed since backup: {target}'
                originals[relative.as_posix()] = old
            else:
                originals[relative.as_posix()] = None
    # Only the isolated, already tested parser dependency is added.
    run(str(LIVE / 'venv/bin/python'), '-m', 'pip', 'install', 'sqlglot==30.22.0')
    run('systemctl', 'stop', SERVICE)
    try:
        for source in files:
            target = LIVE / source.relative_to(SOURCE)
            target.parent.mkdir(parents=True, exist_ok=True)
            temp = target.with_name(target.name + '.deploy_tmp')
            shutil.copy2(source, temp)
            temp.replace(target)
        run(str(LIVE / 'venv/bin/python'), '-m', 'compileall', '-q', *[str(LIVE / p) for p in originals])
        run('systemctl', 'start', SERVICE)
        if not wait_running():
            raise RuntimeError('Service did not stay running')
    except BaseException:
        run('systemctl', 'stop', SERVICE)
        for relative, old in originals.items():
            target = LIVE / relative
            if old is None:
                target.unlink(missing_ok=True)
            else:
                target.write_bytes(old)
        run('systemctl', 'start', SERVICE)
        raise
    manifest = {str(p.relative_to(SOURCE)): hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
    (STAGE / 'deployed_manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
    print('Deployed', len(files), 'files; service active; rollback backup:', BACKUP)
