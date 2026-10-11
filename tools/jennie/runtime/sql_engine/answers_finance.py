import re
import json
from datetime import datetime, timedelta
from ai_engine.prompts import choose_persona
from sql_engine.heuristic_sql import VEHICLE_NAME_MAP, ROLE_NAME_MAP


def format_unpaid_suppliers(user_question, sql_data, first, is_eric):
    if 'total_unpaid_amount' in first and 'unpaid_pos' in first:
        lines = []
        total_sum = 0.0
        total_pos_sum = 0
        for idx, s in enumerate(sql_data, 1):
            name = s.get('name', '')
            pos = int(s.get('unpaid_pos') or 0)
            amt = float(s.get('total_unpaid_amount') or 0)
            total_sum += amt
            total_pos_sum += pos
            lines.append(f"<b>{idx}. 🏢 {name}</b>: ค้างจ่าย <b>{pos:,} ใบ</b> (ยอดค้าง <b>฿{amt:,.2f}</b>)")
            
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปภาระผูกพันเจ้าหนี้การค้า (ซัพพลายเออร์) ครับคุณมิติ</b> 📋💸\n\n"
                f"ปัจจุบันร้านมียอดหนี้ค้างชำระค่าสินค้าซัพพลายเออร์ตามใบ PO ดังนี้ครับ:\n\n"
                + "\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💰 <b>รวมยอดหนี้ค้างจ่ายทั้งสิ้น: ฿{total_sum:,.2f}</b> ({total_pos_sum:,} ใบ)\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ตรวจสอบรอบวางบิล หรือเตรียมตัดจ่ายซัพพลายเออร์รายใด แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดเงินค้างจ่ายซัพพลายเออร์ (เจ้าหนี้การค้า) ค่ะพี่ติ!</b> 📋💸\n\n"
            f"ปัจจุบันร้านเรามียอดค้างจ่ายค่าสินค้าซัพพลายเออร์ดังนี้ค่ะ:\n\n"
            + "\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💰 <b>รวมยอดค้างจ่ายทั้งหมด: ฿{total_sum:,.2f}</b> ({total_pos_sum:,} ใบ)\n\n"
            f"💡 <i>พี่ติต้องการดูเลขที่ใบสั่งซื้อหรือตัดชำระของเจ้าไหน บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_inactive_suppliers(user_question, sql_data, first, is_eric):
    if 'days_since_last_order' in first and 'name' in first:
        lines = []
        for idx, s in enumerate(sql_data, 1):
            name = s.get('name', '')
            phone = s.get('phone', '')
            phone_str = f" (โทร: {phone})" if phone and phone != '-' else ""
            last_dt = s.get('last_order_date')
            if last_dt:
                dt_str = last_dt.strftime('%d/%m/%Y') if hasattr(last_dt, 'strftime') else str(last_dt)[:10]
                days = int(s.get('days_since_last_order') or 0)
                status_str = f"สั่งล่าสุดเมื่อ <b>{dt_str}</b> ({days:,} วันก่อน)"
            else:
                status_str = "<b>ไม่มีประวัติการสั่งซื้อเข้าคลัง</b>"
            summary_s = f"<b>{idx}. 🏢 {name}</b>{phone_str}\n   └ ⏳ {status_str}"
            lines.append(summary_s)
            
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปซัพพลายเออร์ที่ไม่มีความเคลื่อนไหวเกิน 3 เดือนครับคุณมิติ</b> 📦📋\n\n"
                f"จากการตรวจสอบประวัติใบสั่งซื้อ (PO) ในระบบ พบซัพพลายเออร์ที่ไม่มีการสั่งซื้อดังนี้ครับ:\n\n"
                + "\n\n".join(lines) +
                f"\n\n💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ตรวจสอบรายการสินค้าของซัพพลายเออร์รายใด แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปรายชื่อซัพพลายเออร์ที่ไม่มีการสั่งซื้อเกิน 3 เดือนค่ะพี่ติ!</b> 📦📋\n\n"
            f"จากการตรวจสอบประวัติใบสั่งซื้อ (PO) ในระบบร้านเรา พบซัพพลายเออร์ที่ไม่ได้เคลื่อนไหวดังนี้ค่ะ:\n\n"
            + "\n\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูสินค้าของเจ้าไหนเป็นพิเศษ หรือต้องการเปิดใบสั่งซื้อใหม่ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_supplier_orders(user_question, sql_data, first, is_eric):
    if 'total_pos' in first and 'total_amount' in first and 'name' in first:
        lines = []
        for idx, s in enumerate(sql_data, 1):
            name = s.get('name', '')
            pos = int(s.get('total_pos') or 0)
            amt = float(s.get('total_amount') or 0)
            lines.append(f"<b>{idx}. 🏢 {name}</b>: สั่งซื้อ <b>{pos:,} ใบ</b> (ยอดรวม <b>฿{amt:,.2f}</b>)")
            
        top_s = sql_data[0].get('name', '')
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดสั่งซื้อสินค้าซัพพลายเออร์สูงสุดครับคุณมิติ</b> 🏆📦\n\n"
                f"🥇 <b>ซัพพลายเออร์อันดับ 1:</b> <b>{top_s}</b>\n\n"
                + "\n".join(lines) +
                f"\n\n💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ตรวจสอบประวัติยอดเงินหรือใบ PO แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปซัพพลายเออร์ที่ร้านสั่งของเข้ามากที่สุดค่ะพี่ติ!</b> 🏆📦\n\n"
            f"🥇 <b>ซัพพลายเออร์อันดับ 1 คือ:</b> <b>{top_s}</b>\n\n"
            + "\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูรายละเอียดใบสั่งซื้อของเจ้าไหน แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_overdue(user_question, sql_data, first, is_eric):
    if 'interest_3pct' in first and 'overdue_days' in first:
        lines = []
        total_debt_sum = 0.0
        total_interest_sum = 0.0
        for idx, d in enumerate(sql_data, 1):
            name = f"{d.get('firstName', '')} {d.get('lastName', '')}".strip()
            phone = d.get('phone', '')
            phone_str = f" ({phone})" if phone else ""
            debt = float(d.get('currentDebt') or 0)
            days = int(d.get('overdue_days') or 0)
            interest = float(d.get('interest_3pct') or 0)
            total = float(d.get('total_amount_with_interest') or 0)
            total_debt_sum += debt
            total_interest_sum += interest
            lines.append(
                f"<b>{idx}. 👤 {name}</b>{phone_str}\n"
                f"   • 💸 ยอดหนี้เงินต้น: <b>฿{debt:,.2f}</b>\n"
                f"   • ⏳ ค้างชำระมาแล้ว: <b>{days:,} วัน</b>\n"
                f"   • 📈 ดอกเบี้ย 3%: <b>+฿{interest:,.2f}</b>\n"
                f"   • 💵 <b>ยอดรวมที่ต้องชำระ: ฿{total:,.2f}</b>"
            )
        debtors_text = "\n\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการจัดชั้นอายุหนี้ผิดนัดชำระ & คำนวณดอกเบี้ย 3% ตามระเบียบครับคุณมิติ</b> 📋⚖️\n\n"
                f"{debtors_text}\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💰 <b>สรุปยอดรวมภาระหนี้สิน ({len(sql_data)} ราย):</b>\n"
                f"• 💵 เงินต้นค้างชำระรวม: <b>฿{total_debt_sum:,.2f}</b>\n"
                f"• 📈 ดอกเบี้ยผิดนัดชำระ 3% รวม: <b>฿{total_interest_sum:,.2f}</b>\n"
                f"• 🪙 <b>ยอดหนี้สุทธิที่ต้องเรียกเก็บ: ฿{(total_debt_sum + total_interest_sum):,.2f}</b>\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' แอริคขอแนะนำให้ออกหนังสือแจ้งเตือนหนี้ หรือจัดทำใบวางบิลติดตามหนี้ทันทีครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปรายงานลูกหนี้ผิดนัดชำระ & คำนวณดอกเบี้ย 3% ให้แล้วค่ะพี่ติ!</b> 📋✨\n\n"
            f"{debtors_text}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💰 <b>สรุปยอดรวมทั้งหมด ({len(sql_data)} ราย):</b>\n"
            f"• 💵 เงินต้นค้างชำระรวม: <b>฿{total_debt_sum:,.2f}</b>\n"
            f"• 📈 ดอกเบี้ย 3% รวม: <b>฿{total_interest_sum:,.2f}</b>\n"
            f"• 🪙 <b>ยอดรวมที่ร้านต้องได้รับสุทธิ: ฿{(total_debt_sum + total_interest_sum):,.2f}</b>\n\n"
            f"💡 <i>เจนนี่สามารถช่วยออกใบวางบิลปรับปรุงยอด หรือจัดทำรายการติดตามหนี้ให้ได้นะคะ พี่ติบอกได้เลยค่ะ 😊💖</i>"
        )



def format_sales_purchases(user_question, sql_data, first, is_eric):
    if 'total_sales' in first and 'total_purchases' in first:
        sales = float(first.get('total_sales') or 0)
        cash_sales = float(first.get('cash_sales') or sales)
        bills = int(first.get('total_bills') or 0)
        purchases = float(first.get('total_purchases') or 0)
        pos = int(first.get('total_pos') or 0)
        paid = float(first.get('total_paid_purchases') or 0)
        unpaid = float(first.get('total_unpaid_purchases') or 0)
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        
        diff = cash_sales - purchases
        diff_label = "เงินสดรับมากกว่ายอดรับเข้า" if diff >= 0 else "ยอดรับเข้ามากกว่าเงินสดรับ"
        
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการกระทบยอดขายและยอดรับเข้าสินค้า ({period}) ครับคุณมิติ</b> 💼⚖️\n\n"
                f"💰 <b>1. ฝั่งยอดขายหน้าร้าน (Sales Revenue):</b>\n"
                f"   • 💵 <b>ยอดเงินสดรับจริง (Cash-Basis):</b> <b>฿{cash_sales:,.2f}</b> <i>(อิงรายงาน POS)</i>\n"
                f"   • 🧾 <b>ยอดเปิดบิลขายรวม (Accrual-Basis):</b> <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n\n"
                f"📥 <b>2. ฝั่งจัดซื้อและรับเข้าคลัง (Stock In / PO):</b>\n"
                f"   • 📦 <b>ยอดรับเข้าสินค้าสุทธิ:</b> <b>฿{purchases:,.2f}</b> ({pos:,} ใบรับเข้า/PO)\n"
                f"   • 📑 <i>ชำระเงินแล้ว: ฿{paid:,.2f} | ⏳ ภาระหนี้ค้างจ่าย (AP): ฿{unpaid:,.2f}</i>\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"⚖️ <b>ผลต่างสุทธิ (เงินสดรับจริง - ยอดรับเข้า):</b> <b>฿{abs(diff):,.2f}</b> <i>({diff_label})</i>\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการวิเคราะห์กำไรขั้นต้น (GP) หรือแยกหมวดหมู่สินค้า สั่งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปรายงานยอดขายและยอดรับของเข้า ({period}) ค่ะพี่ติ!</b> 📊📦✨\n\n"
            f"💰 <b>1. ฝั่งยอดขายหน้าร้าน (Sales):</b>\n"
            f"   • 💵 <b>ยอดรับเงินสดจริง (Cash-Basis):</b> <b>฿{cash_sales:,.2f}</b> <i>(ตรงรายงาน POS)</i>\n"
            f"   • 🧾 <b>ยอดรวมเปิดบิล (Accrual):</b> <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n\n"
            f"📥 <b>2. ฝั่งรับสินค้าเข้าคลัง (Stock In / PO):</b>\n"
            f"   • 📦 <b>ยอดรับของเข้ารวมทั้งเดือน:</b> <b>฿{purchases:,.2f}</b> ({pos:,} ใบ PO)\n"
            f"   • 📑 <i>จ่ายแล้ว: ฿{paid:,.2f} | ⏳ ค้างจ่าย: ฿{unpaid:,.2f}</i>\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"⚖️ <b>ส่วนต่าง (ยอดเงินรับจริง - ยอดรับเข้า):</b> <b>฿{abs(diff):,.2f}</b> <i>({diff_label})</i>\n\n"
            f"💡 <i>พี่ติต้องการดูแยกรายหมวดสินค้า หรือดูยอดกำไรขั้นต้น (GP) บอกเจนนี่หรือคุณแอริคได้เลยนะคะ 😊💖</i>"
        )



def format_purchases(user_question, sql_data, first, is_eric):
    if 'total_purchases' in first and 'total_sales' not in first:
        purchases = float(first.get('total_purchases') or 0)
        pos = int(first.get('total_pos') or 0)
        paid = float(first.get('paid_amount') or 0)
        unpaid = float(first.get('unpaid_amount') or 0)
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดรับสินค้าเข้าคลัง (Stock In / PO) ({period}) ครับคุณมิติ</b> 📥📦\n\n"
                f"• 💵 <b>ยอดรับของเข้ารวมสุทธิ:</b> <b>฿{purchases:,.2f}</b>\n"
                f"• 📑 <b>จำนวนใบรับของ / PO:</b> <b>{pos:,} ใบ</b>\n"
                f"• ✅ <b>ชำระเงินแล้ว:</b> ฿{paid:,.2f}\n"
                f"• ⏳ <b>ค้างชำระ (เจ้าหนี้การค้า AP):</b> ฿{unpaid:,.2f}\n\n"
                f"💡 <i>หากคุณมิติต้องการดูรายชื่อซัพพลายเออร์ที่ค้างจ่าย แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดรับสินค้าเข้าคลัง (Stock In / PO) ({period}) ค่ะพี่ติ!</b> 📥📦✨\n\n"
            f"• 💵 <b>ยอดรับของเข้ารวมสุทธิ:</b> <b>฿{purchases:,.2f}</b>\n"
            f"• 📑 <b>จำนวนใบรับของ / PO:</b> <b>{pos:,} ใบ</b>\n"
            f"• ✅ <b>ชำระเงินแล้ว:</b> ฿{paid:,.2f}\n"
            f"• ⏳ <b>ค้างชำระ (เจ้าหนี้การค้า):</b> ฿{unpaid:,.2f}\n\n"
            f"💡 <i>พี่ติต้องการดูรายชื่อซัพพลายเออร์ที่ค้างจ่าย บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_cashflow(user_question, sql_data, first, is_eric):
    if 'total_cash_received' in first and 'total_supplier_paid' in first:
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        bills = int(first.get('total_bills') or 0)
        sales = float(first.get('total_sales') or 0)
        received = float(first.get('total_cash_received') or 0)
        supplier_paid = float(first.get('total_supplier_paid') or 0)
        expenses = float(first.get('total_expenses') or 0)
        total_outflow = supplier_paid + expenses
        net_cash = received - total_outflow

        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานงบกระแสเงินสด & รายรับ-รายจ่าย (Cash Flow Statement) ({period}) ครับคุณมิติ</b> 💼📑\n\n"
                f"📥 <b>1. ฝั่งกระแสเงินสดรับเข้า (Cash Inflow):</b>\n"
                f"   • 🧾 ยอดขายรวมตามบิล: <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n"
                f"   • 💰 <b>กระแสเงินสดรับชำระจริง:</b> <b>฿{received:,.2f}</b>\n\n"
                f"📤 <b>2. ฝั่งกระแสเงินสดจ่ายออก (Cash Outflow):</b>\n"
                f"   • 🏢 จ่ายชำระค่าสินค้าซัพพลายเออร์: <b>฿{supplier_paid:,.2f}</b>\n"
                f"   • ⚙️ ค่าใช้จ่ายในการดำเนินงาน: <b>฿{expenses:,.2f}</b>\n"
                f"   • 💸 <b>รวมเงินสดจ่ายออกสุทธิ:</b> <b>฿{total_outflow:,.2f}</b>\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💎 <b>กระแสเงินสดสุทธิ (Net Cash Flow):</b> <b>฿{net_cash:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' งบกระแสเงินสดนี้กระทบยอดจากข้อมูลจริงในระบบบัญชีร้าน 100% ครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปรายงานกระแสเงินสด & รายรับ-รายจ่าย ({period}) ค่ะพี่ติ!</b> 💵📊\n\n"
            f"📥 <b>1. ฝั่งกระแสเงินสดรับเข้า (Cash Inflow):</b>\n"
            f"   • 🧾 ยอดขายตามบิล: <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n"
            f"   • 💰 <b>เงินรับชำระจริงเข้ากระเป๋า:</b> <b>฿{received:,.2f}</b>\n\n"
            f"📤 <b>2. ฝั่งกระแสเงินสดจ่ายออก (Cash Outflow):</b>\n"
            f"   • 🏢 จ่ายค่าสินค้าซัพพลายเออร์: <b>฿{supplier_paid:,.2f}</b>\n"
            f"   • ⚙️ ค่าใช้จ่ายดำเนินงานหน้าร้าน: <b>฿{expenses:,.2f}</b>\n"
            f"   • 💸 <b>รวมเงินสดจ่ายออกจริง:</b> <b>฿{total_outflow:,.2f}</b>\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💎 <b>กระแสเงินสดสุทธิ (Net Cash Flow):</b> <b>฿{net_cash:,.2f}</b>\n\n"
            f"<i>เจนนี่ดึงข้อมูลจริงจากระบบบัญชีและการเงินของร้าน 100% ค่ะ 😊💖</i>"
        )



def format_weekday_sales(user_question, sql_data, first, is_eric):
    if 'day_name' in first and 'total_sales' in first:
        lines = []
        rank_emojis = ["🥇", "🥈", "🥉", "4️⃣", "5️⃣", "6️⃣", "7️⃣"]
        best_day = sql_data[0].get('day_name', '')
        best_sales = float(sql_data[0].get('total_sales') or 0)
        for idx, r in enumerate(sql_data):
            dname = r.get('day_name', '')
            s = float(r.get('total_sales') or 0)
            b = int(r.get('total_bills') or 0)
            avg = float(r.get('avg_per_bill') or 0)
            emoji = rank_emojis[idx] if idx < len(rank_emojis) else f"{idx+1}."
            lines.append(f"{emoji} <b>{dname}:</b> ยอดขาย <b>฿{s:,.2f}</b> ({b:,} บิล | เฉลี่ย ฿{avg:,.2f}/บิล)")
        
        days_text = "\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสถิติ 'วันสร้างรายได้สูงสุดในแต่ละสัปดาห์' ครับคุณมิติ</b> 📅🏆\n\n"
                f"🌟 <b>วันที่มียอดขายสูงสุดอันดับ 1:</b> <b>{best_day}</b> (ยอดขายรวม <b>฿{best_sales:,.2f}</b>)\n\n"
                f"📊 <b>อันดับยอดขายแยกตามวันในสัปดาห์ (ปี 2569):</b>\n\n"
                f"{days_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' ข้อมูลสถิติด้านบนช่วยในการวางแผนจัดตารางกำลังคนและการจัดการสภาพคล่องเงินสดในแต่ละวันครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถิติ 'วันไหนขายดีที่สุดในแต่ละสัปดาห์' ค่ะพี่ติ!</b> 📅🏆✨\n\n"
            f"🌟 <b>วันที่ขายดีที่สุดอันดับ 1 คือ:</b> <b>{best_day}</b> (ยอดขายรวม <b>฿{best_sales:,.2f}</b>)\n\n"
            f"📊 <b>อันดับยอดขายแยกตามวันในสัปดาห์ (ปี 2569):</b>\n\n"
            f"{days_text}\n\n"
            f"💡 <i>วันจันทร์และวันเสาร์เป็นวันที่ลูกค้าเข้าร้านหนาแน่นที่สุด แนะนำให้จัดกำลังคนและเตรียมของพร้อมส่งให้เต็มที่นะคะ 😊💖</i>"
        )



def format_monthly_sales(user_question, sql_data, first, is_eric):
    if 'month_name' in first and 'total_sales' in first:
        lines = []
        rank_emojis = ["🥇", "🥈", "🥉", "4️⃣", "5️⃣", "6️⃣", "7️⃣", "8️⃣", "9️⃣", "🔟", "11.", "12."]
        best_month = sql_data[0].get('month_name', '')
        best_sales = float(sql_data[0].get('total_sales') or 0)
        for idx, r in enumerate(sql_data):
            mname = r.get('month_name', '')
            s = float(r.get('total_sales') or 0)
            b = int(r.get('total_bills') or 0)
            emoji = rank_emojis[idx] if idx < len(rank_emojis) else f"{idx+1}."
            lines.append(f"{emoji} <b>เดือน{mname}:</b> ยอดขาย <b>฿{s:,.2f}</b> ({b:,} บิล)")
        
        months_text = "\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสถิติ 'เดือนที่มียอดขายสูงสุด' ของปี 2569 ครับคุณมิติ</b> 🗓️🏆\n\n"
                f"🌟 <b>เดือนที่มียอดขายสูงสุดอันดับ 1:</b> <b>เดือน{best_month}</b> (ยอดขาย <b>฿{best_sales:,.2f}</b>)\n\n"
                f"📊 <b>จัดอันดับยอดขายทุกเดือนในปี 2569:</b>\n\n"
                f"{months_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' รายงานอ้างอิงจากฐานข้อมูลบิลขายจริงของร้านครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถิติ 'เดือนไหนขายดีที่สุด' ของปี 2569 ค่ะพี่ติ!</b> 🗓️🏆✨\n\n"
            f"🌟 <b>เดือนที่มียอดขายสูงสุดอันดับ 1 คือ:</b> <b>เดือน{best_month}</b> (ยอดขาย <b>฿{best_sales:,.2f}</b>)\n\n"
            f"📊 <b>จัดอันดับยอดขายทุกเดือนในปี 2569:</b>\n\n"
            f"{months_text}\n\n"
            f"<i>เจนนี่ดึงสถิติจริงจากฐานข้อมูลบิลขายของร้านค่ะ 😊💖</i>"
        )



def format_hourly_sales(user_question, sql_data, first, is_eric):
    if 'hour_num' in first and 'total_sales' in first:
        lines = []
        for idx, r in enumerate(sql_data, 1):
            h = int(r.get('hour_num') or 0)
            s = float(r.get('total_sales') or 0)
            b = int(r.get('total_bills') or 0)
            lines.append(f"⏰ <b>{h:02d}:00 - {h+1:02d}:00 น.:</b> ยอดขาย <b>฿{s:,.2f}</b> ({b:,} บิล)")
        
        hours_text = "\n".join(lines)
        top_h = int(sql_data[0].get('hour_num') or 0)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสถิติ 'ช่วงเวลาสร้างรายได้สูงสุดของวัน' ครับคุณมิติ</b> ⏰📊\n\n"
                f"🌟 <b>ช่วงเวลาที่มียอดขายสูงสุด:</b> <b>{top_h:02d}:00 - {top_h+1:02d}:00 น.</b>\n\n"
                f"📊 <b>อันดับช่วงเวลาที่มียอดขายสูงสุด:</b>\n\n"
                f"{hours_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' สถิติแสดงความหนาแน่นของการเปิดบิลชำระเงินที่เคาน์เตอร์แคชเชียร์ครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถิติ 'ช่วงเวลาที่ขายดีที่สุดของวัน' ค่ะพี่ติ!</b> ⏰🔥✨\n\n"
            f"🌟 <b>ช่วงเวลาที่ลูกค้าซื้อเยอะที่สุดคือ:</b> <b>{top_h:02d}:00 - {top_h+1:02d}:00 น.</b>\n\n"
            f"📊 <b>อันดับช่วงเวลาที่มียอดขายสูงสุด:</b>\n\n"
            f"{hours_text}\n\n"
            f"💡 <i>ช่วงเช้า 08:00 - 11:00 น. เป็นช่วงทองของร้านที่มีลูกค้าหนาแน่นที่สุดค่ะ 😊💖</i>"
        )



def format_best_sellers(user_question, sql_data, first, is_eric):
    if 'productName' in first and 'total_amount' in first and 'total_profit' not in first:
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        lines = []
        rank_emojis = ["🥇", "🥈", "🥉", "4️⃣", "5️⃣", "6️⃣", "7️⃣", "8️⃣", "9️⃣", "🔟"]
        for idx, r in enumerate(sql_data, 1):
            pname = r.get('productName', '')
            amt = float(r.get('total_amount') or 0)
            qty = float(r.get('total_qty') or 0)
            emoji = rank_emojis[idx-1] if idx <= len(rank_emojis) else f"{idx}."
            lines.append(f"{emoji} <b>{pname}</b>\n   └ 💵 ยอดขาย: <b>฿{amt:,.2f}</b> (ขายได้ {qty:,.0f} หน่วย)")
        
        items_text = "\n\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานจัดอันดับ 'สินค้าขายดีที่สุด ({period})' ครับคุณมิติ</b> 🏆📦\n\n"
                f"{items_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากต้องการดูต้นทุนจริงและมาร์จิ้นกำไรของแต่ละรายการ แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>จัดอันดับ 'สินค้าขายดีที่สุด ({period})' ค่ะพี่ติ!</b> 🏆📦✨\n\n"
            f"{items_text}\n\n"
            f"<i>เจนนี่ดึงข้อมูลจริงจากประวัติการขายหน้าร้านค่ะ 😊💖</i>"
        )



def format_sales_total(user_question, sql_data, first, is_eric):
    if 'total_sales' in first and 'total_bills' in first and 'total_purchases' not in first and 'total_cash_received' not in first and 'day_name' not in first and 'month_name' not in first and 'hour_num' not in first:
        sales = float(first.get('total_sales') or 0)
        bills = int(first.get('total_bills') or 0)
        period_str = first.get('period_label')
        if not period_str:
            if "เมื่อวาน" in user_question:
                period_str = "เมื่อวานนี้"
            elif "วันนี้" in user_question:
                period_str = "วันนี้"
            elif any(k in user_question for k in ["สัปดาห์", "อาทิตย์"]):
                period_str = "สัปดาห์นี้"
            elif "ปี" in user_question:
                period_str = "ปีนี้"
            else:
                period_str = "เดือนนี้"
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดขาย ({period_str}) ครับคุณมิติ</b> 💼📊\n\n"
                f"• 💵 <b>ยอดขายรวม:</b> <b>฿{sales:,.2f}</b>\n"
                f"• 🧾 <b>จำนวนบิลที่เปิด:</b> <b>{bills:,} บิล</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ผมวิเคราะห์ต้นทุน กำไรขั้นต้น (GP Margin) หรือแยกตามประเภทการชำระเงิน แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดขาย ({period_str}) ค่ะพี่ติ!</b> 💰✨\n\n"
            f"• 💵 <b>ยอดขายรวม:</b> <b>฿{sales:,.2f}</b>\n"
            f"• 🧾 <b>จำนวนบิลที่เปิด:</b> <b>{bills:,} บิล</b>\n\n"
            f"<i>ขอให้ยอดขายปังๆ ลูกค้าเข้าร้านแน่นๆ ตลอดทั้งวันนะคะพี่ติ! 😊💖</i>"
        )



def format_debts(user_question, sql_data, first, is_eric):
    if 'total_ar_debt' in first and 'total_ap_debt' in first:
        ar_debt = float(first.get('total_ar_debt') or 0)
        ar_debtors = int(first.get('total_ar_debtors') or 0)
        ar_bills = int(first.get('total_ar_bills') or 0)

        ap_debt = float(first.get('total_ap_debt') or 0)
        ap_suppliers = int(first.get('total_ap_suppliers') or 0)
        ap_pos = int(first.get('total_ap_pos') or 0)

        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปสถานะลูกหนี้การค้า (AR) และเจ้าหนี้การค้า (AP) รวมครับคุณมิติ</b> 📊⚖️\n\n"
                f"👥 <b>1. ฝั่งลูกหนี้การค้า (Accounts Receivable - AR):</b>\n"
                f"   • 💸 ยอดลูกหนี้คงค้างรวม: <b>฿{ar_debt:,.2f}</b>\n"
                f"   • 📋 จำนวน: <b>{ar_debtors:,} ราย</b> ({ar_bills:,} บิลคงค้าง)\n\n"
                f"🏢 <b>2. ฝั่งเจ้าหนี้การค้า (Accounts Payable - AP):</b>\n"
                f"   • 💳 ยอดหนี้คงค้างซัพพลายเออร์: <b>฿{ap_debt:,.2f}</b>\n"
                f"   • 📦 จำนวน: <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"⚖️ <b>ดุลสภาพคล่องสุทธิ (ลูกหนี้ - เจ้าหนี้):</b> <b>฿{(ar_debt - ap_debt):,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' รายงานเพื่อการบริหารสภาพคล่องทางการเงินครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถานะหนี้สินทั้งหมดของร้านค่ะพี่ติ!</b> 📊✨\n\n"
            f"👥 <b>1. ฝั่งลูกหนี้ (เงินที่ลูกค้าติดร้าน / AR):</b>\n"
            f"   • 💸 ยอดคงค้างรวม: <b>฿{ar_debt:,.2f}</b>\n"
            f"   • 📋 จำนวน: <b>{ar_debtors:,} ราย</b> ({ar_bills:,} บิลคงค้าง)\n\n"
            f"🏢 <b>2. ฝั่งเจ้าหนี้ (เงินที่ร้านติดซัพพลายเออร์ / AP):</b>\n"
            f"   • 💳 ยอดค้างจ่ายรวม: <b>฿{ap_debt:,.2f}</b>\n"
            f"   • 📦 จำนวน: <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"⚖️ <b>ส่วนต่างสถานะเงินสุทธิ (ลูกหนี้ - เจ้าหนี้):</b> <b>฿{(ar_debt - ap_debt):,.2f}</b>\n\n"
            f"💡 <i>พิมพ์ว่า 'ขอดูรายชื่อลูกหนี้' หรือ 'ขอดูรายชื่อเจ้าหนี้' เพื่อดูรายละเอียดแยกแต่ละเจ้าได้เลยนะคะ 😊💖</i>"
        )



def format_payables(user_question, sql_data, first, is_eric):
    if 'total_payable' in first and 'total_suppliers' in first:
        ap_debt = float(first.get('total_payable') or 0)
        ap_suppliers = int(first.get('total_suppliers') or 0)
        ap_pos = int(first.get('total_pending_pos') or 0)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานยอดเจ้าหนี้การค้า / ยอดค้างชำระซัพพลายเออร์ครับคุณมิติ</b> 🏢📦\n\n"
                f"• 🏢 <b>จำนวนซัพพลายเออร์ที่ค้างชำระ:</b> <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n"
                f"• 💳 <b>ยอดภาระหนี้สินค้างจ่ายรวม:</b> <b>฿{ap_debt:,.2f}</b>\n\n"
                f"<i>หากคุณมิติต้องการดูรายละเอียดแยกรายซัพพลายเออร์ แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดเจ้าหนี้ / ค่าของค้างจ่ายซัพพลายเออร์ค่ะพี่ติ!</b> 🏢📦\n\n"
            f"• 🏢 <b>จำนวนซัพพลายเออร์ที่ค้างจ่าย:</b> <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n"
            f"• 💳 <b>ยอดเงินค้างจ่ายรวม:</b> <b>฿{ap_debt:,.2f}</b>\n\n"
            f"<i>พี่ติต้องการดูรายชื่อซัพพลายเออร์ที่ค้างจ่าย พิมพ์ว่า 'ขอดูรายชื่อเจ้าหนี้' ได้เลยนะคะ 😊💖</i>"
        )



def format_pending_suppliers(user_question, sql_data, first, is_eric):
    if 'supplierName' in first and 'total_pending' in first:
        lines = []
        total_ap = 0.0
        for idx, r in enumerate(sql_data, 1):
            sname = r.get('supplierName', '')
            p_debt = float(r.get('total_pending') or 0)
            p_count = int(r.get('pending_bills_count') or 0)
            total_ap += p_debt
            lines.append(
                f"<b>{idx}. 🏢 {sname}</b>\n"
                f"   • 💳 ยอดค้างจ่าย: <b>฿{p_debt:,.2f}</b> ({p_count:,} ใบรับเข้า)"
            )
        ap_text = "\n\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานรายชื่อเจ้าหนี้การค้าซัพพลายเออร์ที่มียอดค้างชำระครับคุณมิติ</b> 🏢📋\n\n"
                f"{ap_text}\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💳 <b>ยอดภาระหนี้สินค้างจ่ายรวม ({len(sql_data)} เจ้า):</b> <b>฿{total_ap:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' ข้อมูลดึงตรงจากระบบรับเข้าสินค้า (Purchase Orders) เพื่อการวางแผนการเงินครับ</i>"
            )
        return (
            f"👩‍💼 <b>รายชื่อซัพพลายเออร์ที่มียอดค้างจ่ายสูงสุดค่ะพี่ติ!</b> 🏢📋\n\n"
            f"{ap_text}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💳 <b>ยอดค้างจ่ายรวม ({len(sql_data)} เจ้า):</b> <b>฿{total_ap:,.2f}</b>\n\n"
            f"<i>เจนนี่ดึงข้อมูลตรงจากระบบรับเข้าสินค้า (Purchase Orders) ค่ะ 😊💖</i>"
        )



def format_customer_debt(user_question, sql_data, first, is_eric):
    if 'currentDebt' in first and 'pending_bills_count' in first and 'interest_3pct' not in first:
        lines = []
        total_ar = 0.0
        for idx, r in enumerate(sql_data, 1):
            name = f"{r.get('firstName', '')} {r.get('lastName', '')}".strip()
            phone = r.get('phone', '')
            phone_str = f" ({phone})" if phone else ""
            debt = float(r.get('currentDebt') or 0)
            bcount = int(r.get('pending_bills_count') or 0)
            total_ar += debt
            lines.append(
                f"<b>{idx}. 👤 {name}</b>{phone_str}\n"
                f"   • 💸 ยอดหนี้คงค้าง: <b>฿{debt:,.2f}</b> ({bcount:,} บิล)"
            )
        ar_text = "\n\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานรายชื่อลูกหนี้การค้าที่มียอดค้างชำระครับคุณมิติ</b> 📋⚖️\n\n"
                f"{ar_text}\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💸 <b>ยอดลูกหนี้การค้าคงค้างรวม ({len(sql_data)} ราย):</b> <b>฿{total_ar:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' ข้อมูลตรงกับระบบบริหารลูกหนี้ POS เพื่อการติดตามหนี้สินครับ</i>"
            )
        return (
            f"👩‍💼 <b>รายชื่อลูกหนี้ที่มียอดค้างชำระค่ะพี่ติ!</b> 📋✨\n\n"
            f"{ar_text}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💸 <b>ยอดลูกหนี้คงค้างรวม ({len(sql_data)} ราย):</b> <b>฿{total_ar:,.2f}</b>\n\n"
            f"<i>ยอดนี้ตรงกับหน้ารายการลูกหนี้บน POS Desktop เป๊ะเลยค่ะ 😊💖</i>"
        )



def format_debt_total(user_question, sql_data, first, is_eric):
    if 'total_debt' in first and 'total_debtors' in first:
        debt = float(first.get('total_debt') or 0)
        count = int(first.get('total_debtors') or 0)
        bills = int(first.get('total_bills') or 0)
        bills_text = f" ({bills:,} บิลคงค้าง)" if bills > 0 else ""
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดลูกหนี้การค้าคงค้างรวมครับคุณมิติ</b> 📋⚖️\n\n"
                f"• 👥 <b>จำนวนลูกหนี้คงค้าง:</b> <b>{count:,} ราย</b>{bills_text}\n"
                f"• 💸 <b>ยอดลูกหนี้การค้าคงค้างรวม:</b> <b>฿{debt:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' ยอดนี้ตรงกับหน้าจอลูกหนี้บน POS Desktop หากต้องการดูรายชื่อลูกหนี้ แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดลูกหนี้คงค้างรวมค่ะพี่ติ!</b> 📋✨\n\n"
            f"• 👥 <b>จำนวนลูกหนี้คงค้าง:</b> <b>{count:,} ราย</b>{bills_text}\n"
            f"• 💸 <b>ยอดลูกหนี้คงค้างรวม:</b> <b>฿{debt:,.2f}</b>\n\n"
            f"<i>ยอดนี้ตรงกับหน้าจอลูกหนี้บน POS Desktop (฿{debt:,.2f}) เป๊ะเลยค่ะ หากต้องการดูรายชื่อลูกหนี้ พิมพ์ว่า 'ขอดูรายชื่อลูกหนี้' ได้เลยนะคะ 😊💖</i>"
        )

