"""Mechanical extraction of independent answer branches into domain modules."""
import ast
from pathlib import Path

root = Path(__file__).parent / 'runtime/sql_engine'
path = root / 'answer_templates.py'
source = path.read_text(encoding='utf-8')
lines = source.splitlines(keepends=True)
function = next(n for n in ast.parse(source).body if isinstance(n, ast.FunctionDef))
branches = function.body[4:-1]
assert len(branches) == 36 and all(isinstance(n, ast.If) for n in branches)
names = ['fuel_updated', 'fuel_price', 'customer_profile', 'weekly_attendance',
         'po_cost_change', 'cost_history', 'linked_products', 'margin', 'product_profit',
         'product_delivery', 'delivery_total', 'unpaid_suppliers', 'leave', 'wages',
         'inactive_suppliers', 'supplier_orders', 'employees', 'overdue', 'vehicles',
         'drivers', 'shortage', 'out_of_stock', 'sales_purchases', 'purchases',
         'cashflow', 'weekday_sales', 'monthly_sales', 'hourly_sales', 'best_sellers',
         'sales_total', 'debts', 'payables', 'pending_suppliers', 'customer_debt',
         'debt_total', 'products']
groups = {
    'inventory': [0, 1, 4, 5, 6, 7, 8, 20, 21, 35],
    'people_delivery': [2, 3, 9, 10, 12, 13, 16, 18, 19],
    'finance': [11, 14, 15, 17, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34],
}
header = ('import re\nimport json\nfrom datetime import datetime, timedelta\n'
          'from ai_engine.prompts import choose_persona\n'
          'from sql_engine.heuristic_sql import VEHICLE_NAME_MAP, ROLE_NAME_MAP\n')
imports = []
for group, indices in groups.items():
    parts = [header]
    for index in indices:
        node = branches[index]
        body = ''.join(lines[node.lineno - 1:node.end_lineno])
        prelude = f'\ndef format_{names[index]}(user_question, sql_data, first, is_eric):\n'
        if index == 35:
            prelude += '    from paint_engine import get_all_active_bases\n'
        parts.append(prelude + body + '\n')
    (root / f'answers_{group}.py').write_text('\n'.join(parts), encoding='utf-8', newline='\n')
    imports.append(f"from sql_engine.answers_{group} import " + ', '.join('format_' + names[i] for i in indices))
dispatcher = '\n'.join(imports) + '''
from ai_engine.prompts import choose_persona


def try_fast_format_answer(user_question, sql_data, persona=None):
    if not sql_data:
        return None
    first = sql_data[0]
    persona_name, _ = choose_persona(user_question)
    is_eric = (persona == 'ERIC') or (persona_name == 'ERIC')
    for formatter in FORMATTERS:
        answer = formatter(user_question, sql_data, first, is_eric)
        if answer is not None:
            return answer
    return None


FORMATTERS = (
''' + ''.join(f'    format_{name},\n' for name in names) + ')\n'
path.write_text(dispatcher, encoding='utf-8', newline='\n')
