with open("/opt/smartpos_ai/morning_weather_alert.py", "r", encoding="utf-8") as f:
    content = f.read()

old_line = '96: ("⛈️ พายุฝนฟ้าคะนองและมีลูกเห็บตกเล็กน้อย", "⚠️ จอดรถในที่ร่มปลอดภัยค่ะ"),'
new_line = '96: ("⛈️ พายุฝนฟ้าคะนอง ลมกระโชกแรง (ฝนตกหนักบางแห่ง)", "⚠️ จอดรถในที่ร่มและคลุมผ้าใบให้แน่นหนา 100% ค่ะ"),'

if old_line in content:
    content = content.replace(old_line, new_line)
    with open("/opt/smartpos_ai/morning_weather_alert.py", "w", encoding="utf-8") as f:
        f.write(content)
    print("Updated morning_weather_alert.py successfully")
else:
    print("Old line not found")

