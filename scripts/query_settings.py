import pymysql

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    cursorclass=pymysql.cursors.DictCursor
)

try:
    with conn.cursor() as cur:
        cur.execute("SELECT setting_key, setting_value FROM system_settings WHERE setting_key LIKE '%telegram%' OR setting_key LIKE '%n8n%'")
        rows = cur.fetchall()
        print("=== TELEGRAM & N8N SETTINGS IN MYSQL ===")
        for r in rows:
            print(f"{r['setting_key']}: {r['setting_value']}")
finally:
    conn.close()

