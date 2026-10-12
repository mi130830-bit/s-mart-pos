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
    sql = """
    SELECT 
        (SELECT COALESCE(SUM(sales), 0) FROM (
            SELECT CASE WHEN status = 'COMPLETED' AND LOWER(paymentMethod) != 'credit' THEN grandTotal ELSE 0 END as sales FROM `order` WHERE createdAt >= '2026-08-01 00:00:00' AND createdAt <= '2026-08-31 23:59:59' AND status IN ('COMPLETED', 'UNPAID')
            UNION ALL
            SELECT ABS(amount) as sales FROM debtor_transaction WHERE createdAt >= '2026-08-01 00:00:00' AND createdAt <= '2026-08-31 23:59:59' AND transactionType = 'DEBT_PAYMENT' AND (isDeleted = 0 OR isDeleted IS NULL)
        ) as t) as cash_sales,
        (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE status != 'CANCELLED' AND createdAt >= '2026-08-01 00:00:00' AND createdAt <= '2026-08-31 23:59:59') as total_sales,
        (SELECT COUNT(id) FROM `order` WHERE status != 'CANCELLED' AND createdAt >= '2026-08-01 00:00:00' AND createdAt <= '2026-08-31 23:59:59') as total_bills,
        (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE status != 'CANCELLED' AND createdAt >= '2026-08-01 00:00:00' AND createdAt <= '2026-08-31 23:59:59') as total_purchases,
        (SELECT COUNT(id) FROM purchase_order WHERE status != 'CANCELLED' AND createdAt >= '2026-08-01 00:00:00' AND createdAt <= '2026-08-31 23:59:59') as total_pos,
        (SELECT COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND createdAt >= '2026-08-01 00:00:00' AND createdAt <= '2026-08-31 23:59:59') as total_paid_purchases,
        (SELECT COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND createdAt >= '2026-08-01 00:00:00' AND createdAt <= '2026-08-31 23:59:59') as total_unpaid_purchases,
        'เดือนที่แล้ว (สิงหาคม)' as period_label;
    """
    cur.execute(sql)
    print("Complete August Comparison:", cur.fetchone())

conn.close()

