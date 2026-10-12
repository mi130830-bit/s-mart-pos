import pymysql
import re

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

with conn.cursor() as cur:
    # 1. Reactivate the 286 tinted products
    cur.execute("UPDATE product SET isActive = 1, deletedAt = NULL WHERE name LIKE '%สีผสม%'")
    conn.commit()
    print(f"Reactivated {cur.rowcount} tinted products.")

    # 2. Test lookup for specific shade e.g. 068-5 or 139-4
    cur.execute("SELECT id, name, stockQuantity, retailPrice FROM product WHERE name LIKE '%068-5%'")
    print("\nQuery 068-5:", cur.fetchall())

    cur.execute("SELECT id, name, stockQuantity, retailPrice FROM product WHERE name LIKE '%139-4%'")
    print("\nQuery 139-4:", cur.fetchall())

conn.close()

