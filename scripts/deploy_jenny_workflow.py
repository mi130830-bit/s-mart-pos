"""Guarded follow-up rollout; stage flat modules, tests, patcher and expected.json.

Default runs preflight only. expected.json must contain SHA256 for every existing
target/dependency, and null only for a new file verified absent on the server.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
import uuid
from patch_jenny_workflow import patch_bot, patch_engine, patch_parser, patch_vision_client

TRANSFORMS = {
    'telegram_ai_bot.py': patch_bot,
    'invoice_engine/engine.py': patch_engine,
    'invoice_engine/parsers/vision_parser.py': patch_parser,
    'invoice_engine/vision_client.py': patch_vision_client,
}
MODULES = ('product_setup.py', 'review_editing.py', 'photo_intake.py')
DEPENDENCIES = ('invoice_engine/catalog.py', 'invoice_engine/receiving.py',
                'invoice_engine/parsers/base_parser.py', 'invoice_engine/parsers/__init__.py')
TARGETS = set(TRANSFORMS) | {'invoice_engine/' + name for name in MODULES}


def verify(root, expected):
    if set(expected) != TARGETS | set(DEPENDENCIES):
        raise ValueError('Expected-source manifest is incomplete')
    for relative, digest in expected.items():
        path = root / relative
        actual = hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None
        if actual != digest:
            raise ValueError('Live file changed; inspect and refresh manifest: ' + relative)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--apply', action='store_true')
    args = parser.parse_args()
    root, stage = Path('/opt/smartpos_ai'), Path(__file__).resolve().parent
    expected = json.loads((stage / 'expected.json').read_text())
    verify(root, expected)
    replacements = {relative: transform((root / relative).read_text(encoding='utf-8-sig'))
                    for relative, transform in TRANSFORMS.items()}
    replacements.update({'invoice_engine/' + name: (stage / name).read_text(encoding='utf-8') for name in MODULES})
    for relative, source in replacements.items():
        compile(source, relative, 'exec')
        target = stage / 'verified' / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(source, encoding='utf-8', newline='\n')
    for relative in DEPENDENCIES:
        target = stage / 'verified' / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(root / relative, target)
    env = dict(os.environ, INVOICE_REVIEW_MODULE_ROOT=str(stage / 'verified/invoice_engine'),
               PYTHONDONTWRITEBYTECODE='1')
    subprocess.run([sys.executable, '-B', str(stage / 'invoice_review_test.py')], env=env, check=True)
    print('Preflight passed: exact source hashes, syntax, offline workflow tests.')
    if not args.apply:
        return
    backup = root / 'backups/2026-10-17' / ('jenny_workflow_' + uuid.uuid4().hex[:8])
    backup.mkdir(parents=True)
    for relative in [*replacements, 'invoice_drafts.json', 'invoice_uploads.json']:
        path = root / relative
        if path.exists():
            target = backup / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)
    print(f'BACKUP={backup}', flush=True)
    service = 'smartpos-telegram-ai.service'
    changed = []
    try:
        subprocess.run(['systemctl', 'stop', service], check=True)
        verify(root, expected)
        for relative, source in replacements.items():
            path = root / relative
            tmp = path.with_name(path.name + '.workflow-new')
            tmp.write_text(source, encoding='utf-8', newline='\n')
            os.chmod(tmp, path.stat().st_mode if path.exists() else 0o644)
            os.replace(tmp, path)
            changed.append(relative)
        subprocess.run(['systemctl', 'start', service], check=True)
        time.sleep(4)
        subprocess.run(['systemctl', 'is-active', '--quiet', service], check=True)
    except BaseException:
        subprocess.run(['systemctl', 'stop', service], check=False)
        for relative in changed:
            if (backup / relative).exists():
                shutil.copy2(backup / relative, root / relative)
            else:
                (root / relative).unlink(missing_ok=True)
        subprocess.run(['systemctl', 'start', service], check=True)
        raise
    print('Workflow deployed. No live test messages or transaction rows created.')


if __name__ == '__main__':
    main()
