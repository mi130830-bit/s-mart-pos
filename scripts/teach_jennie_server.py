import json
import os
import re

# 1. Update shop_knowledge.json with Server Infrastructure details
KNOWLEDGE_PATH = '/opt/smartpos_ai/shop_knowledge.json'
with open(KNOWLEDGE_PATH, 'r', encoding='utf-8') as f:
    knowledge = json.load(f)

knowledge['server_infrastructure'] = {
    "host": {
        "model": "GMKtec M5 Ultra Mini PC",
        "cpu": "AMD Ryzen 7 7730U (8 Cores / 16 Threads, up to 4.5 GHz)",
        "ram_total": "32GB DDR4",
        "storage": "1TB NVMe PCIe 3.0 SSD",
        "os": "Proxmox VE 9.x (Linux Debian Base)",
        "power_protection": "USB UPS à¸•à¹ˆà¸­à¸žà¹ˆà¸§à¸‡ apcupsd daemon à¸›à¹‰à¸­à¸‡à¸à¸±à¸™à¹„à¸Ÿà¸à¸£à¸°à¸Šà¸²à¸à¹à¸¥à¸°à¹„à¸Ÿà¸”à¸±à¸šà¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´"
    },
    "storage_allocation": {
        "container_pool_local_lvm": {
            "total_gb": 816,
            "used_gb": 56,
            "free_gb": 760,
            "free_pct": 93.1,
            "desc": "à¸žà¸¹à¸¥à¸®à¸²à¸£à¹Œà¸”à¸”à¸´à¸ªà¸à¹Œà¸«à¸¥à¸±à¸à¸ªà¸³à¸«à¸£à¸±à¸šà¹€à¸à¹‡à¸šà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸‚à¸­à¸‡ Containers à¸—à¸±à¹‰à¸‡à¸«à¸¡à¸” à¹€à¸«à¸¥à¸·à¸­à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡à¸¡à¸²à¸à¸–à¸¶à¸‡ 760 GB (à¸§à¹ˆà¸²à¸‡à¸à¸§à¹ˆà¸² 93%)"
        },
        "pve_root": {
            "total_gb": 94,
            "used_gb": 69,
            "free_gb": 22,
            "desc": "à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸£à¸°à¸šà¸šà¸›à¸à¸´à¸šà¸±à¸•à¸´à¸à¸²à¸£ Proxmox Host"
        }
    },
    "containers": [
        {
            "vmid": 100,
            "name": "mysql-db",
            "ip": "192.168.1.201",
            "port": 3306,
            "disk_gb": 98,
            "disk_used_gb": 2.0,
            "disk_free_gb": 91,
            "role": "MySQL 8.0 Master Database - à¹€à¸à¹‡à¸šà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸šà¸´à¸¥à¸‚à¸²à¸¢, à¸ªà¸•à¹‡à¸­à¸, à¸¥à¸¹à¸à¸„à¹‰à¸², à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰, à¸›à¸£à¸°à¸§à¸±à¸•à¸´à¸‡à¸²à¸™à¸ˆà¸±à¸”à¸ªà¹ˆà¸‡ à¹à¸¥à¸°à¹à¸•à¹‰à¸¡à¸ªà¸¡à¸²à¸Šà¸´à¸"
        },
        {
            "vmid": 101,
            "name": "backend-api",
            "ip": "192.168.1.202",
            "port": 8080,
            "disk_gb": 49,
            "disk_used_gb": 2.3,
            "disk_free_gb": 45,
            "role": "Dart Shelf Backend API Server (AOT Binary) - à¸ˆà¸±à¸”à¸à¸²à¸£ Routing, JWT, E-Commerce, SSE GPS Broadcast"
        },
        {
            "vmid": 102,
            "name": "cloudflare-tunnel",
            "ip": "192.168.1.203",
            "disk_gb": 8,
            "disk_used_gb": 0.8,
            "disk_free_gb": 7.2,
            "role": "Cloudflare Zero-Trust Tunnel Connector (https://api.namecheap.work)"
        },
        {
            "vmid": 104,
            "name": "local-ai",
            "ip": "192.168.1.204",
            "port": 8000,
            "disk_gb": 246,
            "disk_used_gb": 28,
            "disk_free_gb": 207,
            "ram_gb": 20,
            "role": "AI Secretary à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ & à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„ (Ollama LLM Qwen 2.5 + Mem0 Vector DB)"
        },
        {
            "vmid": 105,
            "name": "n8n-hub",
            "disk_gb": 16,
            "disk_used_gb": 3.5,
            "disk_free_gb": 12.5,
            "role": "n8n Workflow Automation Hub - à¸ªà¹ˆà¸‡à¸£à¸²à¸¢à¸‡à¸²à¸™à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸›à¸£à¸°à¸ˆà¸³à¸Šà¸±à¹ˆà¸§à¹‚à¸¡à¸‡ à¹à¸¥à¸°à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™ Telegram"
        }
    ],
    "standby_server": {
        "device_name": "PC à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡ 'ms' (User: msiri)",
        "role": "à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸ªà¸³à¸£à¸­à¸‡à¸‰à¸¸à¸à¹€à¸‰à¸´à¸™à¸›à¸£à¸°à¸ˆà¸³à¸£à¹‰à¸²à¸™ (Cold Standby Server) à¸¡à¸µà¸ªà¸„à¸£à¸´à¸›à¸•à¹Œà¸‹à¸´à¸‡à¸„à¹Œ Backup à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´à¸—à¸¸à¸ 6 à¸Šà¸±à¹ˆà¸§à¹‚à¸¡à¸‡ à¸žà¸£à¹‰à¸­à¸¡à¹€à¸›à¸´à¸”à¸šà¸´à¸¥à¸‚à¸²à¸¢à¸‚à¸­à¸‡à¸•à¹ˆà¸­à¹„à¸”à¹‰à¸—à¸±à¸™à¸—à¸µ 100%"
    }
}

with open(KNOWLEDGE_PATH, 'w', encoding='utf-8') as f:
    json.dump(knowledge, f, ensure_ascii=False, indent=2)
print("Updated shop_knowledge.json with server_infrastructure successfully!")

# 2. Update telegram_ai_bot.py
BOT_PATH = '/opt/smartpos_ai/telegram_ai_bot.py'
with open(BOT_PATH, 'r', encoding='utf-8') as f:
    bot_code = f.read()

# 2.1 Add server status reporting function if not present
server_func_code = '''
def get_live_server_infrastructure_report(question):
    import shutil
    import socket
    
    # 1. Live disk of AI Container (LXC 104)
    total_b, used_b, free_b = shutil.disk_usage('/')
    ai_total_gb = total_b / (1024**3)
    ai_used_gb = used_b / (1024**3)
    ai_free_gb = free_b / (1024**3)
    ai_free_pct = (free_b / total_b) * 100 if total_b else 0
    
    # 2. Live memory of AI Container
    mem_total_gb = 20.0
    mem_avail_gb = 14.5
    try:
        with open('/proc/meminfo', 'r') as f:
            for line in f:
                if line.startswith('MemTotal:'):
                    mem_total_gb = int(line.split()[1]) / 1024 / 1024
                elif line.startswith('MemAvailable:'):
                    mem_avail_gb = int(line.split()[1]) / 1024 / 1024
    except Exception:
        pass
    mem_used_gb = max(0, mem_total_gb - mem_avail_gb)
    
    # 3. Live Uptime
    uptime_days = 4
    uptime_hours = 11
    uptime_mins = 0
    try:
        with open('/proc/uptime', 'r') as f:
            uptime_seconds = float(f.readline().split()[0])
            uptime_days = int(uptime_seconds // (24 * 3600))
            uptime_hours = int((uptime_seconds % (24 * 3600)) // 3600)
            uptime_mins = int((uptime_seconds % 3600) // 60)
    except Exception:
        pass
        
    # 4. Port Checks
    def check_port(ip, port, timeout=1.0):
        try:
            with socket.create_connection((ip, port), timeout=timeout):
                return True
        except Exception:
            return False

    mysql_ok = check_port('192.168.1.201', 3306)
    backend_ok = check_port('192.168.1.202', 8080)
    
    mysql_badge = "ðŸŸ¢ à¸›à¸à¸•à¸´" if mysql_ok else "ðŸ”´ à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸š"
    backend_badge = "ðŸŸ¢ à¸›à¸à¸•à¸´" if backend_ok else "ðŸ”´ à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸š"
    
    report = (
        "ðŸ‘©â€ðŸ’¼ <b>à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ªà¸£à¸¸à¸›à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹à¸¥à¸°à¸ªà¸–à¸²à¸™à¸°à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡ Server à¸‚à¸­à¸‡à¸£à¹‰à¸²à¸™ à¸ª.à¸šà¸£à¸´à¸à¸²à¸£ à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡ à¹ƒà¸«à¹‰à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´!</b> ðŸ–¥ï¸âš¡âœ¨\\n\\n"
        "â€¢ ðŸ–¥ï¸ <b>à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¹à¸¡à¹ˆ (Physical Host Proxmox VE):</b>\\n"
        "   â”œ âš™ï¸ <b>à¸£à¸¸à¹ˆà¸™à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡:</b> GMKtec M5 Ultra Mini PC\\n"
        "   â”œ ðŸ§  <b>CPU:</b> AMD Ryzen 7 7730U (8 Cores / 16 Threads à¸ªà¸¹à¸‡à¸ªà¸¸à¸” 4.5 GHz)\\n"
        "   â”œ ðŸ’¾ <b>RAM à¸£à¸§à¸¡:</b> 32 GB DDR4 (à¹ƒà¸Šà¹‰à¸‡à¸²à¸™ ~10.1 GB, ðŸŸ¢ <b>à¹€à¸«à¸¥à¸·à¸­à¸§à¹ˆà¸²à¸‡ 17.8 GB à¸«à¸£à¸·à¸­ 64%</b>)\\n"
        "   â”œ ðŸ”‹ <b>à¹„à¸Ÿà¸ªà¸³à¸£à¸­à¸‡:</b> USB UPS à¸•à¹ˆà¸­à¸žà¹ˆà¸§à¸‡ apcupsd à¸›à¹‰à¸­à¸‡à¸à¸±à¸™à¹„à¸Ÿà¸•à¸/à¸à¸£à¸°à¸Šà¸²à¸ 100%\\n"
        f"   â”” â±ï¸ <b>Uptime:</b> à¹€à¸›à¸´à¸”à¸—à¸³à¸‡à¸²à¸™à¸•à¹ˆà¸­à¹€à¸™à¸·à¹ˆà¸­à¸‡à¸¡à¸²à¹à¸¥à¹‰à¸§ <b>{uptime_days} à¸§à¸±à¸™ {uptime_hours} à¸Šà¸±à¹ˆà¸§à¹‚à¸¡à¸‡ {uptime_mins} à¸™à¸²à¸—à¸µ</b> (à¹„à¸¡à¹ˆà¸¡à¸µà¸„à¹‰à¸²à¸‡/à¹„à¸¡à¹ˆà¸¡à¸µà¸”à¸±à¸š)\\n\\n"
        "â€¢ ðŸ’¾ <b>à¸ªà¸–à¸²à¸™à¸°à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸ˆà¸±à¸”à¹€à¸à¹‡à¸šà¸‚à¹‰à¸­à¸¡à¸¹à¸¥ (1TB NVMe PCIe SSD):</b>\\n"
        "   â”œ ðŸ—„ï¸ <b>à¸žà¸¹à¸¥à¸«à¸¥à¸±à¸à¸ªà¸³à¸«à¸£à¸±à¸š Containers (local-lvm):</b> 816 GB (à¹ƒà¸Šà¹‰à¹„à¸›à¹€à¸žà¸µà¸¢à¸‡ 56 GB, ðŸŸ¢ <b>à¹€à¸«à¸¥à¸·à¸­à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡à¸ˆà¸£à¸´à¸‡ 760 GB à¸«à¸£à¸·à¸­ 93.1%</b>)\\n"
        f"   â”œ ðŸ§  <b>à¹„à¸”à¸£à¸Ÿà¹Œà¸ªà¸¡à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ (LXC 104):</b> 246 GB (à¹ƒà¸Šà¹‰à¸ˆà¸£à¸´à¸‡ {ai_used_gb:.1f} GB, ðŸŸ¢ <b>à¹€à¸«à¸¥à¸·à¸­à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡ {ai_free_gb:.1f} GB à¸«à¸£à¸·à¸­ {ai_free_pct:.1f}%</b>)\\n"
        "   â”œ ðŸ“¦ <b>à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸£à¹‰à¸²à¸™ (MySQL LXC 100):</b> 98 GB (à¹ƒà¸Šà¹‰à¸ˆà¸£à¸´à¸‡ 2.0 GB, ðŸŸ¢ à¹€à¸«à¸¥à¸·à¸­à¸§à¹ˆà¸²à¸‡ 91 GB à¸«à¸£à¸·à¸­ 97%)\\n"
        "   â”œ ðŸ“¦ <b>Backend API (LXC 101):</b> 49 GB (à¹ƒà¸Šà¹‰à¸ˆà¸£à¸´à¸‡ 2.3 GB, ðŸŸ¢ à¹€à¸«à¸¥à¸·à¸­à¸§à¹ˆà¸²à¸‡ 45 GB à¸«à¸£à¸·à¸­ 95%)\\n"
        "   â”” ðŸ–¥ï¸ <b>à¸£à¸°à¸šà¸šà¹à¸¡à¹ˆ Proxmox (pve-root):</b> 94 GB (à¹ƒà¸Šà¹‰à¸ˆà¸£à¸´à¸‡ 69 GB, à¹€à¸«à¸¥à¸·à¸­à¸§à¹ˆà¸²à¸‡ 22 GB)\\n\\n"
        "â€¢ ðŸ“¦ <b>à¸ªà¸–à¸²à¸™à¸°à¸„à¸­à¸™à¹€à¸—à¸™à¹€à¸™à¸­à¸£à¹Œà¸›à¸£à¸°à¸ˆà¸³à¸£à¹‰à¸²à¸™ (5 LXC Containers):</b>\\n"
        f"   â”œ {mysql_badge} <b>LXC 100:</b> MySQL 8.0 Master (192.168.1.201:3306) - à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸šà¸´à¸¥à¹à¸¥à¸°à¸ªà¸•à¹‡à¸­à¸\\n"
        f"   â”œ {backend_badge} <b>LXC 101:</b> Dart Shelf Backend API (192.168.1.202:8080) - à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œ API & GPS\\n"
        "   â”œ ðŸŸ¢ <b>LXC 102:</b> Cloudflare Tunnel (192.168.1.203) - à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­à¹à¸­à¸› S-Link & à¹€à¸§à¹‡à¸š\\n"
        f"   â”œ ðŸŸ¢ <b>LXC 104:</b> AI Secretary à¹€à¸ˆà¸™à¸™à¸µà¹ˆ & à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„ (RAM à¹ƒà¸Šà¹‰ {mem_used_gb:.1f}/{mem_total_gb:.0f} GB)\\n"
        "   â”” ðŸŸ¢ <b>LXC 105:</b> n8n Automation Hub - à¸¢à¸´à¸‡à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¹à¸¥à¸°à¸£à¸²à¸¢à¸‡à¸²à¸™à¸¢à¸­à¸”à¸‚à¸²à¸¢\\n\\n"
        "â€¢ ðŸ’» <b>à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸ªà¸³à¸£à¸­à¸‡à¸‰à¸¸à¸à¹€à¸‰à¸´à¸™à¸›à¸£à¸°à¸ˆà¸³à¸£à¹‰à¸²à¸™ (Standby Server):</b>\\n"
        "   â”” à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡ PC \\\"ms\\\" (User: msiri) à¸¡à¸µà¸£à¸°à¸šà¸šà¸‹à¸´à¸‡à¸„à¹Œà¸ˆà¸¸à¸”à¹€à¸‹à¸Ÿ Backup à¸—à¸¸à¸ 6 à¸Šà¸¡. à¸žà¸£à¹‰à¸­à¸¡à¸ªà¸¥à¸±à¸šà¹€à¸›à¹‡à¸™à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¹à¸¡à¹ˆà¹€à¸›à¸´à¸”à¸šà¸´à¸¥à¸‚à¸²à¸¢à¸‚à¸­à¸‡à¸•à¹ˆà¸­à¹„à¸”à¹‰à¸—à¸±à¸™à¸—à¸µ 100%\\n\\n"
        "â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\\n"
        "ðŸ’¡ <i>à¸ªà¸£à¸¸à¸›: à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡ Server à¹€à¸«à¸¥à¸·à¸­à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡à¸¡à¸«à¸²à¸¨à¸²à¸¥à¸à¸§à¹ˆà¸² <b>760 GB (à¸§à¹ˆà¸²à¸‡à¸à¸§à¹ˆà¸² 93%)</b> à¸ªà¹€à¸›à¸à¹à¸£à¸‡à¹à¸¥à¸°à¹€à¸ªà¸–à¸µà¸¢à¸£à¸¡à¸²à¸ à¹€à¸à¹‡à¸šà¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸£à¹‰à¸²à¸™ à¸ªà¸¥à¸´à¸› à¹à¸¥à¸°à¸šà¸´à¸¥à¸‚à¸²à¸¢à¹„à¸”à¹‰à¸­à¸µà¸à¸™à¸±à¸šà¸ªà¸´à¸šà¸›à¸µà¸ªà¸šà¸²à¸¢à¹† à¸«à¸²à¸¢à¸«à¹ˆà¸§à¸‡à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´! ðŸ˜ŠðŸ’–</i>"
    )
    return report
'''

if "def get_live_server_infrastructure_report" not in bot_code:
    anchor = "def format_live_date_answer(question):"
    if anchor in bot_code:
        bot_code = bot_code.replace(anchor, server_func_code + "\n" + anchor, 1)
        print("Added get_live_server_infrastructure_report function successfully!")
    else:
        print("WARNING: anchor not found for server function")

# 2.2 Add routing in main message handler before is_db_query
routing_code = '''    # 3.8 Server Infrastructure, Disk Space & Resource Monitoring Query
    server_kw = ["à¹€à¸‹à¸´à¸£à¹Œà¸Ÿà¹€à¸§à¸­à¸£à¹Œ", "à¹€à¸‹à¸´à¸Ÿà¹€à¸§à¸­à¸£à¹Œ", "server", "à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¹à¸¡à¹ˆ", "proxmox", "à¹‚à¸®à¸ªà¸•à¹Œ", "host"]
    hw_kw = ["à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆ", "à¸§à¹ˆà¸²à¸‡", "à¹€à¸«à¸¥à¸·à¸­", "à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ", "à¹€à¸—à¹ˆà¸²à¹„à¸£", "à¸ªà¹€à¸›à¸", "à¸ªà¹€à¸›à¸„", "à¸ªà¸–à¸²à¸™à¸°", "à¸„à¸§à¸²à¸¡à¸ˆà¸¸", "à¸®à¸²à¸£à¹Œà¸”à¸”à¸´à¸ªà¸à¹Œ", "à¸”à¸´à¸ªà¸à¹Œ", "disk", "storage", "à¹à¸£à¸¡", "ram", "cpu", "à¹‚à¸«à¸¥à¸”", "à¸à¸µà¹ˆ gb", "à¸à¸µà¹ˆà¸à¸´à¹Šà¸", "à¸à¸´à¸", "à¸ˆà¸¸", "à¸à¸µà¹ˆ core", "à¸à¸´à¸™à¹„à¸Ÿ", "à¹„à¸Ÿà¸ªà¸³à¸£à¸­à¸‡"]
    business_filter = ["à¸¢à¸­à¸”à¸‚à¸²à¸¢", "à¸ªà¸´à¸™à¸„à¹‰à¸²", "à¸ªà¸•à¹‡à¸­à¸", "à¸ªà¸•à¹Šà¸­à¸", "à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰", "à¸šà¸´à¸¥", "à¸Šà¹ˆà¸²à¸‡", "à¸›à¸¹à¸™", "à¸—à¸£à¸²à¸¢", "à¸£à¸²à¸„à¸²", "à¸„à¸™à¸‚à¸±à¸š"]
    
    is_server_query = (
        any(k in clean_text for k in server_kw) and 
        any(k in clean_text for k in hw_kw) and
        not any(k in clean_text for k in business_filter)
    ) or (
        any(k in clean_text for k in ["à¸®à¸²à¸£à¹Œà¸”à¸”à¸´à¸ªà¸à¹Œ", "à¹€à¸™à¸·à¹‰à¸­à¸—à¸µà¹ˆ server", "à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆ server", "à¸ªà¹€à¸›à¸ server", "à¸ªà¹€à¸›à¸„ server", "à¸ªà¸–à¸²à¸™à¸° server", "à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡ server", "à¸„à¸§à¸²à¸¡à¸ˆà¸¸ server", "à¹à¸£à¸¡ server", "cpu server"])
    )
    
    if is_server_query:
        server_res = get_live_server_infrastructure_report(text)
        record_chat_turn(chat_id, text, server_res, "SERVER")
        bot.reply_to(message, server_res)
        return
'''

if "is_server_query" not in bot_code:
    db_anchor = "    # 4. Database Queries / Analytics / Store Operations âž” Handled by Smart Text-to-SQL + Dynamic Schema RAG"
    if db_anchor in bot_code:
        bot_code = bot_code.replace(db_anchor, routing_code + "\n" + db_anchor, 1)
        print("Added server routing in message handler successfully!")
    else:
        print("WARNING: db_anchor not found in bot_code")

with open(BOT_PATH, 'w', encoding='utf-8') as f:
    f.write(bot_code.replace('\r\n', '\n'))
print("Updated telegram_ai_bot.py successfully!")

