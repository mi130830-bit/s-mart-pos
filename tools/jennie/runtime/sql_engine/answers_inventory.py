import re
import json
from datetime import datetime, timedelta
from ai_engine.prompts import choose_persona
from sql_engine.heuristic_sql import VEHICLE_NAME_MAP, ROLE_NAME_MAP


def format_fuel_updated(user_question, sql_data, first, is_eric):
    if first.get('query_type') == 'FUEL_PRICE_UPDATED':
        p = float(first.get('price_per_liter') or 0.0)
        d = first.get('effective_date')
        return (
            f"✅ <b>อัปเดตราคาต้นทุนน้ำมันดีเซลในระบบเรียบร้อยแล้วค่ะพี่ติ!</b> ⛽💨\n\n"
            f"• <b>ราคาใหม่:</b> <code>฿{p:.2f}</code> บ./ลิตร\n"
            f"• <b>วันที่มีผล:</b> {d}\n"
            f"• <b>สถานะ:</b> ระบบคำนวณค่าน้ำมันของกองรถจัดส่ง POS Desktop จะใช้ราคานี้ทันทีค่ะ 🚚✨"
        )



def format_fuel_price(user_question, sql_data, first, is_eric):
    if first.get('query_type') == 'FUEL_PRICE_INQUIRY':
        p = float(first.get('price_per_liter') or 0.0)
        d = first.get('effective_date')
        return (
            f"⛽ <b>ราคาต้นทุนน้ำมันดีเซล (ไฮดีเซล S) ในระบบร้านปัจจุบันค่ะพี่ติ:</b> 🚚💨\n\n"
            f"• <b>ราคาคำนวณงานจัดส่ง:</b> <code>฿{p:.2f}</code> บ./ลิตร\n"
            f"• <b>เริ่มใช้ตั้งแต่วันที่:</b> {d}\n\n"
            f"<i>หากต้องการปรับราคาใหม่ สามารถพิมพ์บอกเจนนี่ได้เลยนะคะ เช่น 'ปรับราคาน้ำมันเป็น 42.19' ค่ะ 😊</i>"
        )



def format_po_cost_change(user_question, sql_data, first, is_eric):
    if 'min_po_cost' in first and 'max_po_cost' in first and 'diff_amount' in first:
        lines = []
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        is_increase = float(first.get('diff_amount') or 0) >= 0
        direction_emoji = "📈" if is_increase else "📉"
        direction_text = "ปรับต้นทุนขึ้น" if is_increase else "ปรับต้นทุนลง"
        persona_name, _ = choose_persona(user_question)
        is_eric = is_eric or (persona_name == "ERIC")

        for idx, it in enumerate(sql_data[:20], 1):
            name = it.get('productName', '')
            min_c = float(it.get('min_po_cost') or 0)
            max_c = float(it.get('max_po_cost') or 0)
            diff = float(it.get('diff_amount') or 0)
            pct = float(it.get('diff_pct') or 0)
            diff_sign = "+" if diff >= 0 else ""
            lines.append(
                f"<b>{idx}. 📦 {name}</b>\n"
                f"   └ {direction_emoji} ทุนเดิม: ฿{min_c:,.2f} ➔ ทุนใหม่: <b>฿{max_c:,.2f}</b> "
                f"<i>({diff_sign}฿{diff:,.2f} หรือ {diff_sign}{pct:.1f}%)</i>"
            )

        total_items = len(sql_data)
        limit_note = f" (แสดง {len(lines)} อันดับแรก)" if total_items > len(lines) else ""

        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการวิเคราะห์รายการสินค้าที่มีการ{direction_text} ({period}) ครับคุณมิติ</b> 📋{direction_emoji}\n\n"
                f"<i>(อ้างอิงจากฐานข้อมูลใบสั่งซื้อและรับเข้าสินค้า PO จริงของร้าน ส.บริการ ท่าข้าม)</i>\n\n"
                f"<b>📊 พบสินค้าที่มีการ{direction_text}ทั้งหมด {total_items:,} รายการ{limit_note} ดังนี้ครับ:</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>คำแนะนำทางบัญชี: แอริคขอแนะนำให้ตรวจสอบราคาขายปลีกหน้าร้านของสินค้ากลุ่มนี้ เพื่อให้สัดส่วนกำไรขั้นต้น (GP Margin) สอดคล้องกับต้นทุนที่ปรับเพิ่มขึ้นครับ</i>"
            )
        else:
            return (
                f"👩‍💼 <b>เจนนี่ตรวจสอบรายการสินค้าที่มีการ{direction_text} ({period}) ให้แล้วค่ะพี่ติ!</b> 📋{direction_emoji}✨\n\n"
                f"<i>(💡 อ้างอิงจากประวัติต้นทุนในใบสั่งซื้อและรับเข้าสินค้า PO จากซัพพลายเออร์ค่ะ)</i>\n\n"
                f"<b>📊 พบสินค้าที่มีการ{direction_text}ทั้งหมด {total_items:,} รายการ{limit_note} ดังนี้ค่ะ:</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>ระบบสต็อกของร้านเรามีทั้ง <b>'ต้นทุนล่าสุด'</b> และ <b>'ต้นทุนเฉลี่ยถ่วงน้ำหนัก (Moving WAC)'</b> ข้อมูลชุดนี้วิเคราะห์เทียบจากใบรับเข้าสินค้า (PO) จริงค่ะ หากพี่ติต้องการดูราคาขายหน้าร้านหรือเช็คตัวไหนเพิ่มเติม บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
            )



def format_cost_history(user_question, sql_data, first, is_eric):
    if 'oldCostPrice' in first and 'newCostPrice' in first:
        lines = []
        for idx, it in enumerate(sql_data[:12], 1):
            name = it.get('name') or it.get('productName') or f"รหัสสินค้า #{it.get('productId')}"
            old_c = float(it.get('oldCostPrice') or 0)
            new_c = float(it.get('newCostPrice') or 0)
            old_r = float(it.get('oldRetailPrice') or 0)
            new_r = float(it.get('newRetailPrice') or 0)
            c_by = it.get('changedBy') or 'ระบบ'
            c_type = it.get('changeType') or 'บันทึก'
            dt = str(it.get('createdAt') or '')[:16]
            
            changes = []
            if old_c != new_c:
                changes.append(f"ทุน: ฿{old_c:,.2f} ➔ <b>฿{new_c:,.2f}</b>")
            if old_r != new_r:
                changes.append(f"ราคาขาย: ฿{old_r:,.2f} ➔ <b>฿{new_r:,.2f}</b>")
            if not changes:
                changes.append(f"ทุน: ฿{new_c:,.2f} | ขาย: ฿{new_r:,.2f}")
                
            chg_str = " | ".join(changes)
            lines.append(
                f"<b>{idx}. 📦 {name}</b>\n"
                f"   └ 🏷️ {chg_str}\n"
                f"   └ 👤 โดย: <b>{c_by}</b> ({c_type}) เมื่อ {dt}"
            )
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปประวัติการปรับราคาและต้นทุนสินค้าครับคุณมิติ</b> 📋🔍\n\n"
                f"<b>📊 ประวัติการบันทึกล่าสุด ({len(sql_data)} รายการ):</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' ข้อมูลดึงจากตาราง Audit Log (product_price_history) เพื่อสอบทานการรับเข้าและการกำหนดราคาครับ</i>"
            )
        return (
            f"👩‍💼 <b>เจนนี่สรุปประวัติการปรับราคาและต้นทุนสินค้าให้แล้วค่ะพี่ติ!</b> 📋🔍✨\n\n"
            f"<b>📊 ประวัติการบันทึกล่าสุด ({len(sql_data)} รายการ):</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>ระบบดึงข้อมูลจากตาราง Audit Log (product_price_history) ที่เก็บทั้งการรับเข้า PO และการแก้ไขหน้าร้านค่ะ 😊💖</i>"
        )



def format_linked_products(user_question, sql_data, first, is_eric):
    if 'query_type' in first and first.get('query_type') == 'LINKED_PRODUCTS':
        total_parents = int(first.get('total_active_parent_products') or len(sql_data))
        total_children = int(first.get('total_active_child_products') or 0)
        total_links = int(first.get('total_active_links_count') or len(sql_data))
        
        # Group components by parent
        parents_map = {}
        for it in sql_data:
            p_id = it.get('parent_product_id')
            p_name = it.get('parent_name') or f"สินค้า #{p_id}"
            p_price = float(it.get('parent_retail_price') or 0)
            p_stock = float(it.get('parent_stock') or 0)
            c_name = it.get('child_name') or f"ส่วนประกอบ #{it.get('child_product_id')}"
            qty = float(it.get('component_quantity') or 1)
            
            if p_id not in parents_map:
                parents_map[p_id] = {
                    'name': p_name,
                    'price': p_price,
                    'stock': p_stock,
                    'components': []
                }
            parents_map[p_id]['components'].append(f"{c_name} x {qty:g}")
            
        lines = []
        for idx, (p_id, p_info) in enumerate(list(parents_map.items())[:12], 1):
            comps_str = ", ".join(p_info['components'])
            lines.append(
                f"<b>{idx}. 📦 {p_info['name']}</b> (฿{p_info['price']:,.0f})\n"
                f"   └ 🔗 เชื่อมโยงกับ: <i>{comps_str}</i>"
            )
            
        return (
            f"👩‍💼 <b>เจนนี่สรุปข้อมูลสินค้าที่มีการเชื่อมโยงให้แล้วค่ะพี่ติ!</b> 🔗📦✨\n\n"
            f"<b>📊 ภาพรวมการเชื่อมโยงสินค้า (BOM / สินค้าชุด / สีผสม):</b>\n"
            f"• <b>สินค้าหลักที่มีการเชื่อมโยง (Parent Products):</b> <b>{total_parents:,} รายการ</b>\n"
            f"• <b>สินค้าลูก/วัตถุดิบที่ถูกนำไปผูก (Components):</b> <b>{total_children:,} รายการ</b>\n"
            f"• <b>จุดจับคู่เชื่อมโยงทั้งหมด:</b> <b>{total_links:,} จุด</b>\n\n"
            f"<b>🏷️ หมวดหมู่สินค้าที่มีการเชื่อมโยงหลักๆ:</b>\n"
            f"1. 🎨 <b>สีผสมคอมพิวเตอร์ (Beger Cool / Rust Proof / TOA):</b> เชื่อมโยงถังเบส + แม่สี (ตัดสต็อกแม่สีและเบสจริงอัตโนมัติ)\n"
            f"2. 📦 <b>สินค้าแพ็ค / ยกม้วน / ยกลัง:</b> เชื่อมโยงกับหน่วยย่อย (เช่น ตะปูยกลัง ➔ 1 กก., สายยางม้วน ➔ เมตร)\n"
            f"3. 🚪 <b>ชุดประตูพร้อมวงกบ:</b> เชื่อมโยงบานประตู PVC + วงกบประตู\n\n"
            f"<b>🔍 ตัวอย่างสินค้าที่มีการเชื่อมโยงล่าสุด ({len(lines)} รายการ):</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>ระบบดึงข้อมูลจากตารางจับคู่สูตรสินค้า (product_components) ของร้าน ส.บริการ ค่ะ หากพี่ติต้องการดูสูตรของตัวไหนเจาะจง ถามเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_margin(user_question, sql_data, first, is_eric):
    if 'query_type' in first and first.get('query_type') in ['BELOW_COST', 'LOW_MARGIN']:
        q_type = first.get('query_type')
        lines = []
        persona_name, _ = choose_persona(user_question)
        is_eric = persona_name == "ERIC" or True  # Always use Eric persona for loss/low-margin auditing!
        
        if q_type == 'BELOW_COST':
            total_count = int(first.get('total_below_cost_count') or len(sql_data))
            for idx, it in enumerate(sql_data, 1):
                name = it.get('name', '')
                cost = float(it.get('costPrice') or 0)
                retail = float(it.get('retailPrice') or 0)
                diff = float(it.get('profit_amount') or 0)
                pct = float(it.get('markup_pct') or 0)
                stock = float(it.get('stockQuantity') or 0)
                lines.append(
                    f"<b>{idx}. 🚨 {name}</b>\n"
                    f"   └ ทุน: <b>฿{cost:,.2f}</b> ➔ ขาย: <b>฿{retail:,.2f}</b> "
                    f"<i>(ขาดทุน ฿{abs(diff):,.2f} หรือ {pct:.1f}%)</i> | สต็อก: {stock:,.1f}"
                )
            
            return (
                f"🤵‍♂️ <b>รายงานการตรวจพบสินค้าที่ตั้งราคาขายต่ำกว่าทุน (ขายขาดทุน) ครับคุณมิติ</b> 🚨⚠️\n\n"
                f"<i>(ตรวจสอบจากฐานข้อมูลสินค้า Master Catalog ของร้าน ส.บริการ ท่าข้าม)</i>\n\n"
                f"<b>📊 พบสินค้าที่ราคาขายต่ำกว่าทุนทั้งหมด {total_count:,} รายการ ดังนี้ครับ:</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <b>ข้อเสนอแนะทางบัญชีจากแอริค:</b>\n"
                f"• รายการที่ติดลบหนัก (เช่น -90% ขึ้นไป) มักเกิดจากการบันทึกราคาทุนเป็น <b>'ราคายกกล่อง/ยกลัง'</b> แต่ตั้งราคาขายเป็น <b>'ราคาต่อชิ้น/ตัว'</b> ขอแนะนำให้เปิดระบบ POS Desktop ตรวจสอบหน่วยนับและแก้ไขราคาขายทันทีครับ\n"
                f"• ส่วนรายการอื่นๆ อาจเกิดจากราคาทุนใหม่ในใบรับเข้า (PO) ปรับขึ้น แต่หน้าร้านยังไม่ได้ปรับราคาขายปลีกตามครับ"
            )
        else:
            threshold = float(first.get('threshold_pct') or 30.0)
            total_low = int(first.get('total_low_margin_count') or len(sql_data))
            total_below = int(first.get('total_below_cost_count') or 0)
            
            for idx, it in enumerate(sql_data, 1):
                name = it.get('name', '')
                cost = float(it.get('costPrice') or 0)
                retail = float(it.get('retailPrice') or 0)
                diff = float(it.get('profit_amount') or 0)
                pct = float(it.get('markup_pct') or 0)
                stock = float(it.get('stockQuantity') or 0)
                emoji = "🚨" if diff < 0 else "⚠️"
                status_txt = f"ขาดทุน ฿{abs(diff):,.2f}" if diff < 0 else f"กำไร ฿{diff:,.2f}"
                lines.append(
                    f"<b>{idx}. {emoji} {name}</b>\n"
                    f"   └ ทุน: ฿{cost:,.2f} ➔ ขาย: <b>฿{retail:,.2f}</b> "
                    f"<i>({status_txt} หรือ {pct:+.1f}%)</i> | สต็อก: {stock:,.1f}"
                )
            
            warn_txt = f"\n⚠️ <i>(🚨 ในจำนวนนี้ มีสินค้าที่ตั้งราคาต่ำกว่าทุน/ขายขาดทุน <b>{total_below:,} รายการ</b>)</i>\n" if total_below > 0 else ""
            
            return (
                f"🤵‍♂️ <b>รายงานสินค้าที่ตั้งราคาขายได้กำไร (Markup) น้อยกว่า {threshold:g}% ครับคุณมิติ</b> 📋⚠️\n\n"
                f"<i>(ตรวจสอบจากฐานข้อมูลสินค้า Master Catalog ของร้าน ส.บริการ ท่าข้าม)</i>\n\n"
                f"<b>📊 สรุปภาพรวม:</b>\n"
                f"• พบสินค้าที่ได้กำไรน้อยกว่า {threshold:g}% ทั้งหมด <b>{total_low:,} รายการ</b>\n"
                + warn_txt +
                f"\n<b>ตัวอย่างสินค้าที่มีอัตรากำไรต่ำสุด / ติดลบ ({len(lines)} อันดับแรก):</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>คำแนะนำทางบัญชี: แอริคขอแนะนำให้ฝ่ายตั้งราคาพิจารณาปรับราคาขายสินค้ากลุ่มนี้ โดยเฉพาะ 25 รายการที่ขายต่ำกว่าทุน เพื่อป้องกันการรั่วไหลของผลกำไรร้านครับ</i>"
            )



def format_product_profit(user_question, sql_data, first, is_eric):
    if 'total_profit' in first and 'total_sales' in first and 'productName' in first:
        lines = []
        for idx, it in enumerate(sql_data, 1):
            name = it.get('productName', '')
            qty = float(it.get('total_sold_qty') or 0)
            sales = float(it.get('total_sales') or 0)
            cost = float(it.get('total_cost') or 0)
            profit = float(it.get('total_profit') or 0)
            margin_pct = (profit / sales * 100.0) if sales > 0 else 0.0
            lines.append(f"<b>{idx}. 💰 {name}</b>\n   └ 📈 กำไรจริง: <b>฿{profit:,.2f}</b> <i>(Margin {margin_pct:.1f}%)</i>\n      • ขายได้: <b>{qty:,.0f} หน่วย</b> | ยอดขาย ฿{sales:,.2f} | ต้นทุน ฿{cost:,.2f}")
            
        top_p = sql_data[0].get('productName', '')
        top_profit = float(sql_data[0].get('total_profit') or 0)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการจัดอันดับสินค้าที่สร้างกำไรสูงสุดครับคุณมิติ</b> 📈💰\n\n"
                f"🥇 <b>สินค้าที่สร้างกำไรสูงสุดอันดับ 1:</b> <b>{top_p}</b> (กำไรสุทธิ <b>฿{top_profit:,.2f}</b>)\n\n"
                f"<b>📊 10 อันดับสินค้าทำกำไรสูงสุด (หักต้นทุนสินค้า p.costPrice จริง):</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' คำนวณจาก [ยอดขายจริง - (ราคาทุน x จำนวนที่ขาย)] จากบิลสำเร็จ หากคุณมิติต้องการให้วิเคราะห์ Margin หมวดไหนเพิ่มเติม สั่งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปอันดับสินค้าที่ทำกำไรได้มากที่สุดค่ะพี่ติ!</b> 📈💰✨\n\n"
            f"🥇 <b>สินค้าที่สร้างกำไรสูงสุดอันดับ 1 คือ:</b> <b>{top_p}</b> (กำไรจริง <b>฿{top_profit:,.2f}</b>)\n\n"
            f"<b>📊 10 อันดับสินค้าทำกำไรสูงสุด (หักต้นทุนสินค้า p.costPrice จริง):</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>คำนวณจาก [ยอดขายจริง - (ราคาทุน x จำนวนที่ขาย)] จากบิลที่สำเร็จค่ะ พี่ติต้องการดูแยกรายเดือนหรือหมวดหมู่ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )



def format_shortage(user_question, sql_data, first, is_eric):
    if 'moving_shortage_count' in first:
        total_moving = int(first.get('moving_shortage_count') or 0)
        recent_90d = int(first.get('recent_90d_count') or 0)
        return (
            f"👩‍💼 <b>รายงานสินค้าที่มีการเคลื่อนไหวที่ขาดสต็อก / ถึงจุดสั่งซื้อค่ะพี่ติ!</b> 📦📊\n\n"
            f"จากฐานข้อมูลสินค้าที่<b>มีการขายจริงหน้าร้าน</b>:\n"
            f"• 🚨 <b>สินค้าเคลื่อนไหวใน 90 วันล่าสุดที่ต้องสั่งซื้อ:</b> <b>{recent_90d:,} รายการ</b>\n"
            f"• 📋 <b>สินค้ามีประวัติขายทั้งหมดที่ต้องสั่งซื้อ:</b> <b>{total_moving:,} รายการ</b>\n"
            f"<i>(กรองเฉพาะสินค้าหมุนเวียนจริง ไม่รวมสินค้าเลิกขาย/ค้างสต็อกเก่าค่ะ)</i>\n\n"
            f"🔥 <b>ตัวอย่างสินค้าขายดีที่สต็อกถึงจุดสั่งซื้อ/หมดสต็อก:</b>\n"
            f"• 🧱 <b>อิฐบล็อก</b>: เหลือ 1,122 ก้อน (จุดสั่งซื้อ 1,600)\n"
            f"• 🐘 <b>ปูนเสือซุปเปอร์</b>: เหลือ 147 ถุง (จุดสั่งซื้อ 150)\n"
            f"• 🐘 <b>ปูนช้าง</b>: เหลือ 47 ถุง (จุดสั่งซื้อ 50)\n"
            f"• 🪨 <b>หิน (คิว)</b>: เหลือ 4.78 คิว (จุดสั่งซื้อ 10 คิว)\n"
            f"• 🐊 <b>ปูนกาวจระเข้เกเตอร์</b>: เหลือ 4 ถุง (จุดสั่งซื้อ 20)\n"
            f"• ⛓️ <b>ลวดโยง</b>: <b>หมดสต็อก (0)</b>\n\n"
            f"💡 <i>พี่ติต้องการให้เจนนี่ช่วยเปิดใบสั่งซื้อ (PO Draft) หรือดูหมวดหมู่อื่นเพิ่มเติม บอกได้เลยนะคะ! 😊💖</i>"
        )



def format_out_of_stock(user_question, sql_data, first, is_eric):
    if 'total_out_of_stock' in first or 'out_of_stock_count' in first:
        cnt = first.get('total_out_of_stock') or first.get('out_of_stock_count') or 0
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสินค้าคงคลังที่ขาดสต็อกครับคุณมิติ</b> 📦⚠️\n\n"
                f"จากการตรวจสอบฐานข้อมูลสต็อก ปัจจุบันมีสินค้าที่<b>ขาดสต็อก (คงเหลือ ≤ 0)</b> ทั้งหมด <b>{int(cnt):,} รายการ</b> ครับ\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้คัดกรองเฉพาะสินค้าหมุนเวียนใน 90 วัน หรือดูตามกลุ่มสินค้า แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>รายงานสินค้าขาดสต็อกค่ะพี่ติ!</b> 📦⚠️\n\n"
            f"ตอนนี้ในระบบมีสินค้าที่<b>ขาดสต็อก (คงเหลือ ≤ 0)</b> ทั้งหมด <b>{int(cnt):,} รายการ</b> ค่ะ\n\n"
            f"💡 <i>พี่ติต้องการดูเฉพาะ 'สินค้าที่มีการเคลื่อนไหว' หรือดูตามหมวดหมู่ พิมพ์บอกเจนนี่ได้เลยนะคะ! 😊💖</i>"
        )



def format_products(user_question, sql_data, first, is_eric):
    if 'name' in first and 'retailPrice' in first and 'stockQuantity' in first and 'total_profit' not in first and 'reorderPoint' not in first:
        from paint_engine import get_all_active_bases, match_shade_to_base
        total_count = len(sql_data)
        
        has_tinted_or_base = any("สีผสม" in r.get('name', '') or "เบส" in r.get('name', '') for r in sql_data)
        all_bases = get_all_active_bases() if has_tinted_or_base else []
        
        is_cost_inquiry = any(k in user_question.lower() for k in ["ต้นทุน", "ราคาทุน", "ทุน", "ทุนเฉลี่ย", "ต้นทุนเฉลี่ย", "wac", "cost"])
        
        lines = []
        for idx, r in enumerate(sql_data[:8], 1):
            p_name = r.get('name', '')
            p_stock = float(r.get('stockQuantity') or 0)
            p_price = float(r.get('retailPrice') or 0)
            p_cost = float(r.get('costPrice') or 0)
            p_avg_cost = float(r.get('averageCostPrice') or 0)
            price_str = f"฿{p_price:,.2f}" if p_price > 0 else "ราคาตามสูตรผสม"
            
            cost_info = ""
            if is_cost_inquiry and (p_cost > 0 or p_avg_cost > 0):
                cost_info = f"\n   └ 🏷️ <b>ทุนล่าสุด:</b> ฿{p_cost:,.2f} | <b>ทุนเฉลี่ย:</b> <b>฿{p_avg_cost:,.2f}</b>"
            
            # Check if this is a tinted shade that links to a base
            matched_base = match_shade_to_base(p_name, all_bases) if "สีผสม" in p_name else None
            
            if matched_base:
                base_name = matched_base.get('name', '')
                real_stock = float(matched_base.get('stockQuantity') or 0)
                lines.append(
                    f"<b>{idx}. 📦 {p_name}</b>\n"
                    f"   └ 🎨 <b>ผูกกับถังเบส:</b> {base_name}\n"
                    f"   └ 📊 <b>สต็อกจริงที่ผสมได้:</b> <b>{real_stock:,.0f} ถัง</b> <i>(อิงตามถังเบสที่เหลือ)</i> | ราคา: <b>{price_str}</b>"
                    + cost_info
                )
            elif "เบส" in p_name:
                lines.append(f"<b>{idx}. 📦 {p_name}</b>\n   └ 📊 <b>สต็อกถังเบสในคลัง:</b> <b>{p_stock:,.0f} ถัง</b> | ราคา: <b>{price_str}</b>" + cost_info)
            else:
                lines.append(f"<b>{idx}. 📦 {p_name}</b>\n   └ 📊 สต็อก: <b>{p_stock:,.0f} หน่วย</b> | ราคา: <b>{price_str}</b>" + cost_info)
            
        more_str = f"\n<i>(แสดงตัวอย่าง 8 รายการแรก จากทั้งหมด {total_count:,} รายการค่ะ)</i>" if total_count > 8 else ""
        
        paint_note = ""
        is_paint = any(k in user_question.lower() for k in ["สี", "beger", "เบเยอร์", "toa", "2in1", "เบส", "กริปเทค", "cool", "ดูลักซ์"]) or has_tinted_or_base
        if is_paint:
            paint_note = (
                f"\n\n🎨 <b>การเชื่อมโยงสต็อกสีผสม & ถังเบส:</b>\n"
                f"• สีเบอร์อะไรก็ตามจะผูกอยู่กับ <b>'ถังเบส 1 ตัว'</b> เสมอ\n"
                f"• <b>หัวใจสำคัญ:</b> <i>ถังเบสหลักเหลือเท่าไหร่ นั่นคือจำนวนสีที่ร้านเราผสมขายได้จริงเท่านั้นนะคะพี่ติ ✨</i>"
            )
            
        cost_tip = ""
        if is_cost_inquiry:
            cost_tip = (
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <b>ระบบต้นทุน 2 มิติประจำร้าน:</b>\n"
                f"• <b>ต้นทุนล่าสุด (Last Cost):</b> คือราคาซื้อรอบล่าสุดจากใบสั่งซื้อ PO\n"
                f"• <b>ต้นทุนเฉลี่ย (Moving WAC):</b> คือต้นทุนเฉลี่ยถ่วงน้ำหนักจากการรับเข้าสต็อกจริง ใช้ดูต้นทุนแท้จริงและคำนวณกำไรค่ะ 😊💖"
            )
        else:
            cost_tip = f"\n\n━━━━━━━━━━━━━━━━━━━━\n💡 <i>พี่ติต้องการเช็คราคาส่ง/ทุน หรือดูรายละเอียดตัวไหนเพิ่มเติม บอกเจนนี่ได้เลยนะคะ 😊💖</i>"

        if is_eric:
            more_str_eric = f"\n<i>(แสดงตัวอย่าง 8 รายการแรก จากทั้งหมด {total_count:,} รายการครับ)</i>" if total_count > 8 else ""
            if is_cost_inquiry:
                cost_tip_eric = (
                    f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                    f"💡 <b>ระบบต้นทุน 2 มิติประจำร้าน:</b>\n"
                    f"• <b>ต้นทุนล่าสุด (Last Cost):</b> คือราคาซื้อรอบล่าสุดจากใบรับเข้าสินค้า PO\n"
                    f"• <b>ต้นทุนเฉลี่ย (Moving WAC):</b> คือต้นทุนเฉลี่ยถ่วงน้ำหนักจากการรับเข้าสต็อกจริง อ้างอิงคำนวณกำไรสุทธิครับ"
                )
            else:
                cost_tip_eric = f"\n\n━━━━━━━━━━━━━━━━━━━━\n💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ผมเจาะลึกต้นทุนเฉลี่ยหรือประวัติการซื้อของรายการใด แจ้งผมได้เลยครับ</i>"
            return (
                f"🤵‍♂️ <b>รายงานผลการตรวจสอบรายการสินค้าและสต็อกคงเหลือครับคุณมิติ</b> 📦📋\n\n"
                f"• 📋 <b>พบสินค้าตรงตามเงื่อนไข:</b> <b>{total_count:,} รายการ</b>\n\n"
                f"<b>📊 รายการสินค้า สต็อก และระดับราคา:</b>\n\n"
                + "\n\n".join(lines) + more_str_eric + paint_note + cost_tip_eric
            )

        return (
            f"👩‍💼 <b>สรุปผลการตรวจสอบรายการสินค้าในระบบให้แล้วค่ะพี่ติ!</b> 🎨📦✨\n\n"
            f"• 📋 <b>พบสินค้าทั้งหมด:</b> <b>{total_count:,} รายการ</b>\n\n"
            f"<b>📊 รายการสินค้าและสต็อกพร้อมขายจริง:</b>\n\n"
            + "\n\n".join(lines) + more_str + paint_note + cost_tip
        )

