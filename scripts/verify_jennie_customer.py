import sys
sys.path.insert(0, '/opt/smartpos_ai')
from telegram_ai_bot import try_fast_heuristic_sql, execute_safe_select_query, try_fast_format_answer

queries = [
    'à¸‚à¸­à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸¥à¸¹à¸à¸„à¹‰à¸²à¸Šà¸·à¹ˆà¸­à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆà¸«à¸™à¹ˆà¸­à¸¢',
    'à¸‚à¸­à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸¥à¸¹à¸à¸„à¹‰à¸²à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆ',
    'à¸¥à¸¹à¸à¸„à¹‰à¸²à¸Šà¸·à¹ˆà¸­ à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆ',
    'à¸‚à¸­à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸¥à¸¹à¸à¸„à¹‰à¸²à¹€à¸šà¸­à¸£à¹Œ 0815960822'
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

