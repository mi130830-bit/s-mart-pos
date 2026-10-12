import pymysql
from decimal import Decimal
from datetime import datetime, date

def json_serial(obj):
    if isinstance(obj, (datetime, date)):
        return obj.isoformat()
    if isinstance(obj, Decimal):
        return float(obj)
    return str(obj)

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

with conn.cursor() as cur:
    print("--- 1. Overdue from billing_notes ---")
    cur.execute("""
        SELECT 
            bn.id, bn.documentNo, c.firstName, c.lastName, c.phone,
            bn.totalAmount, bn.issueDate, bn.dueDate,
            DATEDIFF(CURDATE(), bn.dueDate) as overdue_days,
            ROUND(bn.totalAmount * 0.03, 2) as interest_3pct,
            ROUND(bn.totalAmount * 1.03, 2) as total_with_interest
        FROM billing_notes bn
        JOIN customer c ON bn.customerId = c.id
        WHERE bn.status = 'PENDING' AND bn.dueDate < CURDATE()
        ORDER BY overdue_days DESC
        LIMIT 5;
    """)
    bn_overdue = cur.fetchall()
    print(f"Overdue Billing Notes ({len(bn_overdue)}):", bn_overdue)
    print()

    print("--- 2. Overdue from customer & debtor_transaction ---")
    cur.execute("""
        SELECT 
            c.id, c.firstName, c.lastName, c.phone, c.currentDebt,
            MIN(dt.createdAt) as first_debt_date,
            MAX(dt.createdAt) as latest_debt_date,
            DATEDIFF(CURDATE(), MAX(dt.createdAt)) as days_since_last_txn,
            ROUND(c.currentDebt * 0.03, 2) as interest_3pct,
            ROUND(c.currentDebt * 1.03, 2) as total_with_interest
        FROM customer c
        LEFT JOIN debtor_transaction dt ON c.id = dt.customerId
        WHERE c.currentDebt > 0 AND (c.isDeleted = 0 OR c.isDeleted IS NULL)
        GROUP BY c.id, c.firstName, c.lastName, c.phone, c.currentDebt
        ORDER BY c.currentDebt DESC
        LIMIT 5;
    """)
    debtors = cur.fetchall()
    for d in debtors:
        print(f"â€¢ {d['firstName']} {d['lastName']}: à¸«à¸™à¸µà¹‰ à¸¿{d['currentDebt']:,.2f} | à¸„à¹‰à¸²à¸‡à¸¡à¸² {d['days_since_last_txn']} à¸§à¸±à¸™ | à¸”à¸­à¸à¹€à¸šà¸µà¹‰à¸¢ 3% = +à¸¿{d['interest_3pct']:,.2f} (à¸£à¸§à¸¡ à¸¿{d['total_with_interest']:,.2f})")

conn.close()

