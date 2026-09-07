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
        SELECT id, barcode, name, costPrice, averageCostPrice, retailPrice, stockQuantity, isActive, createdAt
        FROM product
        WHERE (name LIKE '%ประตู%' AND (name LIKE '%pvc%' OR name LIKE '%พีวีซี%' OR name LIKE '%upvc%'))
           OR name LIKE '%บานประตู%'
        ORDER BY createdAt DESC, id DESC
    """
    cur.execute(sql)
    rows = cur.fetchall()

    print(f"Total: {len(rows)}")
    for idx, r in enumerate(rows, 1):
        status = "🟢" if r['isActive'] == 1 else "🔴"
        created = str(r['createdAt'])[:16]
        print(f"{idx:2d}. {status} [{r['id']}] {r['name']} | Barcode: {r['barcode']} | ทุน: ฿{r['costPrice']:,.2f} | ขาย: ฿{r['retailPrice']:,.2f} | คงเหลือ: {int(r['stockQuantity'])} | สร้าง: {created}")

conn.close()
