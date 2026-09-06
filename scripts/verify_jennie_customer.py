import sys
sys.path.insert(0, '/opt/smartpos_ai')
from telegram_ai_bot import try_fast_heuristic_sql, execute_safe_select_query, try_fast_format_answer

queries = [
    'ขอรายละเอียดลูกค้าชื่อเจ๊สี่หน่อย',
    'ขอรายละเอียดลูกค้าเจ๊สี่',
    'ลูกค้าชื่อ เจ๊สี่',
    'ขอข้อมูลลูกค้าเบอร์ 0815960822'
]

for q in queries:
    print('=' * 50)
    print('Test Query:', q)
    sql = try_fast_heuristic_sql(q)
    print('Generated SQL:', sql)
    if sql:
        data = execute_safe_select_query(sql)
        print('Returned Rows:', len(data) if data else 0)
        ans = try_fast_format_answer(q, data)
        print('Formatted Answer:\n', ans)
