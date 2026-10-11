"""Read-only SQL evaluation. No Telegram messages, application imports or writes.

Uses EXPLAIN only. --model additionally benchmarks the installed Local model.
"""
import argparse
import ast
import importlib
import json
import logging
from pathlib import Path
import sys
import time
import types
import urllib.request

parser = argparse.ArgumentParser()
parser.add_argument('--model', action='store_true')
parser.add_argument('--cloud', action='store_true')
args = parser.parse_args()
root = Path(__file__).parent / 'runtime'
live = Path('/opt/smartpos_ai')
for package in ['ai_engine', 'sql_engine', 'core']:
    module = types.ModuleType(package)
    module.__path__ = [str(root / package), str(live / package)]
    sys.modules[package] = module
from core import config
from ai_engine import conversation, live_context

namespace = dict(vars(config))
namespace.update(json=json, urllib=urllib, time=time)
tree = ast.parse((root / 'ai_engine/llm_client.py').read_text())
node = next(n for n in tree.body if isinstance(n, ast.FunctionDef) and n.name == 'call_local_ollama')
exec(compile(ast.Module(body=[node], type_ignores=[]), '<local-client>', 'exec'), namespace)
llm = types.ModuleType('ai_engine.llm_client')
llm.get_last_active_topic = conversation.get_last_active_topic
llm.get_recent_history_context = conversation.get_recent_history_context
llm.get_live_system_context = live_context.get_live_system_context
llm.get_hybrid_ai_response = lambda prompt, **kw: namespace['call_local_ollama'](prompt, kw.get('max_tokens', 768)) if args.model else None
sys.modules['ai_engine.llm_client'] = llm
from sql_engine import heuristic_sql, sql_formatter, schema_context
from sql_engine.query_guard import validated_sql, explain_query

questions = ['ยอดขายวันนี้', 'ยอดขายเดือนนี้', 'ยอดขายปีนี้', 'ยอดขายเมื่อวาน',
    'สินค้าขายดี', 'กำไรเดือนนี้', 'ลูกหนี้ทั้งหมด', 'ยอดหนี้รวมทั้งหมดของร้านเท่าไหร่',
    'ยอดเจ้าหนี้ซัพพลายเออร์', 'ค้างจ่ายอีกเท่าไหร่', 'พนักงานมีทั้งหมดกี่คน',
    'ใครลาบ่อยที่สุด', 'ประวัติการลา', 'เงินเดือนพนักงาน', 'คนขับวิ่งรถกี่รอบ',
    'สต็อกปูนเหลือเท่าไหร่', 'สินค้าขาดสต็อกมีอะไรบ้าง', 'เช็คราคาท่อ PVC',
    'ค้นหาสินค้าเบเยอร์', 'ต้นทุนสินค้า TOA', 'ราคาน้ำมันในระบบ',
    'วันไหนขายของดีที่สุดในแต่ละสัปดาห์', 'เดือนไหนขายดี', 'ช่วงเวลาไหนขายดีที่สุด',
    'กระแสเงินสดของที่ร้านทั้งปีนี้อยู่ที่เท่าไหร่', 'ยอดรายจ่ายเดือนนี้',
    'ประวัติราคาทุน', 'สินค้าขายต่ำกว่าทุน', 'ลูกค้าค้างชำระ', 'ซัพพลายเออร์มีใครบ้าง']
conn = config.get_db_connection()
assert conn, 'Database unavailable'
results = []
try:
    for question in questions:
        started = time.monotonic()
        try:
            sql = heuristic_sql.try_fast_heuristic_sql(question)
            if sql:
                sql = validated_sql(sql)
                explain_query(conn, sql)
            result = {'question': question, 'status': 'valid' if sql else 'needs_model'}
        except Exception as exc:
            result = {'question': question, 'status': 'invalid', 'error': str(exc)[:250]}
        result['seconds'] = round(time.monotonic() - started, 2)
        results.append(result)
        print(json.dumps(result, ensure_ascii=False), flush=True)
finally:
    conn.close()
schema, _ = schema_context.select_relevant_schema_and_examples('ยอดขายวันนี้', config.load_shop_knowledge())
print('schema_characters', len(schema), flush=True)
if args.model or args.cloud:
    # Deliberately bypass deterministic plans to measure the actual model path.
    sql_formatter.try_fast_heuristic_sql = lambda *a, **kw: None
    sql_formatter.plan_report = lambda *a, **kw: None
    for question in ['ขอจำนวนบิลและยอดขายรวมเฉพาะเดือนกันยายน 2026', 'ลูกค้าคนใดมียอดหนี้สูงสุด 3 คน']:
        started = time.monotonic()
        sql = sql_formatter.generate_sql_for_query(question, forced_mode=None if args.cloud else 'LOCAL')
        print(json.dumps({'model_question': question, 'sql': sql, 'seconds': round(time.monotonic()-started, 2)}, ensure_ascii=False), flush=True)
        assert sql, 'Model did not return valid SQL'
        if 'กันยายน' in question:
            assert '2026-09' in sql and ('2026-10' in sql or 'MONTH(' in sql), sql
            assert 'COUNT(' in sql.upper() and 'SUM(' in sql.upper(), sql
        else:
            assert 'currentDebt' in sql and 'DESC' in sql and 'LIMIT 3' in sql, sql
