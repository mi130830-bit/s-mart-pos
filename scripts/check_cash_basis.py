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
        SELECT SUM(sales) as totalSales, SUM(orders) as orderCount FROM (
          SELECT DATE_FORMAT(createdAt, '%Y-%m-%d') as label, 
                 CASE WHEN status = 'COMPLETED' AND LOWER(paymentMethod) != 'credit' THEN grandTotal ELSE 0 END as sales,
                 1 as orders
          FROM `order`
          WHERE createdAt BETWEEN '2026-08-01 00:00:00' AND '2026-08-31 23:59:59' AND status IN ('COMPLETED', 'UNPAID')
          
          UNION ALL
          
          SELECT DATE_FORMAT(createdAt, '%Y-%m-%d') as label, 
                 ABS(amount) as sales,
                 0 as orders
          FROM debtor_transaction
          WHERE createdAt BETWEEN '2026-08-01 00:00:00' AND '2026-08-31 23:59:59' 
            AND transactionType = 'DEBT_PAYMENT' 
            AND (isDeleted = 0 OR isDeleted IS NULL)
        ) as t
    """
    cur.execute(sql)
    print("Cash-Basis Sales Result:", cur.fetchone())

conn.close()

