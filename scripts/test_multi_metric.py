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
        (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_sales,
        (SELECT COUNT(id) FROM `order` WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_bills,
        (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_purchases,
        (SELECT COUNT(id) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_pos,
        (SELECT COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_paid_purchases,
        (SELECT COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_unpaid_purchases,
        'เดือนที่แล้ว (สิงหาคม)' as period_label;
    """
    cur.execute(sql)
    row = cur.fetchone()
    print("Multi-metric result:", row)

conn.close()

