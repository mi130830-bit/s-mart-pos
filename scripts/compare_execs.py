import json

text = open('/tmp/exec629.json').read()
data = json.loads(text)

# Inspect execution 628 as well
import sqlite3
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT executionId, data FROM execution_data WHERE executionId IN (628, 629)")
for eid, edata in cur.fetchall():
    print(f"\n================ EXECUTION {eid} ================")
    ed = json.loads(edata)
    # search where input data is
    for i, it in enumerate(ed):
        if isinstance(it, dict) and 'orderId' in it:
            print(f"Payload in exec {eid}:", it)
        if isinstance(it, dict) and 'channel' in it and 'botToken' in it:
            tok = ed[int(it['botToken'])] if isinstance(it['botToken'], str) and it['botToken'].isdigit() else it['botToken']
            chat = ed[int(it['targetChatId'])] if isinstance(it['targetChatId'], str) and it['targetChatId'].isdigit() else it['targetChatId']
            txt = ed[int(it['text'])] if isinstance(it['text'], str) and it['text'].isdigit() else it['text']
            print(f"Output item in exec {eid}: bot={str(tok)[:15]}, chat={chat}, title={txt.splitlines()[0] if txt else ''}")

conn.close()

