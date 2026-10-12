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
    # 1. Check before update
    cur.execute("SELECT COUNT(id) as active_tinted FROM product WHERE name LIKE '%สีผสม%' AND isActive = 1 AND deletedAt IS NULL")
    before_count = cur.fetchone()['active_tinted']
    print(f"Active 'สีผสม' products before: {before_count}")

    # 2. Soft delete
    cur.execute("""
        UPDATE product 
        SET isActive = 0, deletedAt = NOW() 
        WHERE name LIKE '%สีผสม%' AND isActive = 1 AND deletedAt IS NULL
    """)
    conn.commit()
    print(f"Updated (soft deleted) {cur.rowcount} products.")

    # 3. Check after update
    cur.execute("SELECT COUNT(id) as active_tinted FROM product WHERE name LIKE '%สีผสม%' AND isActive = 1 AND deletedAt IS NULL")
    after_count = cur.fetchone()['active_tinted']
    print(f"Active 'สีผสม' products after: {after_count}")

    # 4. Verify Base products (เบส A, B, C, D) are still 100% active
    cur.execute("""
        SELECT id, name, stockQuantity, retailPrice, isActive 
        FROM product 
        WHERE (name LIKE '%เบส%' OR name LIKE '%base%') AND isActive = 1 AND deletedAt IS NULL
        ORDER BY name ASC
    """)
    base_rows = cur.fetchall()
    print(f"\n✅ Base products still active: {len(base_rows)}")
    for r in base_rows:
        print(f"  - [{r['id']}] {r['name']} | Stock: {r['stockQuantity']} | Price: ฿{r['retailPrice']}")

    # 5. Verify Beger 2in1 ready-made products are still active
    cur.execute("""
        SELECT id, name, stockQuantity, retailPrice, isActive 
        FROM product 
        WHERE (name LIKE '%beger%' OR name LIKE '%เบเยอร์%') AND (name LIKE '%2in1%' OR name LIKE '%2 in 1%') AND isActive = 1 AND deletedAt IS NULL
        ORDER BY name ASC
    """)
    beger_rows = cur.fetchall()
    print(f"\n✅ Beger 2in1 products (Bases & Ready-made) still active: {len(beger_rows)}")
    for r in beger_rows:
        print(f"  - [{r['id']}] {r['name']} | Stock: {r['stockQuantity']} | Price: ฿{r['retailPrice']}")

conn.close()

