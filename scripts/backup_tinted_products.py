import pymysql
import json
from datetime import datetime

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

with conn.cursor() as cur:
    cur.execute("SELECT * FROM product WHERE name LIKE '%สีผสม%'")
    rows = cur.fetchall()
    
    # Save checkpoint backup
    backup_data = {
        "timestamp": datetime.now().isoformat(),
        "count": len(rows),
        "rows": rows
    }
    
    with open('/opt/smartpos_ai/backup_tinted_products_before_delete.json', 'w', encoding='utf-8') as f:
        json.dump(backup_data, f, ensure_ascii=False, indent=2, default=str)
        
    print(f"✅ Backup created: /opt/smartpos_ai/backup_tinted_products_before_delete.json ({len(rows)} items)")

conn.close()

