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
    # 1. Inspect Base products (เบส A, B, C, D)
    cur.execute("""
        SELECT id, name, stockQuantity, retailPrice, costPrice
        FROM product
        WHERE (name LIKE '%เบส%' OR name LIKE '%base%') AND isActive = 1 AND deletedAt IS NULL
        ORDER BY name ASC
    """)
    base_rows = cur.fetchall()
    print(f"Found {len(base_rows)} Paint Base (เบส) Products:")
    for r in base_rows:
        print(f"  - [{r['id']}] {r['name']} | Stock: {r['stockQuantity']} | Price: ฿{r['retailPrice']}")

    # 2. Inspect generic tinted paint parent items (e.g. สีผสม Beger Cool 2in1 (กึ่งเงา) 1 กล.)
    cur.execute("""
        SELECT id, name, stockQuantity, retailPrice
        FROM product
        WHERE name LIKE '%สีผสม%' AND (name LIKE '%1 กล%' OR name LIKE '%2.5 กล%' OR name LIKE '%5 กล%' OR name LIKE '%ลิตร%') AND isActive = 1
        ORDER BY name ASC
    """)
    parent_rows = cur.fetchall()
    print(f"\nFound {len(parent_rows)} Master Tinted Parent Products:")
    for r in parent_rows[:10]:
        print(f"  - [{r['id']}] {r['name']} | Stock: {r['stockQuantity']} | Price: ฿{r['retailPrice']}")

conn.close()

