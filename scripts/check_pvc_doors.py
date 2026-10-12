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
        WHERE (name LIKE '%à¸›à¸£à¸°à¸•à¸¹%' AND (name LIKE '%pvc%' OR name LIKE '%à¸žà¸µà¸§à¸µà¸‹à¸µ%' OR name LIKE '%upvc%'))
           OR name LIKE '%à¸šà¸²à¸™à¸›à¸£à¸°à¸•à¸¹%'
        ORDER BY createdAt DESC, id DESC
    """
    cur.execute(sql)
    rows = cur.fetchall()

    print(f"Total: {len(rows)}")
    for idx, r in enumerate(rows, 1):
        status = "ðŸŸ¢" if r['isActive'] == 1 else "ðŸ”´"
        created = str(r['createdAt'])[:16]
        print(f"{idx:2d}. {status} [{r['id']}] {r['name']} | Barcode: {r['barcode']} | à¸—à¸¸à¸™: à¸¿{r['costPrice']:,.2f} | à¸‚à¸²à¸¢: à¸¿{r['retailPrice']:,.2f} | à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­: {int(r['stockQuantity'])} | à¸ªà¸£à¹‰à¸²à¸‡: {created}")

conn.close()

