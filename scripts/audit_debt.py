import pymysql

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

with conn.cursor() as cur:
    # 1. Negative currentDebt customers
    cur.execute("SELECT id, firstName, lastName, phone, currentDebt FROM customer WHERE currentDebt < 0 ORDER BY currentDebt ASC")
    neg_custs = cur.fetchall()
    print(f"=== 1. CUSTOMERS WITH NEGATIVE CURRENT DEBT ({len(neg_custs)}) ===")
    for c in neg_custs:
        cid = c["id"]
        name = f"{c['firstName']} {c['lastName'] or ''}".strip()
        phone = c['phone'] or '-'
        
        # Debtor transactions sum
        cur.execute("SELECT SUM(amount) as tx_sum, COUNT(*) as tx_count FROM debtor_transaction WHERE customerId = %s", (cid,))
        tx_row = cur.fetchone()
        tx_sum = tx_row["tx_sum"] if tx_row["tx_sum"] is not None else 0
        tx_count = tx_row["tx_count"]
        
        # Unpaid orders in `order` table
        cur.execute("""
            SELECT 
                COUNT(*) as unpaid_count,
                SUM(grandTotal - COALESCE(received, 0)) as unpaid_amount,
                SUM(grandTotal) as total_credit_orders
            FROM `order`
            WHERE customerId = %s AND paymentMethod = 'credit' AND status = 'COMPLETED'
              AND (received IS NULL OR received < grandTotal)
        """, (cid,))
        unpaid = cur.fetchone()
        unpaid_amt = unpaid["unpaid_amount"] if unpaid["unpaid_amount"] is not None else 0
        unpaid_count = unpaid["unpaid_count"]
        
        # All credit orders
        cur.execute("""
            SELECT SUM(grandTotal) as total_credit
            FROM `order`
            WHERE customerId = %s AND paymentMethod = 'credit' AND status = 'COMPLETED'
        """, (cid,))
        tot_credit = cur.fetchone()["total_credit"] or 0
        
        print(f"ID: {cid:4d} | {name:<26} | currentDebt: {c['currentDebt']:>10.2f} | TX Sum: {tx_sum:>10.2f} | Unpaid Orders ({unpaid_count}): {unpaid_amt:>10.2f} | Total Credit Orders: {tot_credit:>10.2f}")

    print("\n" + "="*80)
    # 2. Customers where currentDebt != TX Sum
    cur.execute("""
        SELECT c.id, c.firstName, c.lastName, c.currentDebt, t.tx_sum
        FROM customer c
        JOIN (
            SELECT customerId, SUM(amount) as tx_sum 
            FROM debtor_transaction 
            GROUP BY customerId
        ) t ON c.id = t.customerId
        WHERE ABS(c.currentDebt - t.tx_sum) > 0.01
        ORDER BY ABS(c.currentDebt - t.tx_sum) DESC
        LIMIT 20
    """)
    mismatches = cur.fetchall()
    print(f"=== 2. MISMATCH BETWEEN currentDebt AND debtor_transaction ({len(mismatches)} found) ===")
    for m in mismatches:
        name = f"{m['firstName']} {m['lastName'] or ''}".strip()
        print(f"ID: {m['id']:4d} | {name:<26} | currentDebt: {m['currentDebt']:>10.2f} | TX Sum: {m['tx_sum']:>10.2f} | Diff: {m['currentDebt'] - m['tx_sum']:>10.2f}")

    print("\n" + "="*80)
    # 3. Specific deep dive on Customer 749 (à¸›à¹‰à¸²à¹€à¸¥à¹‡à¸ à¹€à¸«à¸¥à¹‡à¸à¸”à¸±à¸”)
    print("=== 3. DEEP DIVE ON CUSTOMER 749 (à¸›à¹‰à¸²à¹€à¸¥à¹‡à¸ à¹€à¸«à¸¥à¹‡à¸à¸”à¸±à¸”) ===")
    cur.execute("SELECT id, orderNumber, grandTotal, received, paymentMethod, status, createdAt FROM `order` WHERE customerId = 749 ORDER BY id DESC LIMIT 10")
    orders_749 = cur.fetchall()
    print("Recent orders for 749:")
    for o in orders_749:
        print(f"  Order #{o['id']} | Total: {o['grandTotal']} | Received: {o['received']} | Status: {o['status']} | Date: {o['createdAt']}")
    
    cur.execute("SELECT * FROM debtor_transaction WHERE customerId = 749 ORDER BY id DESC LIMIT 10")
    tx_749 = cur.fetchall()
    print("\nRecent debtor transactions for 749:")
    for t in tx_749:
        print(f"  TX #{t['id']} | Type: {t['transactionType']} | Amount: {t['amount']} | Before: {t['balanceBefore']} | After: {t['balanceAfter']} | Note: {t['note']} | Date: {t['createdAt']}")

