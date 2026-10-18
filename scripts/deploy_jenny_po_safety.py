"""Guarded Jenny PO rollout; run from an uploaded stage with expected.json.

No app build and no business transactions are used for verification. The database
guard is additive; rollback drops only its three triggers and reference table.
"""
import argparse
import gzip
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time
import uuid
from po_document_guard import install, verify, TRIGGERS

FILES = ('receiving.py', 'product_setup.py', 'review_editing.py')


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--apply', action='store_true')
    args = parser.parse_args()
    root = Path('/opt/smartpos_ai')
    stage = Path(__file__).resolve().parent
    expected = json.loads((stage / 'expected.json').read_text())
    assert set(expected) == set(FILES)

    def check_sources():
        for name, digest in expected.items():
            actual = hashlib.sha256((root / 'invoice_engine' / name).read_bytes()).hexdigest()
            if actual != digest:
                raise ValueError('Live source changed: ' + name)

    check_sources()
    verified = stage / ('verified_' + uuid.uuid4().hex[:8])
    shutil.copytree(root / 'invoice_engine', verified, ignore=shutil.ignore_patterns('__pycache__'))
    for name in FILES:
        source = (stage / name).read_text(encoding='utf-8-sig')
        compile(source, name, 'exec')
        (verified / name).write_text(source, encoding='utf-8', newline='\n')
    env = dict(os.environ, INVOICE_REVIEW_MODULE_ROOT=str(verified), PYTHONDONTWRITEBYTECODE='1')
    subprocess.run([sys.executable, '-B', str(stage / 'invoice_review_test.py')], env=env, check=True)
    subprocess.run([sys.executable, '-B', str(stage / 'test_po_document_guard_mysql.py')], check=True)
    print('Preflight passed: exact source hashes, 47 workflow cases and isolated MySQL integration.', flush=True)
    if not args.apply:
        return

    sys.path.insert(0, str(root))
    from core import get_db_connection
    backup = root / 'backups/2026-10-18' / ('jenny_po_safety_' + uuid.uuid4().hex[:8])
    backup.mkdir(mode=0o700, parents=True)
    for name in FILES:
        shutil.copy2(root / 'invoice_engine' / name, backup / name)
    rollback_sql = '\n'.join('DROP TRIGGER IF EXISTS ' + name + ';' for name in TRIGGERS)
    (backup / 'rollback_guard.sql').write_text(rollback_sql + '\nDROP TABLE IF EXISTS po_document_guard;\n')
    print('BACKUP=' + str(backup), flush=True)
    conn = get_db_connection()
    conn.autocommit(True)
    guard_installed = False
    changed = []
    service = 'smartpos-telegram-ai'

    def database_backup(cur):
        cur.execute('START TRANSACTION WITH CONSISTENT SNAPSHOT, READ ONLY')
        cur.execute('SHOW CREATE TABLE purchase_order')
        schema = cur.fetchone()
        cur.execute('SELECT * FROM purchase_order ORDER BY id')
        rows = cur.fetchall()
        with gzip.open(backup / 'purchase_order_before.json.gz', 'wt', encoding='utf-8') as out:
            json.dump({'schema': schema, 'rows': rows}, out, default=str, ensure_ascii=False)
        conn.commit()

    try:
        subprocess.run(['systemctl', 'stop', service], check=True)
        check_sources()
        for name in ('invoice_drafts.json', 'invoice_uploads.json'):
            if (root / name).exists():
                shutil.copy2(root / name, backup / name)
        install(conn, database_backup)
        guard_installed = True
        with conn.cursor() as cur:
            cur.execute('START TRANSACTION WITH CONSISTENT SNAPSHOT, READ ONLY')
            verify(cur)
            conn.commit()
        for name in FILES:
            path = root / 'invoice_engine' / name
            temp = path.with_name(name + '.po-safety-new')
            shutil.copy2(verified / name, temp)
            os.chmod(temp, path.stat().st_mode)
            os.replace(temp, path)
            changed.append(name)
        subprocess.run(['systemctl', 'start', service], check=True)
        time.sleep(4)
        subprocess.run(['systemctl', 'is-active', '--quiet', service], check=True)
    except BaseException:
        conn.rollback()
        for name in changed:
            shutil.copy2(backup / name, root / 'invoice_engine' / name)
        if guard_installed:
            with conn.cursor() as cur:
                for name in TRIGGERS:
                    cur.execute('DROP TRIGGER ' + name)
                cur.execute('DROP TABLE po_document_guard')
        subprocess.run(['systemctl', 'restart', service], check=True)
        raise
    finally:
        conn.close()
    print('PO safety deployed; original PO rows retained; service active.')


if __name__ == '__main__':
    main()
