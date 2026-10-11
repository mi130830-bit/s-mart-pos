import re
import json
from datetime import datetime, timedelta
from ai_engine.prompts import choose_persona
from sql_engine.heuristic_sql import VEHICLE_NAME_MAP, ROLE_NAME_MAP


def format_customer_profile(user_question, sql_data, first, is_eric):
    if first.get('query_type') == 'CUSTOMER_PROFILE':
        cards = []
        for idx, c in enumerate(sql_data, 1):
            f_name = c.get('firstName') or ''
            l_name = c.get('lastName') or ''
            full_name = f"{f_name} {l_name}".strip()
            phone = c.get('phone') or '-'
            member_code = c.get('memberCode') or '-'
            addr = c.get('address') or '-'
            debt = float(c.get('currentDebt') or 0)
            spend = float(c.get('totalSpending') or 0)
            points = int(float(c.get('currentPoints') or 0))
            credit = float(c.get('creditLimit') or 0)
            notes = c.get('notes') or ''

            debt_str = f"<b>฿{debt:,.2f}</b> ⚠️" if debt > 0 else "฿0.00 (ไม่มีหนี้ค้างชำระ ✅)"

            card = (
                f"<b>{idx}. 👤 คุณ {full_name}</b>\n"
                f"   ├ 💳 <b>รหัสสมาชิก:</b> <code>{member_code}</code>\n"
                f"   ├ 📱 <b>เบอร์โทร:</b> <code>{phone}</code>\n"
                f"   ├ 🏠 <b>ที่อยู่/สถานที่:</b> {addr}\n"
                f"   ├ 💰 <b>ยอดซื้อสะสม:</b> ฿{spend:,.2f}\n"
                f"   ├ 🎁 <b>แต้มสะสม:</b> <b>{points:,}</b> แต้ม\n"
                f"   ├ 📑 <b>ยอดหนี้คงค้าง:</b> {debt_str}\n"
                f"   └ 💳 <b>วงเงินเครดิต:</b> ฿{credit:,.2f}"
            )
            if notes:
                card += f"\n   └ 📝 <i>หมายเหตุ: {notes}</i>"
            cards.append(card)

        count_text = f"พบข้อมูลลูกค้าทั้งหมด <b>{len(sql_data)} รายการ</b>" if len(sql_data) > 1 else "พบข้อมูลลูกค้าตรง 1 รายการ"
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานข้อมูลลูกค้าและสถานะลูกหนี้การค้าครับคุณมิติ</b> 👤📋\n\n"
                f"• 🔍 {count_text}:\n\n"
                + "\n\n".join(cards) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ผมตรวจสอบประวัติการซื้อ หรือยอดหนี้ค้างชำระอย่างละเอียด สั่งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>เจนนี่ค้นหาข้อมูลลูกค้าในระบบให้แล้วค่ะพี่ติ!</b> 👤📋✨\n\n"
            f"• 🔍 {count_text}:\n\n"
            + "\n\n".join(cards) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>พี่ติต้องการดูประวัติการซื้อย้อนหลัง หรือดูรายการบิลค้างชำระของลูกค้ารายนี้ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_weekly_attendance(user_question, sql_data, first, is_eric):
    if first.get('query_type') == 'WEEKLY_ATTENDANCE':
        perfect_list = []
        other_list = []
        for it in sql_data:
            name = it.get('display_name', '')
            days = int(it.get('days_worked') or 0)
            leave = float(it.get('total_leave_days') or 0)
            
            if days >= 6 and leave == 0:
                perfect_list.append(f"• 🌟 <b>{name}</b> (มาครบ 6 วันเต็ม)")
            elif days > 0 or leave > 0:
                leave_str = f", ลา {leave:g} วัน" if leave > 0 else ""
                other_list.append(f"• <b>{name}</b> (มา {days} วัน{leave_str})")
            else:
                other_list.append(f"• <b>{name}</b> (ยังไม่มีข้อมูลลงเวลา)")
        
        text_out = "👩‍💼 <b>เจนนี่สรุปสถิติการมาทำงานและวันลาประจำสัปดาห์นี้ให้แล้วค่ะพี่ติ!</b> 📅✨\n\n"
        text_out += "<i>(สัปดาห์นี้ วันจันทร์ - วันเสาร์ ทางร้านเปิดทำการ 6 วันค่ะ)</i>\n\n"
        
        if perfect_list:
            text_out += f"🏆 <b>พนักงานที่มาครบ 6 วันเต็ม และไม่ลาเลย ({len(perfect_list)} คน):</b>\n" + "\n".join(perfect_list) + "\n\n"
        else:
            text_out += "🏆 <i>ไม่มีพนักงานที่มาครบ 6 วันเต็มในสัปดาห์นี้ค่ะ</i>\n\n"
            
        if other_list:
            text_out += "📋 <b>สถานะพนักงานท่านอื่น ๆ:</b>\n" + "\n".join(other_list) + "\n\n"
            
        text_out += "━━━━━━━━━━━━━━━━━━━━\n💡 <i>ระบบบันทึกเวลาดึงข้อมูลจริงจากตาราง attendance_log และ leave_request ของ S-Link ค่ะ</i>"
        return text_out



def format_product_delivery(user_question, sql_data, first, is_eric):
    if 'delivery_trips_count' in first and 'productName' in first:
        lines = []
        for idx, it in enumerate(sql_data, 1):
            name = it.get('productName', '')
            trips = int(it.get('delivery_trips_count') or 0)
            qty = float(it.get('total_delivered_qty') or 0)
            amt = float(it.get('total_delivered_sales') or 0)
            lines.append(f"<b>{idx}. 📦 {name}</b>\n   └ 🚚 วิ่งส่ง <b>{trips:,} รอบ</b> (รวม <b>{qty:,.0f} หน่วย</b> | ยอดขาย ฿{amt:,.2f})")
            
        top_p = sql_data[0].get('productName', '')
        return (
            f"👩‍💼 <b>สรุปอันดับสินค้าที่ลูกค้าสั่งให้ไปส่งมากที่สุดค่ะพี่ติ!</b> 🚛📦✨\n\n"
            f"🥇 <b>สินค้าที่วิ่งส่งบ่อยที่สุดอันดับ 1 คือ:</b> <b>{top_p}</b>\n\n"
            f"<b>📊 10 อันดับสินค้าที่มีการจัดส่งสูงสุดในระบบร้านเรา:</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>สินค้ากลุ่มนี้เป็นสินค้าโครงสร้างหนักที่ลูกค้ามักสั่งพร้อมบริการรถดั้มและรถเครนส่งถึงหน้างานค่ะ พี่ติต้องการดูยอดแยกตามชนิดรถหรือคนขับ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_delivery_total(user_question, sql_data, first, is_eric):
    if 'total_trips' in first and 'total_delivered_sales' in first and 'vehiclePlate' not in first:
        trips = int(first.get('total_trips') or 0)
        km = float(first.get('total_distance_km') or 0)
        fuel = float(first.get('total_fuel_cost') or 0)
        sales = float(first.get('total_delivered_sales') or 0)
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        return (
            f"👩‍💼 <b>สรุปภาพรวมรอบวิ่งส่งของ ({period}) ค่ะพี่ติ!</b> 🚚📦✨\n\n"
            f"• 🛣️ <b>จำนวนเที่ยววิ่งส่งของสำเร็จ:</b> <b>{trips:,} รอบ</b>\n"
            f"• 📏 <b>ระยะทางวิ่งส่งรวม:</b> <b>{km:,.1f} กิโลเมตร</b>\n"
            f"• ⛽ <b>ต้นทุนค่าน้ำมันโดยประมาณ:</b> <b>฿{fuel:,.2f}</b>\n"
            f"• 💵 <b>มูลค่าสินค้าที่จัดส่งรวม:</b> <b>฿{sales:,.2f}</b>\n\n"
            f"💡 <i>พี่ติต้องการดูสถิติแยกรายคัน หรือดูผลงานรายคนขับ แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_leave(user_question, sql_data, first, is_eric):
    if 'leave_count' in first and 'total_leave_days' in first:
        emp_leaves = {}
        for row in sql_data:
            name = row.get('display_name', '')
            l_type = row.get('leave_type', '')
            cnt = int(row.get('leave_count') or 0)
            days = float(row.get('total_leave_days') or 0)
            type_th = "ลากิจ" if l_type == "PERSONAL" else ("ลาป่วย" if l_type == "SICK" else "ลาพักร้อน")
            if name not in emp_leaves:
                emp_leaves[name] = {"total_days": 0.0, "details": []}
            emp_leaves[name]["total_days"] += days
            emp_leaves[name]["details"].append(f"{type_th} {cnt} ครั้ง ({days:.1f} วัน)")
            
        sorted_emps = sorted(emp_leaves.items(), key=lambda x: x[1]["total_days"], reverse=True)
        top_name = sorted_emps[0][0] if sorted_emps else ""
        top_days = sorted_emps[0][1]["total_days"] if sorted_emps else 0
        
        lines = []
        for idx, (name, d) in enumerate(sorted_emps, 1):
            detail_str = ", ".join(d["details"])
            summary_item = f"<b>{idx}. 👤 พี่{name}</b>: ลารวม <b>{d['total_days']:.1f} วัน</b>\n   └ <i>{detail_str}</i>"
            lines.append(summary_item)
            
        return (
            f"👩‍💼 <b>สรุปสถิติการลาของพนักงานประจำร้าน ส.บริการ ท่าข้าม ค่ะพี่ติ!</b> 📋🏖️\n\n"
            f"🥇 <b>พนักงานที่ลามากที่สุดคือ:</b> <b>พี่{top_name}</b> (รวม <b>{top_days:.1f} วัน</b>)\n\n"
            f"<b>📊 อันดับประวัติการลาของทุกคนในร้าน:</b>\n"
            + "\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูรายการลารายละเอียด หรือเช็กวันเข้างานบอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_wages(user_question, sql_data, first, is_eric):
    if 'daily_wage' in first and 'base_salary' in first and 'role_type' in first and 'display_name' in first:
        lines = []
        for emp in sql_data:
            name = emp.get('display_name', '')
            role = emp.get('role_type', '')
            w_type = emp.get('wage_type', '')
            d_wage = float(emp.get('daily_wage') or 0)
            b_sal = float(emp.get('base_salary') or 0)
            trip = float(emp.get('trip_rate') or 0)
            
            if name in ['ติ', 'กิ๊ก'] and d_wage == 0 and b_sal == 0:
                rate_str = "ผู้บริหาร / เจ้าของร้าน" if name == 'ติ' else "เงินเดือนประจำ (ฝ่ายบุคคล)"
            elif w_type == 'DAILY':
                rate_str = f"<b>฿{d_wage:,.2f}</b> / วัน"
            else:
                rate_str = f"<b>฿{b_sal:,.2f}</b> / เดือน"
                
            trip_str = f" <i>(ค่าเที่ยววิ่ง +฿{trip:,.2f}/รอบ)</i>" if trip > 0 else ""
            lines.append(f"• 👤 <b>พี่{name}</b> ({role}): {rate_str}{trip_str}")
            
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานโครงสร้างอัตราค่าจ้างพนักงานประจำร้านครับคุณมิติ</b> 💵💼\n\n"
                + "\n".join(lines) +
                f"\n\n💡 <i>'ตัวเลขไม่เคยโกหก' หากต้องการให้สรุปงบเงินเดือนรอบล่าสุด หรือรายการหักเบิกล่วงหน้า แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปอัตราค่าจ้างพนักงานประจำร้าน ส.บริการ ท่าข้าม ค่ะพี่ติ!</b> 💵💼\n\n"
            + "\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูยอดจ่ายเงินเดือนรอบล่าสุด หรือรายการหักเงินเบิกล่วงหน้า แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_employees(user_question, sql_data, first, is_eric):
    if 'display_name' in first and 'role_type' in first and 'daily_wage' in first:
        roles_grouped = {}
        for emp in sql_data:
            role = emp.get('role_type', 'OTHER')
            name = emp.get('display_name', '')
            role_label = ROLE_NAME_MAP.get(role, f"📌 แผนก {role}")
            if role_label not in roles_grouped:
                roles_grouped[role_label] = []
            roles_grouped[role_label].append(name)
            
        group_lines = []
        for r_label, names in roles_grouped.items():
            names_str = ", ".join([f"<b>{n}</b>" for n in names])
            group_lines.append(f"• {r_label} ({len(names)} คน):\n  ➔ {names_str}")
            
        return (
            f"👩‍💼 <b>สรุปรายชื่อพนักงานประจำร้าน ส.บริการ ท่าข้าม ค่ะพี่ติ!</b> 👥✨\n\n"
            f"ปัจจุบันร้านเรามีพนักงานปฏิบัติงานอยู่ทั้งหมด <b>{len(sql_data)} คน</b> ดังนี้ค่ะ:\n\n"
            + "\n\n".join(group_lines) +
            f"\n\n💡 <i>พี่ติต้องการดูเวลาเข้างานวันนี้ หรือตรวจสอบการเบิกเงินล่วงหน้า แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_vehicles(user_question, sql_data, first, is_eric):
    if 'vehiclePlate' in first and 'total_trips' in first:
        period_label = first.get('period_label', 'ช่วงเวลาที่เลือก')
        top_plate = sql_data[0].get('vehiclePlate', '')
        top_vname = VEHICLE_NAME_MAP.get(top_plate, top_plate)
        top_trips = int(sql_data[0].get('total_trips') or 0)
        
        lines = []
        total_all_trips = 0
        total_all_fuel = 0.0
        total_all_km = 0.0
        for idx, v in enumerate(sql_data, 1):
            plate = v.get('vehiclePlate', '').strip()
            trips = int(v.get('total_trips') or 0)
            amt = float(v.get('total_delivered_amount') or 0)
            km = float(v.get('total_distance_km') or 0)
            fuel = float(v.get('total_fuel_cost') or 0)
            total_all_trips += trips
            total_all_fuel += fuel
            total_all_km += km
            if not plate:
                continue
            v_name = VEHICLE_NAME_MAP.get(plate, plate)
            fuel_str = f" | ค่าน้ำมัน ~฿{fuel:,.2f}" if fuel > 0 else ""
            lines.append(f"<b>{idx}. 🚚 {v_name}:</b> วิ่ง <b>{trips:,} เที่ยว</b> ({km:.1f} กม.{fuel_str})")
            
        return (
            f"👩‍💼 <b>สรุปสถิติการใช้งานรถส่งของ ({period_label}) ค่ะพี่ติ!</b> 🚛💨\n\n"
            f"🏆 <b>รถที่วิ่งส่งของบ่อยที่สุดคือ:</b> <b>{top_vname}</b> (วิ่ง <b>{top_trips:,} เที่ยว</b>)\n\n"
            f"<b>📊 อันดับเที่ยววิ่งของรถแต่ละคัน:</b>\n"
            + "\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"⛽ <b>รวมระยะทางวิ่งส่ง: {total_all_km:.1f} กม. (ต้นทุนค่าน้ำมันรวม ~฿{total_all_fuel:,.2f})</b>\n\n"
            f"💡 <i>พี่ติต้องการดูสถิติคนขับ หรือคิวงานส่งของวันนี้ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_drivers(user_question, sql_data, first, is_eric):
    if 'driverName' in first and 'jobs_completed' in first:
        lines = []
        for idx, d in enumerate(sql_data[:4], 1):
            d_name = d.get('driverName', '').strip()
            jobs = int(d.get('jobs_completed') or 0)
            amt = float(d.get('total_delivered_amount') or 0)
            if not d_name:
                continue
            lines.append(f"{idx}. 👤 <b>พี่{d_name}</b>: วิ่งส่งสำเร็จ <b>{jobs:,} เที่ยว</b> (ยอดรวม ฿{amt:,.2f})")
            
        top_driver = sql_data[0].get('driverName', 'เอ็ม')
        return (
            f"👩‍💼 <b>สรุปผลงานคนขับรถส่งของประจำร้านเราค่ะพี่ติ!</b> 👷‍♂️📦\n\n"
            + "\n".join(lines) +
            f"\n\n🥇 <b>คนขับที่ออกวิ่งส่งของมากที่สุดคือ:</b> <b>พี่{top_driver}</b> ค่ะ!\n"
            f"💡 <i>พี่ติต้องการดูคิวงานส่งของวันนี้ หรือดูประวัติเที่ยววิ่งบอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

