import sqlite3
import json

db_path = '/opt/n8n_data/database.sqlite'
conn = sqlite3.connect(db_path)
cur = conn.cursor()

cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_low_stock_01'")
row = cur.fetchone()
if row:
    nodes = json.loads(row[0])
    for n in nodes:
        if n.get('name') == 'à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹€à¸‡à¸·à¹ˆà¸­à¸™à¹„à¸‚à¸ªà¸§à¸´à¸•à¸Šà¹Œ':
            n['parameters']['jsCode'] = r'''const val = $input.first()?.json?.setting_value;
const isEnabled = String(val).toLowerCase() === 'true' || val === '1' || val === 1;
const isManualOrWebhook = $execution?.mode === 'manual' || $execution?.mode === 'webhook';

// ðŸ›‘ à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸ªà¸§à¸´à¸•à¸Šà¹Œà¹€à¸›à¸´à¸”/à¸›à¸´à¸”à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸ªà¸•à¹‡à¸­à¸à¸•à¹ˆà¸³à¸ˆà¸²à¸ POS Desktop
if (!isManualOrWebhook && !isEnabled) {
  return []; // à¸›à¸´à¸”à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸­à¸¢à¸¹à¹ˆ -> à¹„à¸¡à¹ˆà¸•à¹‰à¸­à¸‡à¸ªà¹ˆà¸‡à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡
}
return $input.all();'''
            print("Updated comments in 'à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹€à¸‡à¸·à¹ˆà¸­à¸™à¹„à¸‚à¸ªà¸§à¸´à¸•à¸Šà¹Œ'")

    cur.execute("UPDATE workflow_entity SET nodes=?, updatedAt=CURRENT_TIMESTAMP WHERE id='pos_low_stock_01'",
                (json.dumps(nodes, ensure_ascii=False),))
    conn.commit()

conn.close()
print("Cleaned pos_low_stock_01 comments successfully!")

