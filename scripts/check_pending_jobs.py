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
    print("=== PENDING DELIVERY JOBS TODAY ===")
    cur.execute("""
        SELECT dj.orderId, dj.firebaseJobId, dj.status, dj.createdAt,
               o.orderNumber, o.status as orderStatus, o.paymentMethod, o.deliveryType, o.grandTotal,
               c.firstName, c.lastName, c.phone
        FROM delivery_jobs dj
        LEFT JOIN `order` o ON o.id = dj.orderId
        LEFT JOIN customer c ON c.id = o.customerId
        WHERE dj.status = 'PENDING'
        ORDER BY dj.createdAt DESC
        LIMIT 10
    """)
    for r in cur.fetchall():
        print(r)

    print("\n=== S-LINK USERS ===")
    cur.execute("DESCRIBE user")
    print("user cols:", [r['Field'] for r in cur.fetchall()])
    cur.execute("SELECT id, username, role, displayName, isActive FROM user WHERE isActive = 1")
    for u in cur.fetchall():
        print(u)

conn.close()

