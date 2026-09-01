# แผนกู้คืนระบบฉุกเฉินและย้อนกลับ (Disaster Recovery & Rollback Plan)
**ระบบ SmartPOS & S-Link Ecosystem | ร้าน ส.บริการ ท่าข้าม**
*จัดทำและอนุมัติล่าสุด: 2026-08-31*

---

## 🌟 1. ภาพรวมสถาปัตยกรรมและจุดเซฟ (Architecture & Backup Topology)

```
                              ┌────────────────────────────────────────────────────────┐
                              │            Cloudflare Single Tunnel (Zero Trust)       │
                              │           (https://api.namecheap.work -> Port 8080)    │
                              └───────────────────────────┬────────────────────────────┘
                                                          │ Ingress
                                                          ▼
┌──────────────────────────────────────────────────────────────────────────────────────────────────┐
│                   Proxmox VE 9.x Host (192.168.1.200) + USB UPS (apcupsd)                        │
│                   Automatic Snapshot Backup: ทุกวันพุธ และ วันอาทิตย์ เวลา 02:00 น.              │
├──────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 📦 LXC 100: MySQL 8.0 Master (192.168.1.201)                                                     │
│   • DB: `sorborikan` | Automated Backup Cron ทุก 6 ชั่วโมง (00:00, 06:00, 12:00, 18:00)           │
│   • Backup Path: `/backup/sorborikan_YYYYMMDD_HHMMSS.sql.gz` (เก็บบน Disk 14 วัน)                │
│   • Quick Restore Script: `/opt/scripts/restore_mysql.sh`                                        │
├──────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 📦 LXC 101: Dart Shelf API Server (192.168.1.202:8080)                                           │
│   • Service: `pos-backend.service`                                                               │
│   • App Directory: `/opt/pos_backend`                                                            │
├──────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 📦 LXC 102: Cloudflare Tunnel Connector (192.168.1.203)                                          │
│   • Service: `cloudflared.service`                                                               │
├──────────────────────────────────────────────────────────────────────────────────────────────────┤
│ 🧠 LXC 104: AI Secretary & Analytics "น้องเจนนี่" (192.168.1.204:8000)                           │
│   • Engine: Ollama Local LLM (`qwen2.5:7b` - Single High Intelligence Model)                     │
│   • Service: `smartpos-telegram-ai.service` & `smartpos-face-recognition.service`                │
└──────────────────────────────────────────────────────────────────────────────────────────────────┘
```

---

## 🛡️ 2. แผนรับมือสถานการณ์ฉุกเฉิน 5 ระดับ (5 Emergency Disaster Playbooks)

### 🔴 Playbook 1: ฐานข้อมูล MySQL เสียหาย / ข้อมูลหาย / ลบบิลผิด (Database Disaster)
* **เป้าหมายกู้คืน:** RPO < 6 ชั่วโมง | RTO < 2 นาที
* **ขั้นตอนปฏิบัติการ:**
  1. SSH เข้าตู้ MySQL Master (LXC 100):
     ```bash
     ssh root@192.168.1.201
     ```
  2. กู้คืนจากจุดเซฟล่าสุดอัตโนมัติ (คำสั่งเดียว):
     ```bash
     /opt/scripts/restore_mysql.sh
     ```
  3. หรือเลือกกู้คืนจากไฟล์จุดเซฟเฉพาะช่วงเวลา:
     ```bash
     /opt/scripts/restore_mysql.sh /backup/sorborikan_20260831_120000.sql.gz
     ```
  4. ตรวจสอบความถูกต้องของฐานข้อมูล:
     ```bash
     mysql -u admin -p1234 sorborikan -e "SELECT count(*) FROM \`order\`; SELECT count(*) FROM customer;"
     ```

---

### 🟠 Playbook 2: เซิร์ฟเวอร์ API Backend รวน / มีบั๊กจากการอัปเดต (Backend API Failure)
* **เป้าหมายกู้คืน:** RTO < 30 วินาที
* **ขั้นตอนปฏิบัติการ:**
  1. SSH เข้าตู้ API Server (LXC 101):
     ```bash
     ssh root@192.168.1.202
     ```
  2. ตรวจสอบสถานะและ Log ความผิดพลาด:
     ```bash
     systemctl status pos-backend.service --no-pager
     journalctl -u pos-backend.service -n 50 --no-pager
     ```
  3. สั่ง Restart Service:
     ```bash
     systemctl restart pos-backend.service
     ```
  4. หากโค้ดเวอร์ชันใหม่อัปเดตแล้วพัง ให้ Rollback Binary หรือไฟล์ `.bak`:
     ```bash
     cp /opt/pos_backend/bin/server.dart.bak /opt/pos_backend/bin/server.dart
     systemctl restart pos-backend.service
     ```

---

### 🟡 Playbook 3: Cloudflare Tunnel หลุด / เน็ตภายนอกดับ (Tunnel / Internet Outage)
* **สถานะระบบ:** การขายหน้าร้าน (POS Desktop) ทำงานต่อได้ 100% ผ่าน Local LAN (`192.168.1.201`)
* **ขั้นตอนปฏิบัติการ:**
  1. SSH เข้าตู้ Cloudflare Tunnel (LXC 102):
     ```bash
     ssh root@192.168.1.203
     systemctl restart cloudflared
     ```
  2. สำหรับพนักงานขับรถ S-Link ที่อยู่ในร้าน: สลับไปใช้ Wi-Fi ร้าน หรือยิงตรงเข้า LAN IP `http://192.168.1.202:8080`
  3. สำหรับเครื่องแคชเชียร์ POS Desktop: ไม่ได้รับผลกระทบใดๆ เพราะเชื่อมต่อตรงผ่าน LAN Master อยู่แล้ว

---

### 🔵 Playbook 4: AI น้องเจนนี่ Telegram ค้าง / ไม่ตอบคำถาม (AI Secretary Timeout)
* **เป้าหมายกู้คืน:** RTO < 10 วินาที
* **ขั้นตอนปฏิบัติการ:**
  1. SSH เข้าตู้ AI Server (LXC 104):
     ```bash
     ssh root@192.168.1.204
     ```
  2. สั่งรีสตาร์ทบริการ AI Bot:
     ```bash
     systemctl restart smartpos-telegram-ai.service
     ```
  3. ตรวจสอบสถานะ Ollama Model (ใช้ `qwen2.5:7b` ตัวเดียว ไม่ให้โมเดลอื่นแย่ง RAM):
     ```bash
     ollama ps
     ```
  4. หากมีโมเดลอื่นค้างอยู่ ให้สั่งปลด:
     ```bash
     ollama stop qwen2.5:14b
     ollama stop qwen2.5:3b
     ```

---

### 🟣 Playbook 5: ฮาร์ดแวร์ Mini PC พังยับเยิน / SSD พัง (Total Bare-Metal Hardware Loss)
* **เป้าหมายกู้คืน:** RTO < 30 นาที (สร้าง Host ใหม่และ Restore Snapshot)
* **ขั้นตอนปฏิบัติการ:**
  1. นำ Mini PC สำรอง หรือพีซีสำรอง ติดตั้ง Proxmox VE 9.x ผ่าน USB Installer (ใช้เวลา ~5 นาที)
  2. ตั้งค่า IP Host เป็น `192.168.1.200/24` Gateway `192.168.1.1`
  3. ดึง Snapshot สำรองของตู้ (100, 101, 102, 104) จาก External Backup / USB Drive
  4. สั่ง Restore คอนเทนเนอร์คืนชีพ:
     ```bash
     qmrestore /var/lib/vz/dump/vzdump-lxc-100-*.tar.zst 100
     qmrestore /var/lib/vz/dump/vzdump-lxc-101-*.tar.zst 101
     qmrestore /var/lib/vz/dump/vzdump-lxc-102-*.tar.zst 102
     qmrestore /var/lib/vz/dump/vzdump-lxc-104-*.tar.zst 104
     ```
  5. สั่ง Start ทุกตู้:
     ```bash
     pct start 100 && pct start 101 && pct start 102 && pct start 104
     ```

---

## 💻 3. เครื่องสำรองฉุกเฉินประจำร้าน (Designated Standby Server: เครื่อง "ms")

### 🔹 บทบาทและหน้าที่ของเครื่อง "ms"
เครื่องคอมพิวเตอร์ประจำร้านชื่อ **`ms`** (User: `msiri`) ถูกกำหนดให้เป็น **"เครื่องสำรองหลัก (Official Standby Server / Cold Backup PC)"** ของร้าน ส.บริการ ท่าข้าม:
1. **การซิงค์ชุดสำรองข้อมูลอัตโนมัติ:**
   - เครื่อง `ms` มีสคริปต์ `c:\pos_desktop\scripts\sync_backup_to_ms.ps1` ทำการดึงฐานข้อมูลล่าสุด (`sorborikan_latest.sql.gz`) จาก LXC 100 มาเก็บสำรองไว้ที่ `c:\pos_desktop\backup_standby\`
2. **การสลับเป็นเซิร์ฟเวอร์สำรองชั่วคราว (Failover Operation):**
   - หากเซิร์ฟเวอร์หลัก Mini PC (Proxmox `192.168.1.200`) มีเหตุขัดข้อง ฮาร์ดแวร์ดับ หรือต้องซ่อมบำรุง
   - เครื่อง **`ms`** สามารถเปิดแอป POS Desktop รันฐานข้อมูล Local หรือรัน Backend API จำลอง เพื่อให้แคชเชียร์และหน้าร้านเปิดบิลขายของต่อได้ทันทีโดยไม่ต้องรอนาน
3. **คำสั่งซิงค์จุดเซฟล่าสุดลงเครื่อง `ms`:**
   ```powershell
   # รันบนเครื่อง ms
   powershell -ExecutionPolicy Bypass -File "c:\pos_desktop\scripts\sync_backup_to_ms.ps1"
   ```

---

## 📋 4. สรุปตารางคำสั่งด่วนฉุกเฉิน (Emergency Command Cheat Sheet)

| วิกฤต / ปัญหาที่พบ | คำสั่งกู้คืนฉุกเฉิน (1-Line Command) |
| :--- | :--- |
| **MySQL พัง / ข้อมูลผิด** | `ssh root@192.168.1.201 "/opt/scripts/restore_mysql.sh"` |
| **สั่ง Backup MySQL ทันที** | `ssh root@192.168.1.201 "/opt/scripts/backup_mysql.sh"` |
| **ดึงจุดเซฟเข้าเครื่องสำรอง ms** | `powershell -File "c:\pos_desktop\scripts\sync_backup_to_ms.ps1"` |
| **Backend API ค้าง** | `ssh root@192.168.1.202 "systemctl restart pos-backend.service"` |
| **Cloudflare Tunnel หลุด** | `ssh root@192.168.1.203 "systemctl restart cloudflared"` |
| **AI น้องเจนนี่ค้าง** | `ssh root@192.168.1.204 "systemctl restart smartpos-telegram-ai.service"` |
| **ดูสถานะตู้เซิร์ฟเวอร์ทั้งหมด** | `ssh root@192.168.1.200 "pct list"` |
| **ดูสถานะไฟดับ / แบตเตอรี่ UPS** | `ssh root@192.168.1.200 "apcaccess status"` |

---

## 🔒 5. กฎเหล็กประจำทีม (Core Safety Rule)
> [!IMPORTANT]
> 1. ทุกครั้งก่อนแก้ไขหรือ Deploy โค้ดบนเซิร์ฟเวอร์ ต้องสร้างจุดเซฟไฟล์เดิม (`.bak` หรือ `git commit / tag`) เสมอ
> 2. ห้ามทดสอบคำสั่ง `DROP`, `TRUNCATE`, หรือแก้ schema บนเครื่อง Production โดยตรงเด็ดขาด