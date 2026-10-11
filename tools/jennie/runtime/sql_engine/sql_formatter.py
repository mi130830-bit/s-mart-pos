"""Public compatibility facade for SQL planning, execution and answers."""
import html
from datetime import date
from core.config import logger, get_db_connection, load_shop_knowledge
from ai_engine.llm_client import get_hybrid_ai_response, get_recent_history_context, get_live_system_context
from ai_engine.conversation import contextual_question, is_follow_up, previous_question
from ai_engine.sql_cloud import plan_sql
from ai_engine.privacy import requires_local
from sql_engine.heuristic_sql import try_fast_heuristic_sql
from sql_engine.commands import auto_detect_expense_category, record_expense_to_db, create_auto_po_draft
from sql_engine.answer_templates import try_fast_format_answer
from sql_engine.query_guard import clean_sql_string, validated_sql, execute_safe_select_query, explain_query
from sql_engine.schema_context import select_relevant_schema_and_examples
from sql_engine.report_planner import plan_report, needs_precise_planning, resolve_period_follow_up


def _checked(candidate):
    sql = validated_sql(candidate)
    conn = get_db_connection()
    if not conn:
        raise RuntimeError('Database unavailable')
    try:
        explain_query(conn, sql)
    finally:
        conn.close()
    return sql


def generate_sql_for_query(user_question, chat_id=None, forced_mode=None):
    question = contextual_question(user_question, chat_id)
    if requires_local(question):
        forced_mode = 'LOCAL'
    error = ''
    resolved = resolve_period_follow_up(user_question, previous_question(chat_id))
    planned = plan_report(resolved or user_question) if resolved or not is_follow_up(user_question) else None
    if planned:
        try:
            return _checked(planned)
        except Exception as exc:
            error = str(exc)[:400]
    if forced_mode == 'LOCAL' and not is_follow_up(user_question) and not needs_precise_planning(user_question):
        try:
            fast = try_fast_heuristic_sql(user_question, chat_id)
            if fast:
                return _checked(fast)
        except Exception as exc:
            error = str(exc)[:400]
            logger.warning('Heuristic validation failed: %s', type(exc).__name__)
    try:
        # Store-taught examples may contain private values; cloud receives metadata only.
        knowledge = load_shop_knowledge() if forced_mode == 'LOCAL' else {}
        schema, examples = select_relevant_schema_and_examples(question, knowledge)
    except Exception as exc:
        logger.warning('Schema unavailable: %s', type(exc).__name__)
        return None
    prompt = f'''Return one MySQL SELECT only, or NO_SQL if ambiguous.
Use exact schema below. Keep requested names and dates. Today={date.today()}.
SUM is money; COUNT is count. Never multiply order totals by joined item count.
Exclude CANCELLED orders. Product: isActive=1 AND deletedAt IS NULL.
Customer names: firstName/lastName. Profit: historical orderitem.costPrice.
Latest question overrides old dates. Detail LIMIT 30.
{schema}
Example (adapt to question):
{examples}
Question: {question}
Previous validation error: {error}
'''
    for attempt in range(2):
        if forced_mode == 'LOCAL':
            raw = get_hybrid_ai_response(prompt, system_instruction='You generate accurate MySQL reports. Output only SQL.', max_tokens=384, forced_mode='LOCAL')
        else:
            raw = plan_sql(prompt)
        if not raw or raw.strip() == 'NO_SQL':
            return None
        try:
            return _checked(raw)
        except Exception as exc:
            logger.warning('SQL attempt %s rejected: %s', attempt + 1, type(exc).__name__)
            prompt += f'\nYour previous SQL was rejected: {str(exc)[:400]}. Correct it using only the actual schema.\n'
    return None


def exact_data_answer(question, data):
    lines = ['ข้อมูลที่ตรวจพบจากฐานข้อมูลร้าน:', html.escape(question[:180])]
    labels = {'id': 'รหัส', 'firstName': 'ชื่อ', 'lastName': 'นามสกุล',
              'currentDebt': 'หนี้คงค้าง', 'total_expense': 'รายจ่ายรวม',
              'expense_count': 'จำนวนรายจ่าย', 'period_label': 'ช่วงเวลา',
              'total_bills': 'จำนวนบิล', 'total_sales': 'ยอดขาย',
              'total_revenue': 'ยอดขาย', 'total_profit': 'กำไร', 'name': 'ชื่อรายการ'}
    shown = 0
    for row in data[:15]:
        line = ' • ' + ' | '.join(f'{labels.get(k, str(k))}: {v}' for k, v in row.items())
        line = html.escape(line[:1200])
        if sum(map(len, lines)) + len(line) > 3200:
            break
        lines.append(line)
        shown += 1
    if len(data) > shown:
        lines.append(f'แสดง {shown} จาก {len(data)} รายการที่ดึงมา')
    return '\n'.join(lines)


def format_data_with_jennie(user_question, sql_data, chat_id=None, forced_mode=None, persona=None):
    if not sql_data:
        return 'ไม่พบข้อมูลตรงตามเงื่อนไขค่ะพี่ติ'
    try:
        answer = try_fast_format_answer(user_question, sql_data, persona=persona)
        if answer:
            return answer
    except Exception as exc:
        logger.warning('Answer template failed: %s', type(exc).__name__)
    # Unknown result shapes stay exact: no invented amounts, units or conclusions.
    return exact_data_answer(user_question, sql_data)
