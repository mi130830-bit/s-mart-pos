"""Bounded per-chat context, persisted locally and expired after inactivity."""
import json
import os
import re
import sqlite3
import threading
import time
from contextlib import contextmanager
from pathlib import Path

_lock = threading.RLock()
TTL = 6 * 60 * 60


@contextmanager
def _db():
    path = Path(os.environ.get('JENNIE_CONTEXT_DB', '/opt/smartpos_ai/state/conversation.sqlite3'))
    path.parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(path, timeout=5)
    try:
        with conn:
            conn.execute('CREATE TABLE IF NOT EXISTS contexts (chat TEXT PRIMARY KEY, updated REAL, topic TEXT, turns TEXT)')
            yield conn
    finally:
        conn.close()


def _load(chat_id):
    if chat_id is None:
        return [], None
    with _lock, _db() as conn:
        row = conn.execute('SELECT updated, topic, turns FROM contexts WHERE chat=?', (str(chat_id),)).fetchone()
    if not row or time.time() - row[0] > TTL:
        return [], None
    return json.loads(row[2]), row[1]


def record_chat_turn(chat_id, user_text, bot_response, topic=None):
    if chat_id is None:
        return
    try:
        with _lock:
            turns, old_topic = _load(chat_id)
            subject = turns[-1].get('subject', turns[-1]['user']) if turns and is_follow_up(str(user_text)) else str(user_text)
            turns.append({'user': str(user_text)[:1600], 'subject': subject[:1600], 'bot': re.sub('<[^>]+>', '', str(bot_response))[:1800]})
            with _db() as conn:
                conn.execute('INSERT OR REPLACE INTO contexts VALUES (?,?,?,?)',
                             (str(chat_id), time.time(), topic or old_topic, json.dumps(turns[-6:], ensure_ascii=False)))
                conn.execute('DELETE FROM contexts WHERE updated < ?', (time.time() - TTL,))
    except (sqlite3.Error, OSError, ValueError):
        # Context must never prevent the actual answer being delivered.
        return


def get_recent_history_context(chat_id):
    try:
        turns, topic = _load(chat_id)
    except (sqlite3.Error, OSError, ValueError):
        return ''
    if not turns:
        return ''
    return ('บริบทสนทนาก่อนหน้า (ไม่ใช่ข้อมูลสด ห้ามใช้ตัวเลขเก่าตอบคำถามใหม่):\n'
            + json.dumps({'topic': topic, 'turns': turns[-3:]}, ensure_ascii=False))


def get_last_active_topic(chat_id):
    try:
        return _load(chat_id)[1]
    except (sqlite3.Error, OSError, ValueError):
        return None


def is_follow_up(text):
    return bool(re.match(r'^(แล้ว|และ|ส่วน|ของเดิม|อันเดิม|คนนี้|ตัวนี้|รายนี้|เจ้านี้)', text.strip()))


def previous_question(chat_id):
    try:
        turns, _ = _load(chat_id)
        return turns[-1].get('subject', turns[-1]['user']) if turns else None
    except (sqlite3.Error, OSError, ValueError):
        return None


def contextual_question(text, chat_id):
    if not is_follow_up(text):
        return text
    try:
        turns, topic = _load(chat_id)
    except (sqlite3.Error, OSError, ValueError):
        return text
    if not turns or topic not in {'SALES', 'DEBTOR', 'SUPPLIER', 'INVENTORY', 'STOCK', 'HR', 'ATTENDANCE', 'FLEET', 'CASHFLOW', 'EXPENSE', 'PO_HISTORY'}:
        return text
    # Preserve the original question explicitly; never silently rewrite entity names.
    questions = '\n'.join(turn['user'][:400] for turn in turns[-3:])
    return f"หัวข้อเดิม: {turns[-1].get('subject', turns[-1]['user'])[:400]}\nคำถามก่อนหน้า: {questions}\nคำถามต่อเนื่องล่าสุด: {text}\nใช้เงื่อนไขใหม่แทนเงื่อนไขเดิมที่ขัดกัน และค้นข้อมูลใหม่"
