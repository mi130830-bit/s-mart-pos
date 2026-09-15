#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
=============================================================================
tax_social_security_alert.py - ระบบแจ้งเตือนภาษี ภ.พ.30 & ประกันสังคม สปส.1-10
โดย "น้องเจนนี่" เลขา AI ประจำร้าน ส.บริการ ท่าข้าม
=============================================================================
กำหนดการทำงาน:
  - ทำงานอัตโนมัติผ่าน Crontab ทุกวันที่ 13 และ 20 ของทุกเดือน เวลา 10:00 น.
    * วันที่ 13: รอบเตือนล่วงหน้า สรุปยอดเงินและเตรียมตัว
    * วันที่ 20: รอบเตือนด่วนโค้งสุดท้าย ป้องกันค่าปรับและเงินเพิ่ม (e-Filing ภ.พ.30 หมดเขต 23, สปส. หมดเขต 25-29)
  - สรุปตัวเลขรอบเดือนก่อนหน้า (วันที่ 1 ถึง สิ้นเดือน)
    1. ประกันสังคม (สปส. 1-10): พนักงาน ม.33, ฐานค่าจ้าง, ยอดเงินสมทบนำส่ง
    2. ภาษีมูลค่าเพิ่ม (ภ.พ. 30): ยอดขายรวม, ภาษีขาย 7%, ยอดซื้อรวม, ภาษีซื้อ, ภาษีสุทธิ
  - ส่งแจ้งเตือนเข้า Telegram ไปยังผู้บริหาร (พี่ติ)
=============================================================================
"""

import os
import sys
import json
import logging
import argparse
import calendar
from datetime import datetime, date
import pymysql
import telebot

# Logging configuration
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s [%(levelname)s] %(message)s',
    handlers=[
        logging.StreamHandler(sys.stdout)
    ]
)
logger = logging.getLogger("TaxAlert")

# Telegram Bot configuration
BOT_TOKEN = "8726567035:AAFuCzKNp0fUkuidpGVaW-kAlXNrPFG8uRQ"
DEFAULT_TARGET_CHATS = ["5637538985"]
SUBSCRIBERS_FILE = "/opt/smartpos_ai/subscribers.json"

# MySQL Configuration (LXC 100)
DB_CONFIG = {
    'host': '192.168.1.201',
    'user': 'admin',
    'password': '1234',
    'database': 'sorborikan',
    'charset': 'utf8mb4',
    'cursorclass': pymysql.cursors.DictCursor,
    'connect_timeout': 5
}

# Thai month names
THAI_MONTHS = [
    "", "มกราคม", "กุมภาพันธ์", "มีนาคม", "เมษายน", "พฤษภาคม", "มิถุนายน",
    "กรกฎาคม", "สิงหาคม", "กันยายน", "ตุลาคม", "พฤศจิกายน", "ธันวาคม"
]

def get_thai_year(year: int) -> int:
    return year + 543

def calculate_fractional_days(clock_in, clock_out, temp_out, back_to_work,
                              temp_out_2, back_to_work_2, temp_out_3, back_to_work_3,
                              role_type, is_final_day=False):
    """
    คำนวณสัดส่วนวันทำงานจริง (0.0 - 1.0) ตรงตามมาตรฐาน AttendanceCalculationService ใน Flutter POS
    """
    if not clock_in:
        return 0.0
    if is_final_day:
        return 1.0

    shift_hour = 7
    shift_minute = 30 if (role_type or '').upper() == 'DRIVER' else 0
    shift_start = datetime(clock_in.year, clock_in.month, clock_in.day, shift_hour, shift_minute)

    actual_in = clock_in
    if actual_in < shift_start:
        actual_in = shift_start

    standard_out = datetime(actual_in.year, actual_in.month, actual_in.day, 17, 0)
    if not clock_out:
        actual_out = standard_out
    else:
        actual_out = clock_out
        if (actual_out.hour == 16 and actual_out.minute >= 45) or actual_out.hour >= 17:
            actual_out = standard_out

    # 1. มาสาย
    late_minutes = 0
    if actual_in > shift_start:
        late_minutes = int((actual_in - shift_start).total_seconds() / 60)

    # 2. ออกก่อนเวลา
    early_minutes = 0
    if actual_out < standard_out:
        early_minutes = int((standard_out - actual_out).total_seconds() / 60)

    # 3. ออกชั่วคราวระหว่างวัน
    temp_out_minutes = 0
    pairs = [
        (temp_out, back_to_work),
        (temp_out_2, back_to_work_2),
        (temp_out_3, back_to_work_3)
    ]
    for tout, tback in pairs:
        if tout:
            o_time = tout
            b_time = tback if tback else actual_out
            if b_time > actual_out:
                b_time = actual_out
            if o_time < actual_in:
                o_time = actual_in
            if o_time < b_time:
                temp_out_minutes += int((b_time - o_time).total_seconds() / 60)

    total_shortfall = late_minutes + early_minutes + temp_out_minutes
    deduction_hours = total_shortfall // 60
    remainder = total_shortfall % 60
    if remainder > 10:
        deduction_hours += 1

    work_hours = max(0, min(10, 10 - deduction_hours))
    return work_hours / 10.0

def fetch_social_security_summary(conn, target_year: int, target_month: int):
    """
    คำนวณสรุปเงินเดือนและเงินสมทบประกันสังคม ประจำเดือน target_year-target_month
    """
    last_day = calendar.monthrange(target_year, target_month)[1]
    start_date = f"{target_year:04d}-{target_month:02d}-01"
    end_date = f"{target_year:04d}-{target_month:02d}-{last_day:02d}"

    with conn.cursor() as cur:
        # ดึงวันหยุดพิเศษประจำเดือน
        cur.execute("SELECT date FROM special_holiday WHERE date BETWEEN %s AND %s", (start_date, end_date))
        holidays = {str(r['date']) for r in cur.fetchall()}

        # ดึงรายชื่อพนักงานที่เปิดใช้งาน
        cur.execute("""
            SELECT id, employee_code, display_name, role_type, wage_type, daily_wage, base_salary,
                   is_social_security
            FROM employee_profile
            WHERE is_active = 1
            ORDER BY id ASC
        """)
        employees = cur.fetchall()

        total_gross_wage = 0.0
        total_ss_employee = 0.0
        total_ss_employer = 0.0
        ss_employee_count = 0
        details = []

        for emp in employees:
            emp_id = emp['id']
            role_type = emp['role_type'] or 'REQUESTER'
            is_ss = bool(emp.get('is_social_security', 1))

            # ประวัติการเข้างาน
            cur.execute("""
                SELECT date, clock_in, clock_out, status,
                       temp_out, back_to_work, temp_out_2, back_to_work_2, temp_out_3, back_to_work_3
                FROM attendance_log
                WHERE employee_id = %s AND date BETWEEN %s AND %s AND clock_in IS NOT NULL
            """, (emp_id, start_date, end_date))
            logs = cur.fetchall()

            work_days = 0.0
            for l in logs:
                dt_str = str(l['date'])
                if dt_str in holidays:
                    continue
                if l['status'] == 'ABSENT':
                    continue
                is_final = (l['date'].day == last_day) if hasattr(l['date'], 'day') else False
                work_days += calculate_fractional_days(
                    l['clock_in'], l['clock_out'],
                    l['temp_out'], l['back_to_work'],
                    l['temp_out_2'], l['back_to_work_2'],
                    l['temp_out_3'], l['back_to_work_3'],
                    role_type, is_final_day=is_final
                )

            # วันลาที่อนุมัติ
            cur.execute("""
                SELECT SUM(total_days) as leave_days
                FROM leave_request
                WHERE employee_id = %s AND status = 'APPROVED'
                  AND start_date <= %s AND end_date >= %s
            """, (emp_id, end_date, start_date))
            lrow = cur.fetchone()
            leave_days = float(lrow['leave_days'] or 0.0)

            # คำนวณค่าจ้างรวม
            daily_wage = float(emp['daily_wage'] or 0.0)
            base_salary = float(emp['base_salary'] or 0.0)
            if emp['wage_type'] == 'DAILY':
                gross_wage = (work_days + leave_days) * daily_wage
            else:
                gross_wage = base_salary

            # คิดประกันสังคม 5% เพดาน 15,000 บ. (สูงสุด 750 บ.)
            emp_ss = 0.0
            if is_ss and gross_wage > 0:
                capped = min(gross_wage, 15000.0)
                emp_ss = min(750.0, round(capped * 0.05))
                ss_employee_count += 1
                total_ss_employee += emp_ss
                total_ss_employer += emp_ss

            total_gross_wage += gross_wage

            details.append({
                'name': emp['display_name'],
                'gross_wage': gross_wage,
                'is_ss': is_ss,
                'emp_ss': emp_ss
            })

        total_ss_remit = total_ss_employee + total_ss_employer

        return {
            'employee_count': ss_employee_count,
            'total_gross_wage': total_gross_wage,
            'total_ss_employee': total_ss_employee,
            'total_ss_employer': total_ss_employer,
            'total_ss_remit': total_ss_remit,
            'details': details
        }

def fetch_vat_summary(conn, target_year: int, target_month: int):
    """
    คำนวณสรุปภาษีมูลค่าเพิ่ม (ภ.พ. 30) ประจำเดือน target_year-target_month
    """
    last_day = calendar.monthrange(target_year, target_month)[1]
    start_dt = f"{target_year:04d}-{target_month:02d}-01 00:00:00"
    end_dt = f"{target_year:04d}-{target_month:02d}-{last_day:02d} 23:59:59"

    with conn.cursor() as cur:
        # 1. ภาษีขาย (Output VAT) จากบิลขาย
        cur.execute("""
            SELECT 
                COUNT(id) as total_bills,
                COALESCE(SUM(grandTotal), 0) as total_sales
            FROM `order`
            WHERE createdAt BETWEEN %s AND %s
              AND status IN ('COMPLETED', 'UNPAID')
        """, (start_dt, end_dt))
        sales_row = cur.fetchone()
        total_sales = float(sales_row['total_sales'] or 0.0)
        total_bills = sales_row['total_bills'] or 0

        # ราคาขายรวมภาษี 7% -> ถอด VAT
        net_sales = total_sales * 100.0 / 107.0
        output_vat = total_sales - net_sales

        # 2. ภาษีซื้อ (Input VAT) จากใบสั่งซื้อรับเข้า
        cur.execute("""
            SELECT 
                vatType,
                COUNT(id) as count,
                COALESCE(SUM(totalAmount), 0) as total_amount
            FROM purchase_order
            WHERE createdAt BETWEEN %s AND %s
              AND status IN ('RECEIVED', 'COMPLETED')
            GROUP BY vatType
        """, (start_dt, end_dt))
        po_rows = cur.fetchall()

        total_purchases = 0.0
        input_vat = 0.0
        po_count = 0

        for r in po_rows:
            vt = r['vatType']
            amt = float(r['total_amount'] or 0.0)
            cnt = r['count'] or 0
            total_purchases += amt
            po_count += cnt

            if vt == 0:  # VAT Included (รวมภาษี)
                input_vat += amt * 7.0 / 107.0
            elif vt == 1:  # VAT Excluded (แยกภาษี)
                input_vat += amt * 0.07

        net_tax_payable = output_vat - input_vat

        return {
            'total_sales': total_sales,
            'net_sales': net_sales,
            'output_vat': output_vat,
            'total_bills': total_bills,
            'total_purchases': total_purchases,
            'input_vat': input_vat,
            'po_count': po_count,
            'net_tax_payable': net_tax_payable
        }

def build_alert_message(target_year: int, target_month: int,
                        filing_year: int, filing_month: int,
                        ss_data: dict, vat_data: dict,
                        alert_day: int = None) -> str:
    """
    จัดรูปแบบข้อความแจ้งเตือนน้องเจนนี่ สำหรับส่งผ่าน Telegram
    รองรับทั้งรอบปกติ (วันที่ 13) และรอบเตือนด่วนโค้งสุดท้าย (วันที่ 20+)
    """
    target_month_name = THAI_MONTHS[target_month]
    target_year_thai = get_thai_year(target_year)
    filing_month_name = THAI_MONTHS[filing_month]

    # กำหนดวันครบกำหนดชำระ
    # ประกันสังคม: ยื่นกระดาษ 15 / e-Payment 25-29
    # ภ.พ.30: ยื่นกระดาษ 15 / e-Filing 23
    ss_paper_due = f"15 {filing_month_name}"
    ss_online_due = f"25-29 {filing_month_name}"
    vat_paper_due = f"15 {filing_month_name}"
    vat_online_due = f"23 {filing_month_name}"

    is_urgent = (alert_day is not None and alert_day >= 20)

    if is_urgent:
        msg = f"🚨 <b>[แจ้งเตือนด่วนโค้งสุดท้าย!] นัดหมายยื่น ภ.พ.30 & ประกันสังคม</b> ⚠️🔥\n\n"
        msg += f"🗓️ <i>วันนี้วันที่ <b>{alert_day} {filing_month_name}</b> แล้วนะคะ! ใกล้สิ้นสุดกำหนดยื่นภาษีและประกันสังคมของเดือน <b>{target_month_name} {target_year_thai}</b> แล้วค่ะ</i>\n"
        msg += f"⚠️ <b>หากยื่นชำระล่าช้ากว่ากำหนด จะมีโทษเบี้ยปรับและเงินเพิ่มตามกฎหมายนะคะ!</b>\n"
        msg += "━━━━━━━━━━━━━━━━━━━━\n\n"

        # รอบด่วน (วันที่ 20+) นำ ภ.พ. 30 ขึ้นก่อน เพราะหมดเขตเร็วกว่า (วันที่ 23)
        # ส่วนที่ 1: ภาษีมูลค่าเพิ่ม ภ.พ. 30
        total_sales = vat_data['total_sales']
        output_vat = vat_data['output_vat']
        total_purchases = vat_data['total_purchases']
        input_vat = vat_data['input_vat']
        net_vat = vat_data['net_tax_payable']

        msg += "1. 📑 <b>ภาษีมูลค่าเพิ่ม (ภ.พ. 30):</b>\n"
        msg += f"   • <b>ยอดภาษีขาย (7%):</b> <code>฿{output_vat:,.2f}</code> บาท (ยอดขายรวม ฿{total_sales:,.2f})\n"
        msg += f"   • <b>ภาษีซื้อ (7%):</b> <code>฿{input_vat:,.2f}</code> บาท (ยอดซื้อรวม ฿{total_purchases:,.2f})\n"

        if net_vat >= 0:
            msg += f"   • 🔴 <b>ภาษีสุทธิที่ต้องชำระ:</b> <b><u>฿{net_vat:,.2f}</u></b> บาท\n"
        else:
            msg += f"   • 🟢 <b>ภาษีสุทธิที่ขอคืน (เครดิตยกไป):</b> <b><u>฿{abs(net_vat):,.2f}</u></b> บาท\n"

        days_left_vat = 23 - alert_day if alert_day <= 23 else 0
        days_str = f"เหลือเวลาอีกเพียง {days_left_vat} วันเท่านั้น!" if days_left_vat > 0 else "วันนี้วันสุดท้ายหรือเลยกำหนดแล้ว!"
        msg += f"   • ⚠️ <b>สถานะกำหนดยื่น:</b>\n"
        msg += f"     └ แบบกระดาษ ({vat_paper_due}): ❌ <i>เลยกำหนดแล้ว</i>\n"
        msg += f"     └ <b>e-Filing ออนไลน์ (ไม่เกิน {vat_online_due}):</b> 🔥 <b>{days_str}</b>\n"
        msg += f"     ❗ <i>(หากพ้นกำหนด จะมีโทษปรับแบบ 300-500 บาท + เงินเพิ่ม 1.5% ต่อเดือน + เบี้ยปรับ)</i>\n\n"

        # ส่วนที่ 2: ประกันสังคม สปส. 1-10
        total_ss_remit = ss_data['total_ss_remit']
        emp_ss = ss_data['total_ss_employee']
        empr_ss = ss_data['total_ss_employer']
        emp_cnt = ss_data['employee_count']
        gross_wage = ss_data['total_gross_wage']

        msg += "2. 🛡️ <b>ประกันสังคม (สปส. 1-10):</b>\n"
        msg += f"   • <b>จำนวนคนที่ต้องส่ง (ม.33):</b> <b>{emp_cnt}</b> คน\n"
        msg += f"   • <b>ฐานค่าจ้างรวม:</b> <code>฿{gross_wage:,.2f}</code> บาท\n"
        msg += f"   • <b>ยอดเงินที่ต้องเตรียมจ่าย (ลูกจ้าง + ร้าน):</b> <code>฿{total_ss_remit:,.2f}</code> บาท\n"
        msg += f"     └ <i>หักฝั่งลูกจ้าง:</i> ฿{emp_ss:,.2f} | <i>สมทบฝั่งร้าน:</i> ฿{empr_ss:,.2f}\n"
        msg += f"   • ⚠️ <b>สถานะกำหนดยื่น:</b>\n"
        msg += f"     └ แบบกระดาษ ({ss_paper_due}): ❌ <i>เลยกำหนดแล้ว</i>\n"
        msg += f"     └ <b>e-Payment ออนไลน์ (ไม่เกิน {ss_online_due}):</b> ⏳ <b>ใกล้ครบกำหนดแล้ว!</b>\n"
        msg += f"     ❗ <i>(หากพ้นกำหนด มีเงินเพิ่มตามกฎหมาย 2% ต่อเดือน)</i>\n\n"

        msg += "━━━━━━━━━━━━━━━━━━━━\n"
        msg += "💡 <i>พี่ติอย่าลืมรีบดำเนินการยื่นออนไลน์หรือส่งต่อฝ่ายบัญชีให้เรียบร้อยก่อนวันที่ 23 นี้นะคะ จะได้ไม่เสียค่าปรับโดยไม่จำเป็นค่ะ! ด้วยความห่วงใยจากน้องเจนนี่นะคะ 🥰💼✨</i>"

    else:
        # รอบปกติ (วันที่ 13)
        msg = f"🔔 <b>สวัสดีค่ะพี่ติ น้องเจนนี่มาเตือนนัดหมายการเงินประจำเดือนค่ะ!</b> 💖✨\n\n"
        msg += f"🗓️ <i>วันนี้วันที่ 13 แล้วนะคะ สรุปยอดและเตือนวันครบกำหนดของเดือน <b>{target_month_name} {target_year_thai}</b> ที่เพิ่งผ่านมาค่ะ:</i>\n"
        msg += "━━━━━━━━━━━━━━━━━━━━\n\n"

        # ส่วนที่ 1: ประกันสังคม สปส. 1-10
        total_ss_remit = ss_data['total_ss_remit']
        emp_ss = ss_data['total_ss_employee']
        empr_ss = ss_data['total_ss_employer']
        emp_cnt = ss_data['employee_count']
        gross_wage = ss_data['total_gross_wage']

        msg += "1. 🛡️ <b>ประกันสังคม (สปส. 1-10):</b>\n"
        msg += f"   • <b>จำนวนคนที่ต้องส่ง (ม.33):</b> <b>{emp_cnt}</b> คน\n"
        msg += f"   • <b>ฐานค่าจ้างรวม:</b> <code>฿{gross_wage:,.2f}</code> บาท\n"
        msg += f"   • <b>ยอดเงินที่ต้องเตรียมจ่าย (ลูกจ้าง + ร้าน):</b> <code>฿{total_ss_remit:,.2f}</code> บาท\n"
        msg += f"     └ <i>หักฝั่งลูกจ้าง:</i> ฿{emp_ss:,.2f} | <i>สมทบฝั่งร้าน:</i> ฿{empr_ss:,.2f}\n"
        msg += f"   • ⏰ <b>เตือนวันครบกำหนด:</b> (15 กระดาษ / 25-29 ออนไลน์)\n"
        msg += f"     └ ยื่นแบบกระดาษไม่เกิน <b>{ss_paper_due}</b> | ออนไลน์ (e-Payment) ไม่เกิน <b>{ss_online_due}</b>\n\n"

        # ส่วนที่ 2: ภาษีมูลค่าเพิ่ม ภ.พ. 30
        total_sales = vat_data['total_sales']
        output_vat = vat_data['output_vat']
        total_purchases = vat_data['total_purchases']
        input_vat = vat_data['input_vat']
        net_vat = vat_data['net_tax_payable']

        msg += "2. 📑 <b>ภาษีมูลค่าเพิ่ม (ภ.พ. 30):</b>\n"
        msg += f"   • <b>ยอดภาษีขาย (7%):</b> <code>฿{output_vat:,.2f}</code> บาท (ยอดขายรวม ฿{total_sales:,.2f})\n"
        msg += f"   • <b>ภาษีซื้อ (7%):</b> <code>฿{input_vat:,.2f}</code> บาท (ยอดซื้อรวม ฿{total_purchases:,.2f})\n"

        if net_vat >= 0:
            msg += f"   • 🔴 <b>ภาษีสุทธิที่ต้องชำระ:</b> <b><u>฿{net_vat:,.2f}</u></b> บาท\n"
        else:
            msg += f"   • 🟢 <b>ภาษีสุทธิที่ขอคืน (เครดิตยกไป):</b> <b><u>฿{abs(net_vat):,.2f}</u></b> บาท\n"

        msg += f"   • ⏰ <b>เตือนวันครบกำหนด:</b> (15 กระดาษ / 23 ออนไลน์)\n"
        msg += f"     └ ยื่นแบบกระดาษไม่เกิน <b>{vat_paper_due}</b> | e-Filing ออนไลน์ไม่เกิน <b>{vat_online_due}</b>\n\n"

        msg += "━━━━━━━━━━━━━━━━━━━━\n"
        msg += "💡 <i>พี่ติสามารถเปิดดูรายงาน สปส.1-10 ละเอียดรายคน และกด Copy เลขบัตร ปชช. ได้ที่เมนู <b>'ระบบบุคคล > สรุปประกันสังคม (1-31)'</b> บนระบบ POS Desktop ได้เลยนะคะ</i>\n\n"
        msg += "<i>ขอให้วันนี้เป็นวันที่ยอดขายปังๆ และกิจการรุ่งเรืองนะคะ! 🥰💼✨</i>"

    return msg

def send_alert(target_year: int = None, target_month: int = None, day: int = None, dry_run: bool = False):
    now = datetime.now()
    alert_day = day if day is not None else now.day

    # หากไม่ได้ระบุเดือน ให้คำนวณสำหรับ "เดือนที่เพิ่งผ่านมา"
    if target_year is None or target_month is None:
        if now.month == 1:
            target_year = now.year - 1
            target_month = 12
        else:
            target_year = now.year
            target_month = now.month - 1

    filing_year = now.year
    filing_month = now.month

    logger.info(f"Computing Tax & Social Security summary for {target_year}-{target_month:02d} (Filing month: {filing_month:02d}/{filing_year}, Day: {alert_day})...")

    # เชื่อมต่อฐานข้อมูล
    conn = pymysql.connect(**DB_CONFIG)
    try:
        ss_data = fetch_social_security_summary(conn, target_year, target_month)
        vat_data = fetch_vat_summary(conn, target_year, target_month)
    finally:
        conn.close()

    message = build_alert_message(
        target_year=target_year,
        target_month=target_month,
        filing_year=filing_year,
        filing_month=filing_month,
        ss_data=ss_data,
        vat_data=vat_data,
        alert_day=alert_day
    )

    if dry_run:
        print("\n" + "=" * 50)
        print(f"--- [DRY RUN MESSAGE PREVIEW (Day: {alert_day})] ---")
        print("=" * 50)
        print(message)
        print("=" * 50)
        return

    # รายชื่อ Chat IDs ที่ต้องส่ง
    target_chats = list(DEFAULT_TARGET_CHATS)
    if os.path.exists(SUBSCRIBERS_FILE):
        try:
            with open(SUBSCRIBERS_FILE, 'r', encoding='utf-8') as f:
                subs = json.load(f)
                for s in subs:
                    s_str = str(s).strip()
                    if s_str and s_str not in target_chats:
                        target_chats.append(s_str)
        except Exception as e:
            logger.warning(f"Failed to read subscribers.json: {e}")

    # ส่งข้อความผ่าน Telegram
    bot = telebot.TeleBot(BOT_TOKEN, parse_mode='HTML')
    for cid in target_chats:
        try:
            bot.send_message(cid, message)
            logger.info(f"✅ Successfully sent tax & social security alert to {cid}")
        except Exception as e:
            logger.error(f"❌ Failed to send alert to {cid}: {e}")

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description="น้องเจนนี่ Tax & Social Security Monthly Alert")
    parser.add_argument('--year', type=int, default=None, help="Target Year (CE, e.g. 2026)")
    parser.add_argument('--month', type=int, default=None, help="Target Month (1-12)")
    parser.add_argument('--day', type=int, default=None, help="Alert day (e.g. 13 or 20, default: current day)")
    parser.add_argument('--dry-run', action='store_true', help="Print message without sending Telegram")
    args = parser.parse_args()

    send_alert(target_year=args.year, target_month=args.month, day=args.day, dry_run=args.dry_run)
