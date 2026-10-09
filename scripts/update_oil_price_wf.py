import json
import subprocess

# 1. Export oil price workflow
subprocess.check_output(["docker", "exec", "-u", "node", "n8n", "n8n", "export:workflow", "--id=pos_oil_price_alert_01", "--output=/tmp/oil_export.json"])
subprocess.check_output(["docker", "cp", "n8n:/tmp/oil_export.json", "/tmp/oil_export.json"])

with open("/tmp/oil_export.json", "r", encoding="utf-8") as f:
    wf = json.load(f)

# wf is an array with 1 item or object
w = wf[0] if isinstance(wf, list) else wf

for node in w.get("nodes", []):
    if node.get("type") == "n8n-nodes-base.code" and "parameters" in node and "jsCode" in node["parameters"]:
        code = node["parameters"]["jsCode"]
        # Replace tokens
        code = code.replace("const NOTIFY_BOT_TOKEN = '7839145001:AAGYNOWwm1qCZBGpVxXpGza_RhF6pvBtdy8';", "const NOTIFY_BOT_TOKEN = '8410912861:AAHbx46faZGY4_P__oz9j7CvS6YTCQP3FWg';")
        code = code.replace("const NOTIFY_CHAT_ID = '5637538985';", "const NOTIFY_CHAT_ID = '-5507041706';")
        node["parameters"]["jsCode"] = code
        print("Updated jsCode in node:", node.get("name"))

with open("/tmp/oil_fixed.json", "w", encoding="utf-8") as f:
    json.dump([w] if not isinstance(wf, list) else wf, f, ensure_ascii=False, indent=2)

subprocess.check_output(["docker", "cp", "/tmp/oil_fixed.json", "n8n:/tmp/oil_fixed.json"])
subprocess.check_output(["docker", "exec", "-u", "node", "n8n", "n8n", "import:workflow", "--input=/tmp/oil_fixed.json"])
subprocess.check_output(["docker", "exec", "-u", "node", "n8n", "n8n", "publish:workflow", "--id=pos_oil_price_alert_01"])
print("Imported and published pos_oil_price_alert_01 successfully!")

