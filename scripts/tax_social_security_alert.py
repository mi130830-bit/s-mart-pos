#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
=============================================================================
tax_social_security_alert.py - à¸£à¸°à¸šà¸šà¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸ à¸²à¸©à¸µ à¸ .à¸ž.30 & à¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡ à¸ªà¸›à¸ª.1-10
à¹‚à¸”à¸¢ "à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ" à¹€à¸¥à¸‚à¸² AI à¸›à¸£à¸°à¸ˆà¸³à¸£à¹‰à¸²à¸™ à¸ª.à¸šà¸£à¸´à¸à¸²à¸£ à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡
=============================================================================
à¸à¸³à¸«à¸™à¸”à¸à¸²à¸£à¸—à¸³à¸‡à¸²à¸™:
  - à¸—à¸³à¸‡à¸²à¸™à¸­à¸±à¸•à¹‚à¸™à¸¡à¸±à¸•à¸´à¸œà¹ˆà¸²à¸™ Crontab à¸—à¸¸à¸à¸§à¸±à¸™à¸—à¸µà¹ˆ 13 à¹à¸¥à¸° 20 à¸‚à¸­à¸‡à¸—à¸¸à¸à¹€à¸”à¸·à¸­à¸™ à¹€à¸§à¸¥à¸² 10:00 à¸™.
    * à¸§à¸±à¸™à¸—à¸µà¹ˆ 13: à¸£à¸­à¸šà¹€à¸•à¸·à¸­à¸™à¸¥à¹ˆà¸§à¸‡à¸«à¸™à¹‰à¸² à¸ªà¸£à¸¸à¸›à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™à¹à¸¥à¸°à¹€à¸•à¸£à¸µà¸¢à¸¡à¸•à¸±à¸§
    * à¸§à¸±à¸™à¸—à¸µà¹ˆ 20: à¸£à¸­à¸šà¹€à¸•à¸·à¸­à¸™à¸”à¹ˆà¸§à¸™à¹‚à¸„à¹‰à¸‡à¸ªà¸¸à¸”à¸—à¹‰à¸²à¸¢ à¸›à¹‰à¸­à¸‡à¸à¸±à¸™à¸„à¹ˆà¸²à¸›à¸£à¸±à¸šà¹à¸¥à¸°à¹€à¸‡à¸´à¸™à¹€à¸žà¸´à¹ˆà¸¡ (e-Filing à¸ .à¸ž.30 à¸«à¸¡à¸”à¹€à¸‚à¸• 23, à¸ªà¸›à¸ª. à¸«à¸¡à¸”à¹€à¸‚à¸• 25-29)
  - à¸ªà¸£à¸¸à¸›à¸•à¸±à¸§à¹€à¸¥à¸‚à¸£à¸­à¸šà¹€à¸”à¸·à¸­à¸™à¸à¹ˆà¸­à¸™à¸«à¸™à¹‰à¸² (à¸§à¸±à¸™à¸—à¸µà¹ˆ 1 à¸–à¸¶à¸‡ à¸ªà¸´à¹‰à¸™à¹€à¸”à¸·à¸­à¸™)
    1. à¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡ (à¸ªà¸›à¸ª. 1-10): à¸žà¸™à¸±à¸à¸‡à¸²à¸™ à¸¡.33, à¸à¸²à¸™à¸„à¹ˆà¸²à¸ˆà¹‰à¸²à¸‡, à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™à¸ªà¸¡à¸—à¸šà¸™à¸³à¸ªà¹ˆà¸‡
    2. à¸ à¸²à¸©à¸µà¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¹€à¸žà¸´à¹ˆà¸¡ (à¸ .à¸ž. 30): à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸£à¸§à¸¡, à¸ à¸²à¸©à¸µà¸‚à¸²à¸¢ 7%, à¸¢à¸­à¸”à¸‹à¸·à¹‰à¸­à¸£à¸§à¸¡, à¸ à¸²à¸©à¸µà¸‹à¸·à¹‰à¸­, à¸ à¸²à¸©à¸µà¸ªà¸¸à¸—à¸˜à¸´
  - à¸ªà¹ˆà¸‡à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¹€à¸‚à¹‰à¸² Telegram à¹„à¸›à¸¢à¸±à¸‡à¸œà¸¹à¹‰à¸šà¸£à¸´à¸«à¸²à¸£ (à¸žà¸µà¹ˆà¸•à¸´)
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
    "", "à¸¡à¸à¸£à¸²à¸„à¸¡", "à¸à¸¸à¸¡à¸ à¸²à¸žà¸±à¸™à¸˜à¹Œ", "à¸¡à¸µà¸™à¸²à¸„à¸¡", "à¹€à¸¡à¸©à¸²à¸¢à¸™", "à¸žà¸¤à¸©à¸ à¸²à¸„à¸¡", "à¸¡à¸´à¸–à¸¸à¸™à¸²à¸¢à¸™",
    "à¸à¸£à¸à¸Žà¸²à¸„à¸¡", "à¸ªà¸´à¸‡à¸«à¸²à¸„à¸¡", "à¸à¸±à¸™à¸¢à¸²à¸¢à¸™", "à¸•à¸¸à¸¥à¸²à¸„à¸¡", "à¸žà¸¤à¸¨à¸ˆà¸´à¸à¸²à¸¢à¸™", "à¸˜à¸±à¸™à¸§à¸²à¸„à¸¡"
]

def get_thai_year(year: int) -> int:
    return year + 543

def calculate_fractional_days(clock_in, clock_out, temp_out, back_to_work,
                              temp_out_2, back_to_work_2, temp_out_3, back_to_work_3,
                              role_type, is_final_day=False):
    """
    à¸„à¸³à¸™à¸§à¸“à¸ªà¸±à¸”à¸ªà¹ˆà¸§à¸™à¸§à¸±à¸™à¸—à¸³à¸‡à¸²à¸™à¸ˆà¸£à¸´à¸‡ (0.0 - 1.0) à¸•à¸£à¸‡à¸•à¸²à¸¡à¸¡à¸²à¸•à¸£à¸à¸²à¸™ AttendanceCalculationService à¹ƒà¸™ Flutter POS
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

    # 1. à¸¡à¸²à¸ªà¸²à¸¢
    late_minutes = 0
    if actual_in > shift_start:
        late_minutes = int((actual_in - shift_start).total_seconds() / 60)

    # 2. à¸­à¸­à¸à¸à¹ˆà¸­à¸™à¹€à¸§à¸¥à¸²
    early_minutes = 0
    if actual_out < standard_out:
        early_minutes = int((standard_out - actual_out).total_seconds() / 60)

    # 3. à¸­à¸­à¸à¸Šà¸±à¹ˆà¸§à¸„à¸£à¸²à¸§à¸£à¸°à¸«à¸§à¹ˆà¸²à¸‡à¸§à¸±à¸™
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
    à¸„à¸³à¸™à¸§à¸“à¸ªà¸£à¸¸à¸›à¹€à¸‡à¸´à¸™à¹€à¸”à¸·à¸­à¸™à¹à¸¥à¸°à¹€à¸‡à¸´à¸™à¸ªà¸¡à¸—à¸šà¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡ à¸›à¸£à¸°à¸ˆà¸³à¹€à¸”à¸·à¸­à¸™ target_year-target_month
    """
    last_day = calendar.monthrange(target_year, target_month)[1]
    start_date = f"{target_year:04d}-{target_month:02d}-01"
    end_date = f"{target_year:04d}-{target_month:02d}-{last_day:02d}"

    with conn.cursor() as cur:
        # à¸”à¸¶à¸‡à¸§à¸±à¸™à¸«à¸¢à¸¸à¸”à¸žà¸´à¹€à¸¨à¸©à¸›à¸£à¸°à¸ˆà¸³à¹€à¸”à¸·à¸­à¸™
        cur.execute("SELECT date FROM special_holiday WHERE date BETWEEN %s AND %s", (start_date, end_date))
        holidays = {str(r['date']) for r in cur.fetchall()}

        # à¸”à¸¶à¸‡à¸£à¸²à¸¢à¸Šà¸·à¹ˆà¸­à¸žà¸™à¸±à¸à¸‡à¸²à¸™à¸—à¸µà¹ˆà¹€à¸›à¸´à¸”à¹ƒà¸Šà¹‰à¸‡à¸²à¸™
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

            # à¸›à¸£à¸°à¸§à¸±à¸•à¸´à¸à¸²à¸£à¹€à¸‚à¹‰à¸²à¸‡à¸²à¸™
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

            # à¸§à¸±à¸™à¸¥à¸²à¸—à¸µà¹ˆà¸­à¸™à¸¸à¸¡à¸±à¸•à¸´
            cur.execute("""
                SELECT SUM(total_days) as leave_days
                FROM leave_request
                WHERE employee_id = %s AND status = 'APPROVED'
                  AND start_date <= %s AND end_date >= %s
            """, (emp_id, end_date, start_date))
            lrow = cur.fetchone()
            leave_days = float(lrow['leave_days'] or 0.0)

            # à¸„à¸³à¸™à¸§à¸“à¸„à¹ˆà¸²à¸ˆà¹‰à¸²à¸‡à¸£à¸§à¸¡
            daily_wage = float(emp['daily_wage'] or 0.0)
            base_salary = float(emp['base_salary'] or 0.0)
            if emp['wage_type'] == 'DAILY':
                gross_wage = (work_days + leave_days) * daily_wage
            else:
                gross_wage = base_salary

            # à¸„à¸´à¸”à¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡ 5% à¹€à¸žà¸”à¸²à¸™ 15,000 à¸š. (à¸ªà¸¹à¸‡à¸ªà¸¸à¸” 750 à¸š.)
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
    à¸„à¸³à¸™à¸§à¸“à¸ªà¸£à¸¸à¸›à¸ à¸²à¸©à¸µà¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¹€à¸žà¸´à¹ˆà¸¡ (à¸ .à¸ž. 30) à¸›à¸£à¸°à¸ˆà¸³à¹€à¸”à¸·à¸­à¸™ target_year-target_month
    """
    last_day = calendar.monthrange(target_year, target_month)[1]
    start_dt = f"{target_year:04d}-{target_month:02d}-01 00:00:00"
    end_dt = f"{target_year:04d}-{target_month:02d}-{last_day:02d} 23:59:59"

    with conn.cursor() as cur:
        # 1. à¸ à¸²à¸©à¸µà¸‚à¸²à¸¢ (Output VAT) à¸ˆà¸²à¸à¸šà¸´à¸¥à¸‚à¸²à¸¢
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

        # à¸£à¸²à¸„à¸²à¸‚à¸²à¸¢à¸£à¸§à¸¡à¸ à¸²à¸©à¸µ 7% -> à¸–à¸­à¸” VAT
        net_sales = total_sales * 100.0 / 107.0
        output_vat = total_sales - net_sales

        # 2. à¸ à¸²à¸©à¸µà¸‹à¸·à¹‰à¸­ (Input VAT) à¸ˆà¸²à¸à¹ƒà¸šà¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²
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

            if vt == 0:  # VAT Included (à¸£à¸§à¸¡à¸ à¸²à¸©à¸µ)
                input_vat += amt * 7.0 / 107.0
            elif vt == 1:  # VAT Excluded (à¹à¸¢à¸à¸ à¸²à¸©à¸µ)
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
    à¸ˆà¸±à¸”à¸£à¸¹à¸›à¹à¸šà¸šà¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ à¸ªà¸³à¸«à¸£à¸±à¸šà¸ªà¹ˆà¸‡à¸œà¹ˆà¸²à¸™ Telegram
    à¸£à¸­à¸‡à¸£à¸±à¸šà¸—à¸±à¹‰à¸‡à¸£à¸­à¸šà¸›à¸à¸•à¸´ (à¸§à¸±à¸™à¸—à¸µà¹ˆ 13) à¹à¸¥à¸°à¸£à¸­à¸šà¹€à¸•à¸·à¸­à¸™à¸”à¹ˆà¸§à¸™à¹‚à¸„à¹‰à¸‡à¸ªà¸¸à¸”à¸—à¹‰à¸²à¸¢ (à¸§à¸±à¸™à¸—à¸µà¹ˆ 20+)
    """
    target_month_name = THAI_MONTHS[target_month]
    target_year_thai = get_thai_year(target_year)
    filing_month_name = THAI_MONTHS[filing_month]

    # à¸à¸³à¸«à¸™à¸”à¸§à¸±à¸™à¸„à¸£à¸šà¸à¸³à¸«à¸™à¸”à¸Šà¸³à¸£à¸°
    # à¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡: à¸¢à¸·à¹ˆà¸™à¸à¸£à¸°à¸”à¸²à¸© 15 / e-Payment 25-29
    # à¸ .à¸ž.30: à¸¢à¸·à¹ˆà¸™à¸à¸£à¸°à¸”à¸²à¸© 15 / e-Filing 23
    ss_paper_due = f"15 {filing_month_name}"
    ss_online_due = f"25-29 {filing_month_name}"
    vat_paper_due = f"15 {filing_month_name}"
    vat_online_due = f"23 {filing_month_name}"

    is_urgent = (alert_day is not None and alert_day >= 20)

    if is_urgent:
        msg = f"ðŸš¨ <b>[à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸”à¹ˆà¸§à¸™à¹‚à¸„à¹‰à¸‡à¸ªà¸¸à¸”à¸—à¹‰à¸²à¸¢!] à¸™à¸±à¸”à¸«à¸¡à¸²à¸¢à¸¢à¸·à¹ˆà¸™ à¸ .à¸ž.30 & à¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡</b> âš ï¸ðŸ”¥\n\n"
        msg += f"ðŸ—“ï¸ <i>à¸§à¸±à¸™à¸™à¸µà¹‰à¸§à¸±à¸™à¸—à¸µà¹ˆ <b>{alert_day} {filing_month_name}</b> à¹à¸¥à¹‰à¸§à¸™à¸°à¸„à¸°! à¹ƒà¸à¸¥à¹‰à¸ªà¸´à¹‰à¸™à¸ªà¸¸à¸”à¸à¸³à¸«à¸™à¸”à¸¢à¸·à¹ˆà¸™à¸ à¸²à¸©à¸µà¹à¸¥à¸°à¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡à¸‚à¸­à¸‡à¹€à¸”à¸·à¸­à¸™ <b>{target_month_name} {target_year_thai}</b> à¹à¸¥à¹‰à¸§à¸„à¹ˆà¸°</i>\n"
        msg += f"âš ï¸ <b>à¸«à¸²à¸à¸¢à¸·à¹ˆà¸™à¸Šà¸³à¸£à¸°à¸¥à¹ˆà¸²à¸Šà¹‰à¸²à¸à¸§à¹ˆà¸²à¸à¸³à¸«à¸™à¸” à¸ˆà¸°à¸¡à¸µà¹‚à¸—à¸©à¹€à¸šà¸µà¹‰à¸¢à¸›à¸£à¸±à¸šà¹à¸¥à¸°à¹€à¸‡à¸´à¸™à¹€à¸žà¸´à¹ˆà¸¡à¸•à¸²à¸¡à¸à¸Žà¸«à¸¡à¸²à¸¢à¸™à¸°à¸„à¸°!</b>\n"
        msg += "â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n\n"

        # à¸£à¸­à¸šà¸”à¹ˆà¸§à¸™ (à¸§à¸±à¸™à¸—à¸µà¹ˆ 20+) à¸™à¸³ à¸ .à¸ž. 30 à¸‚à¸¶à¹‰à¸™à¸à¹ˆà¸­à¸™ à¹€à¸žà¸£à¸²à¸°à¸«à¸¡à¸”à¹€à¸‚à¸•à¹€à¸£à¹‡à¸§à¸à¸§à¹ˆà¸² (à¸§à¸±à¸™à¸—à¸µà¹ˆ 23)
        # à¸ªà¹ˆà¸§à¸™à¸—à¸µà¹ˆ 1: à¸ à¸²à¸©à¸µà¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¹€à¸žà¸´à¹ˆà¸¡ à¸ .à¸ž. 30
        total_sales = vat_data['total_sales']
        output_vat = vat_data['output_vat']
        total_purchases = vat_data['total_purchases']
        input_vat = vat_data['input_vat']
        net_vat = vat_data['net_tax_payable']

        msg += "1. ðŸ“‘ <b>à¸ à¸²à¸©à¸µà¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¹€à¸žà¸´à¹ˆà¸¡ (à¸ .à¸ž. 30):</b>\n"
        msg += f"   â€¢ <b>à¸¢à¸­à¸”à¸ à¸²à¸©à¸µà¸‚à¸²à¸¢ (7%):</b> <code>à¸¿{output_vat:,.2f}</code> à¸šà¸²à¸— (à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸£à¸§à¸¡ à¸¿{total_sales:,.2f})\n"
        msg += f"   â€¢ <b>à¸ à¸²à¸©à¸µà¸‹à¸·à¹‰à¸­ (7%):</b> <code>à¸¿{input_vat:,.2f}</code> à¸šà¸²à¸— (à¸¢à¸­à¸”à¸‹à¸·à¹‰à¸­à¸£à¸§à¸¡ à¸¿{total_purchases:,.2f})\n"

        if net_vat >= 0:
            msg += f"   â€¢ ðŸ”´ <b>à¸ à¸²à¸©à¸µà¸ªà¸¸à¸—à¸˜à¸´à¸—à¸µà¹ˆà¸•à¹‰à¸­à¸‡à¸Šà¸³à¸£à¸°:</b> <b><u>à¸¿{net_vat:,.2f}</u></b> à¸šà¸²à¸—\n"
        else:
            msg += f"   â€¢ ðŸŸ¢ <b>à¸ à¸²à¸©à¸µà¸ªà¸¸à¸—à¸˜à¸´à¸—à¸µà¹ˆà¸‚à¸­à¸„à¸·à¸™ (à¹€à¸„à¸£à¸”à¸´à¸•à¸¢à¸à¹„à¸›):</b> <b><u>à¸¿{abs(net_vat):,.2f}</u></b> à¸šà¸²à¸—\n"

        days_left_vat = 23 - alert_day if alert_day <= 23 else 0
        days_str = f"à¹€à¸«à¸¥à¸·à¸­à¹€à¸§à¸¥à¸²à¸­à¸µà¸à¹€à¸žà¸µà¸¢à¸‡ {days_left_vat} à¸§à¸±à¸™à¹€à¸—à¹ˆà¸²à¸™à¸±à¹‰à¸™!" if days_left_vat > 0 else "à¸§à¸±à¸™à¸™à¸µà¹‰à¸§à¸±à¸™à¸ªà¸¸à¸”à¸—à¹‰à¸²à¸¢à¸«à¸£à¸·à¸­à¹€à¸¥à¸¢à¸à¸³à¸«à¸™à¸”à¹à¸¥à¹‰à¸§!"
        msg += f"   â€¢ âš ï¸ <b>à¸ªà¸–à¸²à¸™à¸°à¸à¸³à¸«à¸™à¸”à¸¢à¸·à¹ˆà¸™:</b>\n"
        msg += f"     â”” à¹à¸šà¸šà¸à¸£à¸°à¸”à¸²à¸© ({vat_paper_due}): âŒ <i>à¹€à¸¥à¸¢à¸à¸³à¸«à¸™à¸”à¹à¸¥à¹‰à¸§</i>\n"
        msg += f"     â”” <b>e-Filing à¸­à¸­à¸™à¹„à¸¥à¸™à¹Œ (à¹„à¸¡à¹ˆà¹€à¸à¸´à¸™ {vat_online_due}):</b> ðŸ”¥ <b>{days_str}</b>\n"
        msg += f"     â— <i>(à¸«à¸²à¸à¸žà¹‰à¸™à¸à¸³à¸«à¸™à¸” à¸ˆà¸°à¸¡à¸µà¹‚à¸—à¸©à¸›à¸£à¸±à¸šà¹à¸šà¸š 300-500 à¸šà¸²à¸— + à¹€à¸‡à¸´à¸™à¹€à¸žà¸´à¹ˆà¸¡ 1.5% à¸•à¹ˆà¸­à¹€à¸”à¸·à¸­à¸™ + à¹€à¸šà¸µà¹‰à¸¢à¸›à¸£à¸±à¸š)</i>\n\n"

        # à¸ªà¹ˆà¸§à¸™à¸—à¸µà¹ˆ 2: à¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡ à¸ªà¸›à¸ª. 1-10
        total_ss_remit = ss_data['total_ss_remit']
        emp_ss = ss_data['total_ss_employee']
        empr_ss = ss_data['total_ss_employer']
        emp_cnt = ss_data['employee_count']
        gross_wage = ss_data['total_gross_wage']

        msg += "2. ðŸ›¡ï¸ <b>à¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡ (à¸ªà¸›à¸ª. 1-10):</b>\n"
        msg += f"   â€¢ <b>à¸ˆà¸³à¸™à¸§à¸™à¸„à¸™à¸—à¸µà¹ˆà¸•à¹‰à¸­à¸‡à¸ªà¹ˆà¸‡ (à¸¡.33):</b> <b>{emp_cnt}</b> à¸„à¸™\n"
        msg += f"   â€¢ <b>à¸à¸²à¸™à¸„à¹ˆà¸²à¸ˆà¹‰à¸²à¸‡à¸£à¸§à¸¡:</b> <code>à¸¿{gross_wage:,.2f}</code> à¸šà¸²à¸—\n"
        msg += f"   â€¢ <b>à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™à¸—à¸µà¹ˆà¸•à¹‰à¸­à¸‡à¹€à¸•à¸£à¸µà¸¢à¸¡à¸ˆà¹ˆà¸²à¸¢ (à¸¥à¸¹à¸à¸ˆà¹‰à¸²à¸‡ + à¸£à¹‰à¸²à¸™):</b> <code>à¸¿{total_ss_remit:,.2f}</code> à¸šà¸²à¸—\n"
        msg += f"     â”” <i>à¸«à¸±à¸à¸à¸±à¹ˆà¸‡à¸¥à¸¹à¸à¸ˆà¹‰à¸²à¸‡:</i> à¸¿{emp_ss:,.2f} | <i>à¸ªà¸¡à¸—à¸šà¸à¸±à¹ˆà¸‡à¸£à¹‰à¸²à¸™:</i> à¸¿{empr_ss:,.2f}\n"
        msg += f"   â€¢ âš ï¸ <b>à¸ªà¸–à¸²à¸™à¸°à¸à¸³à¸«à¸™à¸”à¸¢à¸·à¹ˆà¸™:</b>\n"
        msg += f"     â”” à¹à¸šà¸šà¸à¸£à¸°à¸”à¸²à¸© ({ss_paper_due}): âŒ <i>à¹€à¸¥à¸¢à¸à¸³à¸«à¸™à¸”à¹à¸¥à¹‰à¸§</i>\n"
        msg += f"     â”” <b>e-Payment à¸­à¸­à¸™à¹„à¸¥à¸™à¹Œ (à¹„à¸¡à¹ˆà¹€à¸à¸´à¸™ {ss_online_due}):</b> â³ <b>à¹ƒà¸à¸¥à¹‰à¸„à¸£à¸šà¸à¸³à¸«à¸™à¸”à¹à¸¥à¹‰à¸§!</b>\n"
        msg += f"     â— <i>(à¸«à¸²à¸à¸žà¹‰à¸™à¸à¸³à¸«à¸™à¸” à¸¡à¸µà¹€à¸‡à¸´à¸™à¹€à¸žà¸´à¹ˆà¸¡à¸•à¸²à¸¡à¸à¸Žà¸«à¸¡à¸²à¸¢ 2% à¸•à¹ˆà¸­à¹€à¸”à¸·à¸­à¸™)</i>\n\n"

        msg += "â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
        msg += "ðŸ’¡ <i>à¸žà¸µà¹ˆà¸•à¸´à¸­à¸¢à¹ˆà¸²à¸¥à¸·à¸¡à¸£à¸µà¸šà¸”à¸³à¹€à¸™à¸´à¸™à¸à¸²à¸£à¸¢à¸·à¹ˆà¸™à¸­à¸­à¸™à¹„à¸¥à¸™à¹Œà¸«à¸£à¸·à¸­à¸ªà¹ˆà¸‡à¸•à¹ˆà¸­à¸à¹ˆà¸²à¸¢à¸šà¸±à¸à¸Šà¸µà¹ƒà¸«à¹‰à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢à¸à¹ˆà¸­à¸™à¸§à¸±à¸™à¸—à¸µà¹ˆ 23 à¸™à¸µà¹‰à¸™à¸°à¸„à¸° à¸ˆà¸°à¹„à¸”à¹‰à¹„à¸¡à¹ˆà¹€à¸ªà¸µà¸¢à¸„à¹ˆà¸²à¸›à¸£à¸±à¸šà¹‚à¸”à¸¢à¹„à¸¡à¹ˆà¸ˆà¸³à¹€à¸›à¹‡à¸™à¸„à¹ˆà¸°! à¸”à¹‰à¸§à¸¢à¸„à¸§à¸²à¸¡à¸«à¹ˆà¸§à¸‡à¹ƒà¸¢à¸ˆà¸²à¸à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸™à¸°à¸„à¸° ðŸ¥°ðŸ’¼âœ¨</i>"

    else:
        # à¸£à¸­à¸šà¸›à¸à¸•à¸´ (à¸§à¸±à¸™à¸—à¸µà¹ˆ 13)
        msg = f"ðŸ”” <b>à¸ªà¸§à¸±à¸ªà¸”à¸µà¸„à¹ˆà¸°à¸žà¸µà¹ˆà¸•à¸´ à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸¡à¸²à¹€à¸•à¸·à¸­à¸™à¸™à¸±à¸”à¸«à¸¡à¸²à¸¢à¸à¸²à¸£à¹€à¸‡à¸´à¸™à¸›à¸£à¸°à¸ˆà¸³à¹€à¸”à¸·à¸­à¸™à¸„à¹ˆà¸°!</b> ðŸ’–âœ¨\n\n"
        msg += f"ðŸ—“ï¸ <i>à¸§à¸±à¸™à¸™à¸µà¹‰à¸§à¸±à¸™à¸—à¸µà¹ˆ 13 à¹à¸¥à¹‰à¸§à¸™à¸°à¸„à¸° à¸ªà¸£à¸¸à¸›à¸¢à¸­à¸”à¹à¸¥à¸°à¹€à¸•à¸·à¸­à¸™à¸§à¸±à¸™à¸„à¸£à¸šà¸à¸³à¸«à¸™à¸”à¸‚à¸­à¸‡à¹€à¸”à¸·à¸­à¸™ <b>{target_month_name} {target_year_thai}</b> à¸—à¸µà¹ˆà¹€à¸žà¸´à¹ˆà¸‡à¸œà¹ˆà¸²à¸™à¸¡à¸²à¸„à¹ˆà¸°:</i>\n"
        msg += "â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n\n"

        # à¸ªà¹ˆà¸§à¸™à¸—à¸µà¹ˆ 1: à¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡ à¸ªà¸›à¸ª. 1-10
        total_ss_remit = ss_data['total_ss_remit']
        emp_ss = ss_data['total_ss_employee']
        empr_ss = ss_data['total_ss_employer']
        emp_cnt = ss_data['employee_count']
        gross_wage = ss_data['total_gross_wage']

        msg += "1. ðŸ›¡ï¸ <b>à¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡ (à¸ªà¸›à¸ª. 1-10):</b>\n"
        msg += f"   â€¢ <b>à¸ˆà¸³à¸™à¸§à¸™à¸„à¸™à¸—à¸µà¹ˆà¸•à¹‰à¸­à¸‡à¸ªà¹ˆà¸‡ (à¸¡.33):</b> <b>{emp_cnt}</b> à¸„à¸™\n"
        msg += f"   â€¢ <b>à¸à¸²à¸™à¸„à¹ˆà¸²à¸ˆà¹‰à¸²à¸‡à¸£à¸§à¸¡:</b> <code>à¸¿{gross_wage:,.2f}</code> à¸šà¸²à¸—\n"
        msg += f"   â€¢ <b>à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™à¸—à¸µà¹ˆà¸•à¹‰à¸­à¸‡à¹€à¸•à¸£à¸µà¸¢à¸¡à¸ˆà¹ˆà¸²à¸¢ (à¸¥à¸¹à¸à¸ˆà¹‰à¸²à¸‡ + à¸£à¹‰à¸²à¸™):</b> <code>à¸¿{total_ss_remit:,.2f}</code> à¸šà¸²à¸—\n"
        msg += f"     â”” <i>à¸«à¸±à¸à¸à¸±à¹ˆà¸‡à¸¥à¸¹à¸à¸ˆà¹‰à¸²à¸‡:</i> à¸¿{emp_ss:,.2f} | <i>à¸ªà¸¡à¸—à¸šà¸à¸±à¹ˆà¸‡à¸£à¹‰à¸²à¸™:</i> à¸¿{empr_ss:,.2f}\n"
        msg += f"   â€¢ â° <b>à¹€à¸•à¸·à¸­à¸™à¸§à¸±à¸™à¸„à¸£à¸šà¸à¸³à¸«à¸™à¸”:</b> (15 à¸à¸£à¸°à¸”à¸²à¸© / 25-29 à¸­à¸­à¸™à¹„à¸¥à¸™à¹Œ)\n"
        msg += f"     â”” à¸¢à¸·à¹ˆà¸™à¹à¸šà¸šà¸à¸£à¸°à¸”à¸²à¸©à¹„à¸¡à¹ˆà¹€à¸à¸´à¸™ <b>{ss_paper_due}</b> | à¸­à¸­à¸™à¹„à¸¥à¸™à¹Œ (e-Payment) à¹„à¸¡à¹ˆà¹€à¸à¸´à¸™ <b>{ss_online_due}</b>\n\n"

        # à¸ªà¹ˆà¸§à¸™à¸—à¸µà¹ˆ 2: à¸ à¸²à¸©à¸µà¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¹€à¸žà¸´à¹ˆà¸¡ à¸ .à¸ž. 30
        total_sales = vat_data['total_sales']
        output_vat = vat_data['output_vat']
        total_purchases = vat_data['total_purchases']
        input_vat = vat_data['input_vat']
        net_vat = vat_data['net_tax_payable']

        msg += "2. ðŸ“‘ <b>à¸ à¸²à¸©à¸µà¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¹€à¸žà¸´à¹ˆà¸¡ (à¸ .à¸ž. 30):</b>\n"
        msg += f"   â€¢ <b>à¸¢à¸­à¸”à¸ à¸²à¸©à¸µà¸‚à¸²à¸¢ (7%):</b> <code>à¸¿{output_vat:,.2f}</code> à¸šà¸²à¸— (à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸£à¸§à¸¡ à¸¿{total_sales:,.2f})\n"
        msg += f"   â€¢ <b>à¸ à¸²à¸©à¸µà¸‹à¸·à¹‰à¸­ (7%):</b> <code>à¸¿{input_vat:,.2f}</code> à¸šà¸²à¸— (à¸¢à¸­à¸”à¸‹à¸·à¹‰à¸­à¸£à¸§à¸¡ à¸¿{total_purchases:,.2f})\n"

        if net_vat >= 0:
            msg += f"   â€¢ ðŸ”´ <b>à¸ à¸²à¸©à¸µà¸ªà¸¸à¸—à¸˜à¸´à¸—à¸µà¹ˆà¸•à¹‰à¸­à¸‡à¸Šà¸³à¸£à¸°:</b> <b><u>à¸¿{net_vat:,.2f}</u></b> à¸šà¸²à¸—\n"
        else:
            msg += f"   â€¢ ðŸŸ¢ <b>à¸ à¸²à¸©à¸µà¸ªà¸¸à¸—à¸˜à¸´à¸—à¸µà¹ˆà¸‚à¸­à¸„à¸·à¸™ (à¹€à¸„à¸£à¸”à¸´à¸•à¸¢à¸à¹„à¸›):</b> <b><u>à¸¿{abs(net_vat):,.2f}</u></b> à¸šà¸²à¸—\n"

        msg += f"   â€¢ â° <b>à¹€à¸•à¸·à¸­à¸™à¸§à¸±à¸™à¸„à¸£à¸šà¸à¸³à¸«à¸™à¸”:</b> (15 à¸à¸£à¸°à¸”à¸²à¸© / 23 à¸­à¸­à¸™à¹„à¸¥à¸™à¹Œ)\n"
        msg += f"     â”” à¸¢à¸·à¹ˆà¸™à¹à¸šà¸šà¸à¸£à¸°à¸”à¸²à¸©à¹„à¸¡à¹ˆà¹€à¸à¸´à¸™ <b>{vat_paper_due}</b> | e-Filing à¸­à¸­à¸™à¹„à¸¥à¸™à¹Œà¹„à¸¡à¹ˆà¹€à¸à¸´à¸™ <b>{vat_online_due}</b>\n\n"

        msg += "â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”â”\n"
        msg += "ðŸ’¡ <i>à¸žà¸µà¹ˆà¸•à¸´à¸ªà¸²à¸¡à¸²à¸£à¸–à¹€à¸›à¸´à¸”à¸”à¸¹à¸£à¸²à¸¢à¸‡à¸²à¸™ à¸ªà¸›à¸ª.1-10 à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸£à¸²à¸¢à¸„à¸™ à¹à¸¥à¸°à¸à¸” Copy à¹€à¸¥à¸‚à¸šà¸±à¸•à¸£ à¸›à¸Šà¸Š. à¹„à¸”à¹‰à¸—à¸µà¹ˆà¹€à¸¡à¸™à¸¹ <b>'à¸£à¸°à¸šà¸šà¸šà¸¸à¸„à¸„à¸¥ > à¸ªà¸£à¸¸à¸›à¸›à¸£à¸°à¸à¸±à¸™à¸ªà¸±à¸‡à¸„à¸¡ (1-31)'</b> à¸šà¸™à¸£à¸°à¸šà¸š POS Desktop à¹„à¸”à¹‰à¹€à¸¥à¸¢à¸™à¸°à¸„à¸°</i>\n\n"
        msg += "<i>à¸‚à¸­à¹ƒà¸«à¹‰à¸§à¸±à¸™à¸™à¸µà¹‰à¹€à¸›à¹‡à¸™à¸§à¸±à¸™à¸—à¸µà¹ˆà¸¢à¸­à¸”à¸‚à¸²à¸¢à¸›à¸±à¸‡à¹† à¹à¸¥à¸°à¸à¸´à¸ˆà¸à¸²à¸£à¸£à¸¸à¹ˆà¸‡à¹€à¸£à¸·à¸­à¸‡à¸™à¸°à¸„à¸°! ðŸ¥°ðŸ’¼âœ¨</i>"

    return msg

def send_alert(target_year: int = None, target_month: int = None, day: int = None, dry_run: bool = False):
    now = datetime.now()
    alert_day = day if day is not None else now.day

    # à¸«à¸²à¸à¹„à¸¡à¹ˆà¹„à¸”à¹‰à¸£à¸°à¸šà¸¸à¹€à¸”à¸·à¸­à¸™ à¹ƒà¸«à¹‰à¸„à¸³à¸™à¸§à¸“à¸ªà¸³à¸«à¸£à¸±à¸š "à¹€à¸”à¸·à¸­à¸™à¸—à¸µà¹ˆà¹€à¸žà¸´à¹ˆà¸‡à¸œà¹ˆà¸²à¸™à¸¡à¸²"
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

    # à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥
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

    # à¸£à¸²à¸¢à¸Šà¸·à¹ˆà¸­ Chat IDs à¸—à¸µà¹ˆà¸•à¹‰à¸­à¸‡à¸ªà¹ˆà¸‡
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

    # à¸ªà¹ˆà¸‡à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¸œà¹ˆà¸²à¸™ Telegram
    bot = telebot.TeleBot(BOT_TOKEN, parse_mode='HTML')
    for cid in target_chats:
        try:
            bot.send_message(cid, message)
            logger.info(f"âœ… Successfully sent tax & social security alert to {cid}")
        except Exception as e:
            logger.error(f"âŒ Failed to send alert to {cid}: {e}")

if __name__ == '__main__':
    parser = argparse.ArgumentParser(description="à¸™à¹‰à¸­à¸‡à¹€à¸ˆà¸™à¸™à¸µà¹ˆ Tax & Social Security Monthly Alert")
    parser.add_argument('--year', type=int, default=None, help="Target Year (CE, e.g. 2026)")
    parser.add_argument('--month', type=int, default=None, help="Target Month (1-12)")
    parser.add_argument('--day', type=int, default=None, help="Alert day (e.g. 13 or 20, default: current day)")
    parser.add_argument('--dry-run', action='store_true', help="Print message without sending Telegram")
    args = parser.parse_args()

    send_alert(target_year=args.year, target_month=args.month, day=args.day, dry_run=args.dry_run)

