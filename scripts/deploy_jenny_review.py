"""Run on LXC 104 from a staged directory; default is preflight only.

Stage product_setup.py, receiving.py, invoice_review_test.py and expected.json
alongside this script. --apply backs up and replaces only reviewed files,
patching the live bot/engine to retain unrelated server-only changes.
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


def patch_bot(source):
    start = source.index('def process_invoice_photo(')
    a = source.index('        markup = types.InlineKeyboardMarkup()', start)
    b = source.index('        try:\n            bot.delete_message', a)
    source = source[:a] + source[b:]
    old = '        bot.send_message(chat_id, card_text, parse_mode="HTML", reply_markup=markup)'
    a = source.index(old, start)
    source = source[:a] + ('        from invoice_engine.product_setup import send_entry\n'
                          '        send_entry(bot, types, res)') + source[a+len(old):]
    return source.replace('        res["ownerChatId"] = chat_id\n',
        '        res["ownerChatId"] = chat_id\n        res["guidedReview"] = True\n', 1)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--apply', action='store_true')
    args = parser.parse_args()
    root, stage = Path('/opt/smartpos_ai'), Path(__file__).resolve().parent
    expected = json.loads((stage / 'expected.json').read_text())
    for relative, digest in expected.items():
        if hashlib.sha256((root / relative).read_bytes()).hexdigest() != digest:
            raise RuntimeError(f'Live source changed: {relative}; compare again before deployment')

    bot = patch_bot((root / 'telegram_ai_bot.py').read_text(encoding='utf-8'))
    engine = (root / 'invoice_engine/engine.py').read_text(encoding='utf-8')
    old = "            for item, product_id in zip(draft['items'], result['item_product_ids']):"
    assert engine.count(old) == 1
    engine = engine.replace(old,
        "            received_items = [item for item in draft['items'] if not item.get('skipped')]\n"
        "            for item, product_id in zip(received_items, result['item_product_ids']):")
    replacements = {
        'telegram_ai_bot.py': bot,
        'invoice_engine/engine.py': engine,
        'invoice_engine/product_setup.py': (stage / 'product_setup.py').read_text(encoding='utf-8'),
        'invoice_engine/receiving.py': (stage / 'receiving.py').read_text(encoding='utf-8'),
    }
    for relative, source in replacements.items():
        compile(source, relative, 'exec')
    shutil.copy2(root / 'invoice_engine/catalog.py', stage / 'catalog.py')
    env = dict(os.environ, INVOICE_REVIEW_MODULE_ROOT=str(stage), PYTHONDONTWRITEBYTECODE='1')
    subprocess.run([sys.executable, '-B', str(stage / 'invoice_review_test.py')], env=env, check=True)

    # Import only the existing connection provider, never the running Telegram bot.
    sys.path.insert(0, str(root))
    from core import get_db_connection
    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT IS_NULLABLE FROM information_schema.COLUMNS WHERE "
                        "TABLE_SCHEMA=DATABASE() AND TABLE_NAME='product' AND COLUMN_NAME='barcode'")
            row = cur.fetchone()
            if not row or row['IS_NULLABLE'] != 'YES':
                raise RuntimeError('product.barcode is not nullable; no database migration was authorized')
            cur.execute("SELECT id FROM product WHERE isActive=1 LIMIT 1")
            assert cur.fetchone(), 'No active product catalog'
    finally:
        conn.close()
    print('Preflight passed: source hashes, syntax, offline tests, nullable barcode and SQL catalog.')
    if not args.apply:
        return

    # Snapshot all touched production sources before stopping the process.
    backup = root / 'backups' / '2026-10-17' / ('jenny_review_' + uuid.uuid4().hex[:8])
    backup.mkdir(parents=True)
    for relative in replacements:
        target = backup / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(root / relative, target)
    print(f'BACKUP={backup}', flush=True)
    service = 'smartpos-telegram-ai.service'
    try:
        subprocess.run(['systemctl', 'stop', service], check=True)
        for relative, source in replacements.items():
            path = root / relative
            temporary = path.with_name(path.name + '.jenny-new')
            temporary.write_text(source, encoding='utf-8', newline='\n')
            os.chmod(temporary, path.stat().st_mode)
            os.replace(temporary, path)
        subprocess.run(['systemctl', 'start', service], check=True)
        time.sleep(4)
        subprocess.run(['systemctl', 'is-active', '--quiet', service], check=True)
    except BaseException:
        for relative in replacements:
            shutil.copy2(backup / relative, root / relative)
        subprocess.run(['systemctl', 'restart', service], check=True)
        raise
    print('Deployed; service active. No test messages sent; no PO or product rows inserted.')


if __name__ == '__main__':
    main()
