import sqlite3

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT name FROM sqlite_master WHERE type='table' AND name LIKE '%exec%'")
print("Tables:", cur.fetchall())

cur.execute("SELECT * FROM execution_data WHERE executionId = 825")
row = cur.fetchone()
if row:
    print("Found execution_data for 825! Length:", len(row[1]))
    has_thai = any('\u0e00' <= char <= '\u0e7f' for char in row[1])
    has_question = '?? ?????' in row[1]
    print(f"Has Thai: {has_thai}, Has '?? ?????': {has_question}")
    
conn.close()

