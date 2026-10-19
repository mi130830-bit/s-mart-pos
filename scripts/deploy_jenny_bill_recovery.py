"""Deploy tested conversation recovery and repair only the reviewed pending draft."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
import uuid
from recover_jenny_315_28 import recover


def main():
    root = Path('/opt/smartpos_ai')
    stage = Path(__file__).resolve().parent
    expected = json.loads((stage / 'expected.json').read_text())
    key = 'INV-904b7ae898144a689f41'
    draft_path = root / 'invoice_drafts.json'
    original = json.loads(draft_path.read_text())[key]
    corrected = recover(original)
    assert len(corrected['items']) == 7 and corrected['grandTotal'] == 39175
    verified = stage / ('verified_' + uuid.uuid4().hex[:8])
    shutil.copytree(root / 'invoice_engine', verified, ignore=shutil.ignore_patterns('__pycache__'))
    for relative, digest in expected.items():
        assert hashlib.sha256((root / 'invoice_engine' / relative).read_bytes()).hexdigest() == digest, relative
        source = (stage / relative).read_text(encoding='utf-8-sig')
        compile(source, relative, 'exec')
        (verified / relative).write_text(source, encoding='utf-8', newline='\n')
    env = dict(os.environ, INVOICE_REVIEW_MODULE_ROOT=str(verified), PYTHONDONTWRITEBYTECODE='1')
    subprocess.run([sys.executable, '-B', str(stage / 'invoice_review_test.py')], env=env, check=True)
    sys.path.insert(0, str(root))
    from core import get_db_connection
    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            cur.execute('SELECT name FROM supplier WHERE id=63')
            assert cur.fetchone()['name'] == 'ปรีชาบัดกรี'
            cur.execute('SELECT id FROM purchase_order WHERE supplierId=63 AND TRIM(documentNo)=%s', ('315/28',))
            assert not cur.fetchone(), 'PO already exists; inspect instead of repairing'
    finally:
        conn.close()
    backup = root / 'backups/2026-10-19' / ('jenny_bill_recovery_' + uuid.uuid4().hex[:8])
    backup.mkdir(parents=True, mode=0o700)
    service = 'smartpos-telegram-ai'
    changed = []
    draft_written = False
    try:
        subprocess.run(['systemctl', 'stop', service], check=True)
        drafts = json.loads(draft_path.read_text())
        assert drafts[key] == original, 'Draft changed while testing; retry after inspection'
        shutil.copy2(draft_path, backup / 'invoice_drafts.json')
        for relative, digest in expected.items():
            path = root / 'invoice_engine' / relative
            assert hashlib.sha256(path.read_bytes()).hexdigest() == digest, relative
            target = backup / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)
        for relative in expected:
            path = root / 'invoice_engine' / relative
            temp = path.with_name(path.name + '.recovery-new')
            shutil.copy2(verified / relative, temp)
            os.chmod(temp, path.stat().st_mode)
            os.replace(temp, path)
            changed.append(relative)
        drafts[key] = corrected
        temp = draft_path.with_name('invoice_drafts.recovery-new')
        temp.write_text(json.dumps(drafts, ensure_ascii=False, indent=2), encoding='utf-8')
        os.chmod(temp, draft_path.stat().st_mode)
        os.replace(temp, draft_path)
        draft_written = True
        subprocess.run(['systemctl', 'start', service], check=True)
        time.sleep(4)
        subprocess.run(['systemctl', 'is-active', '--quiet', service], check=True)
    except BaseException:
        subprocess.run(['systemctl', 'stop', service], check=False)
        for relative in changed:
            shutil.copy2(backup / relative, root / 'invoice_engine' / relative)
        if draft_written:
            shutil.copy2(backup / 'invoice_drafts.json', draft_path)
        subprocess.run(['systemctl', 'start', service], check=True)
        raise
    print('BACKUP=' + str(backup))
    print('Deployed; repaired pending draft only: 7 lines, 39175, supplier 63; no SQL transaction or Telegram message created.')


if __name__ == '__main__':
    main()
