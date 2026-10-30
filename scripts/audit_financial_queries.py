"""Read-only MySQL verification of the report SQL; run beside the Dart source.

Usage on the AI host: python -B audit_financial_queries.py sales_analytics_extension.dart
Uses existing core.config connection; never writes production data.
"""
import json
from pathlib import Path
import re
import sys

sys.path.insert(0, '/opt/smartpos_ai')
from core.config import get_db_connection

source = Path(sys.argv[1]).read_text(encoding='utf-8-sig')
cost = re.search(r"return '''(COALESCE\(\$snapshot, CASE.*?)''';", source, re.S)[1]
snapshot = re.search(r": '''(\(SELECT s.cost_amount.*?)''';", source, re.S)[1]
cost = cost.replace('$snapshot', snapshot)
sales_sql = re.search(r'final sqlSales = """(.*?)""";', source, re.S)[1]
cost_sql = re.search(r'final sqlCost = """(.*?)""";', source, re.S)[1].replace('$itemCost', cost)

def query(cur, sql):
    sql = sql.replace('$groupByFormat', '%Y-%m-%d').replace('%', '%%')
    sql = sql.replace(':start', '%(start)s').replace(':end', '%(end)s')
    cur.execute(sql, {'start': '2026-10-01', 'end': '2026-10-31 23:59:59'})
    return cur.fetchall()

fixture = '''WITH `order` AS (
 SELECT 1 id, CAST('2026-10-01' AS DATETIME) createdAt, 1000 grandTotal, 'UNPAID' status
 UNION ALL SELECT 2, '2026-10-02', -100, 'COMPLETED'
 UNION ALL SELECT 3, '2026-10-02', 500, 'VOID'
), orderitem AS (
 SELECT 1 id, 1 orderId, 10 productId, 1 quantity, 1000 total, 1 conversionFactor, 800 costPrice
 UNION ALL SELECT 2, 2, 10, -1, -100, 1, 70
 UNION ALL SELECT 3, 3, 10, 1, 500, 1, 350
), order_item_audit_snapshot AS (
 SELECT 1 order_item_id, 1 quantity, 1000 line_total, 1 conversion_factor, 700 cost_amount
)
'''
conn = get_db_connection()
try:
    with conn.cursor() as cur:
        cur.execute('START TRANSACTION READ ONLY')
        sales = query(cur, fixture + sales_sql)
        costs = query(cur, fixture + cost_sql)
        assert sum(float(r['totalSales']) for r in sales) == 900
        assert sum(float(r['totalCost']) for r in costs) == 630
        assert sum(int(r['orderCount']) for r in sales) == 2
        missing = query(cur, fixture.replace('1, 70', '1, 0') + cost_sql)
        assert sum(int(r['missingCostCount']) for r in missing) == 1
        print('PASS: cash/credit sales, return, void exclusion, historical snapshot, missing-cost detection')
        print(json.dumps({'liveOctoberSales': query(cur, sales_sql),
                          'liveOctoberCosts': query(cur, cost_sql)}, default=str))
        cur.execute("SELECT id,documentNo,totalAmount,status FROM purchase_order WHERE isPaid=1 AND paidAt IS NULL AND status <> 'CANCELLED'")
        print(json.dumps({'undatedPaidPOs': cur.fetchall()}, default=str))
        conn.rollback()
finally:
    conn.close()
