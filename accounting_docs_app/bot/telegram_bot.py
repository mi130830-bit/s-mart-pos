"""Standalone Accounting AI Telegram Bot (Dedicated for Receipts/Vouchers/Petty Cash).

Completely separated from Store Jenny (LXC 104).
Workflow:
- Staff submit bills/slips/text in 1-on-1 private chat with @Jadkanbill_bot.
- Admin binds a dedicated Admin Hub Group via /setgroup inside that group.
- When staff clicks "ส่งขออนุมัติ", the bot forwards original bill photo(s) + Eric's audit summary
  + Approve button to the Admin Hub Group (NO draft PDF yet).
- When ADMIN/APPROVER clicks "อนุมัติเลย", the bot marks APPROVED, generates the official B&W PDF
  (with page-break attachments), sends the PDF to the Admin Hub Group, and notifies the staff member.
"""
from __future__ import annotations

import os
import sys
import time
import uuid
from datetime import date
from typing import Any

import telebot
from telebot import types

# Allow running as `python -m bot.telegram_bot` from /opt/accounting_docs
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app.ai_extractor import extract_expense_with_ai
from app.config import settings
from app.db import (
    add_attachment,
    approve_document,
    create_or_update_document,
    docs_cursor,
    get_admin_hub_chat,
    get_all_settings,
    get_approver_telegram_ids,
    get_document_bundle,
    get_petty_cash_status,
    init_schema,
    save_hub_message_ref,
    set_admin_hub_chat,
    sync_slink_user_to_docs,
)
from app.eric_auditor import audit_document
from app.pdf_generator import render_document_pdf
from app.pos_connector import authenticate_slink_user, get_shop_info, is_slink_user_active

DOC_TYPE_LABELS = {
    "RV": "ใบสำคัญรับเงิน (RV)",
    "PV": "ใบสำคัญจ่าย (PV)",
    "SR": "ใบรับรองแทนใบเสร็จ บช.111 (SR)",
    "PC": "ใบสรุปเบิกชดเชยเงินสดย่อย (PC)",
}


def _get_authorized_user(telegram_user_id: int) -> dict[str, Any] | None:
    with docs_cursor() as cur:
        cur.execute(
            "SELECT * FROM docs_users WHERE telegram_user_id = %s AND is_active = 1 LIMIT 1",
            (telegram_user_id,),
        )
        user = cur.fetchone()
    if not user:
        return None
    if user.get("password_hash") == "slink_managed" and not is_slink_user_active(user["username"]):
        return None
    return user


def _format_draft_summary(
    doc: dict[str, Any],
    items: list[dict[str, Any]],
    audit_res: Any,
    ai_advice: str = "",
) -> str:
    doc_type = doc.get("doc_type", "SR")
    label = DOC_TYPE_LABELS.get(doc_type, doc_type)
    lines = [
        f"📄 <b>{label}</b>",
        f"เลขที่: <code>{doc.get('doc_no')}</code> | สถานะ: <b>{doc.get('status')}</b>",
        f"วันที่: {str(doc.get('doc_date'))[:10]}",
    ]
    if doc.get("created_by_name"):
        lines.append(f"ผู้ส่งเรื่อง: {doc['created_by_name']}")
    if doc.get("approved_by_name") and doc.get("status") == "APPROVED":
        lines.append(f"ผู้อนุมัติ: {doc['approved_by_name']}")
    if doc.get("counterparty_name"):
        lines.append(f"คู่สัญญา/ผู้รับเงิน: {doc['counterparty_name']}")
    if doc.get("counterparty_id_card"):
        lines.append(f"เลข ปชช./ภาษี: <code>{doc['counterparty_id_card']}</code>")
    lines.append("")
    lines.append("<b>รายการ:</b>")
    for idx, it in enumerate(items, start=1):
        lines.append(f"  {idx}. {it['description']} — <b>{float(it['net_amount']):,.2f} บ.</b>")
    lines.append(f"\n💰 <b>ยอดสุทธิ: {float(doc.get('net_amount') or 0):,.2f} บาท</b>")

    if ai_advice:
        lines.append(f"\n🤖 <i>คำแนะนำ AI: {ai_advice}</i>")

    if audit_res.errors:
        lines.append("\n🔴 <b>จุดที่แอริคตรวจพบ (ต้องแก้ก่อนอนุมัติ):</b>")
        for f in audit_res.errors:
            lines.append(f"  • {f.message}")
    if audit_res.warnings:
        lines.append("\n🟠 <b>ข้อสังเกตจากคุณแอริค:</b>")
        for f in audit_res.warnings:
            lines.append(f"  • {f.message}")
    if not audit_res.errors and not audit_res.warnings:
        lines.append("\n🟢 <b>คุณแอริคตรวจแล้ว:</b> ข้อมูลครบถ้วนพร้อมอนุมัติครับ")
    return "\n".join(lines)


def _build_markup(doc_id: int, user_role: str, status: str) -> types.InlineKeyboardMarkup:
    """Build inline buttons. PDF button is ONLY shown after APPROVED."""
    kb = types.InlineKeyboardMarkup(row_width=2)
    is_approver = user_role in ("ADMIN", "APPROVER")

    if status == "DRAFT":
        row1 = [types.InlineKeyboardButton("📨 ส่งขออนุมัติ", callback_data=f"submit:{doc_id}")]
        if is_approver:
            row1.append(types.InlineKeyboardButton("✅ อนุมัติเลย", callback_data=f"approve:{doc_id}"))
        kb.add(*row1)
        kb.add(types.InlineKeyboardButton("🌐 เปิดแก้ไขในเว็บ", url=f"{settings.public_base_url}/documents/{doc_id}/edit"))
    elif status == "PENDING_APPROVAL":
        if is_approver:
            kb.add(
                types.InlineKeyboardButton("✅ อนุมัติเลย", callback_data=f"approve:{doc_id}"),
                types.InlineKeyboardButton("🌐 เปิดแก้ไขในเว็บ", url=f"{settings.public_base_url}/documents/{doc_id}/edit"),
            )
        else:
            kb.add(types.InlineKeyboardButton("🌐 เปิดดูในเว็บ", url=f"{settings.public_base_url}/documents/{doc_id}"))
    elif status == "APPROVED":
        kb.add(
            types.InlineKeyboardButton("📄 ส่งไฟล์ PDF อีกครั้ง", callback_data=f"pdf:{doc_id}"),
            types.InlineKeyboardButton("🌐 เปิดดูในเว็บ", url=f"{settings.public_base_url}/documents/{doc_id}"),
        )
    else:
        kb.add(types.InlineKeyboardButton("🌐 เปิดดูในเว็บ", url=f"{settings.public_base_url}/documents/{doc_id}"))
    return kb


def _edit_card_message(
    bot: telebot.TeleBot,
    msg: types.Message,
    new_html: str,
    reply_markup: types.InlineKeyboardMarkup,
) -> None:
    """Safely edit either a photo caption card or a plain text card."""
    try:
        if msg.content_type == "photo":
            bot.edit_message_caption(
                caption=new_html[:950],
                chat_id=msg.chat.id,
                message_id=msg.message_id,
                reply_markup=reply_markup,
            )
        else:
            bot.edit_message_text(
                new_html,
                chat_id=msg.chat.id,
                message_id=msg.message_id,
                reply_markup=reply_markup,
            )
    except Exception:
        pass


def _post_to_admin_hub(
    bot: telebot.TeleBot,
    doc: dict[str, Any],
    atts: list[dict[str, Any]],
    summary_html: str,
    header_html: str,
    *,
    exclude_chat_id: int | None = None,
) -> int | None:
    """Post bill photo(s) + summary card to the configured Admin Hub Group (or fallback to approver DMs)."""
    hub_chat_id, _ = get_admin_hub_chat()
    if hub_chat_id is not None:
        targets = [hub_chat_id]
    else:
        targets = [uid for uid in get_approver_telegram_ids() if uid != exclude_chat_id]

    valid_atts = [a for a in atts if a.get("file_path") and os.path.exists(a["file_path"])]
    full_text = f"{header_html}\n\n{summary_html}"
    markup = _build_markup(doc["id"], "APPROVER", doc["status"])
    hub_msg_id: int | None = None

    for target_chat_id in targets:
        try:
            sent_msg: types.Message
            if valid_atts:
                first_path = valid_atts[0]["file_path"]
                if len(full_text) <= 850:
                    with open(first_path, "rb") as pf:
                        sent_msg = bot.send_photo(
                            target_chat_id,
                            pf,
                            caption=full_text,
                            reply_markup=markup,
                        )
                else:
                    with open(first_path, "rb") as pf:
                        bot.send_photo(
                            target_chat_id,
                            pf,
                            caption=f"🧾 รูปหลักฐานประกอบ <code>{doc['doc_no']}</code>",
                        )
                    sent_msg = bot.send_message(target_chat_id, full_text, reply_markup=markup)
                # Send any additional attached images
                for extra_idx, extra_att in enumerate(valid_atts[1:], start=2):
                    try:
                        with open(extra_att["file_path"], "rb") as epf:
                            bot.send_photo(
                                target_chat_id,
                                epf,
                                caption=f"🧾 รูปหลักฐานเพิ่มเติม #{extra_idx} (<code>{doc['doc_no']}</code>)",
                            )
                    except Exception:
                        pass
            else:
                sent_msg = bot.send_message(target_chat_id, full_text, reply_markup=markup)

            if hub_chat_id is not None and target_chat_id == hub_chat_id:
                hub_msg_id = sent_msg.message_id
                save_hub_message_ref(doc["id"], hub_chat_id, sent_msg.message_id)
        except Exception:
            pass
    return hub_msg_id


def _login_prompt_text(telegram_user_id: int) -> str:
    return (
        "🔐 <b>กรุณาเข้าสู่ระบบด้วยบัญชี S-Link ก่อนใช้งานครับ</b>\n\n"
        "<b>วิธีที่ 1 (ใช้รหัส S-Link ของตัวเอง):</b>\n"
        "พิมพ์: <code>/login ชื่อผู้ใช้ รหัสผ่าน</code>\n"
        "<i>(บอทจะลบข้อความที่มีรหัสผ่านออกจากแชทให้ทันทีเพื่อความปลอดภัย)</i>\n\n"
        "<b>วิธีที่ 2 (ใช้รหัสจับคู่ 6 หลักจากหัวหน้า):</b>\n"
        "พิมพ์: <code>/link รหัส6หลัก</code>\n"
        f"(Telegram ID ของคุณ: <code>{telegram_user_id}</code>)"
    )


def run_bot() -> None:
    if not settings.telegram_bot_token.strip():
        print("TELEGRAM_BOT_TOKEN is empty. Bot is standing by until token is configured in .env.", flush=True)
        while True:
            time.sleep(60)

    init_schema()
    bot = telebot.TeleBot(settings.telegram_bot_token, parse_mode="HTML")

    @bot.message_handler(commands=["start", "help"])
    def handle_start(msg: types.Message) -> None:
        if msg.chat.type != "private":
            hub_id, hub_title = get_admin_hub_chat()
            if hub_id == msg.chat.id:
                bot.reply_to(
                    msg,
                    f"✅ ห้องนี้ (<b>{hub_title or msg.chat.title}</b>) ผูกเป็นห้องรวมบิลคนดูแลเรียบร้อยแล้วครับ\n"
                    "พนักงานส่งบิลผ่านแชทส่วนตัว @Jadkanbill_bot แล้วกด 'ส่งขออนุมัติ' บอทจะส่งมารวมที่นี่ให้อัตโนมัติ",
                )
            else:
                bot.reply_to(
                    msg,
                    "หากต้องการตั้งห้องนี้เป็น <b>ห้องรวมบิลสำหรับคนดูแล</b> ให้ผู้ดูแล (ADMIN) พิมพ์คำสั่ง <code>/setgroup</code> ในห้องนี้ครับ\n"
                    "<i>(ต้องล็อกอินในแชทส่วนตัวกับ @Jadkanbill_bot ก่อนนะครับ)</i>",
                )
            return

        user = _get_authorized_user(msg.from_user.id)
        if not user:
            bot.reply_to(msg, _login_prompt_text(msg.from_user.id))
            return
        bot.reply_to(
            msg,
            f"สวัสดีครับคุณ <b>{user['display_name']}</b> ({user['role']})\n\n"
            "ส่ง <b>รูปบิล / สลิปโอนเงิน</b> หรือ <b>พิมพ์ข้อความรายจ่าย</b> เข้ามาได้เลย เช่น:\n"
            "• <i>\"ค่าปะยางรถส่งของ 250 ร้านลุงแดง ไม่มีบิล\"</i>\n"
            "• <i>\"จ่ายค่าเชื่อมกระบะรถ 3,000 นายสมชาย\"</i>\n\n"
            "คำสั่งเพิ่มเติม:\n"
            "• /pettycash — ดูยอดวงเงินสดย่อยคงเหลือ (1,000 บ.)\n"
            "• /logout — ออกจากระบบบัญชีนี้\n"
            f"• เปิดหน้าเว็บจัดการเอกสาร: {settings.public_base_url}",
        )

    @bot.message_handler(commands=["login"])
    def handle_login(msg: types.Message) -> None:
        # Delete the message containing the password immediately for security
        try:
            bot.delete_message(msg.chat.id, msg.message_id)
        except Exception:
            pass

        if msg.chat.type != "private":
            bot.send_message(
                msg.chat.id,
                "⚠️ เพื่อความปลอดภัย กรุณาพิมพ์ <code>/login</code> ในแชทส่วนตัวกับ @Jadkanbill_bot เท่านั้น ห้ามพิมพ์รหัสผ่านในกลุ่มครับ",
            )
            return

        parts = (msg.text or "").strip().split(maxsplit=2)
        if len(parts) < 3:
            bot.send_message(
                msg.chat.id,
                "กรุณาพิมพ์: <code>/login ชื่อผู้ใช้ รหัสผ่าน</code> (ใช้บัญชีเดียวกับ S-Link ครับ)",
            )
            return

        uname = parts[1].strip()
        pwd = parts[2].strip()
        status, slink_info = authenticate_slink_user(uname, pwd)
        if status == "DISABLED":
            bot.send_message(msg.chat.id, "❌ บัญชี S-Link นี้ถูกปิดใช้งานแล้วครับ")
            return
        if status != "OK" or not slink_info:
            bot.send_message(msg.chat.id, "❌ ชื่อผู้ใช้หรือรหัสผ่าน S-Link ไม่ถูกต้อง กรุณาลองใหม่ครับ")
            return

        docs_user = sync_slink_user_to_docs(slink_info)
        with docs_cursor(commit=True) as cur:
            cur.execute("UPDATE docs_users SET telegram_user_id=NULL, telegram_username='' WHERE telegram_user_id=%s", (msg.from_user.id,))
            cur.execute(
                """
                UPDATE docs_users
                SET telegram_user_id=%s, telegram_username=%s, telegram_pair_code=NULL
                WHERE id=%s
                """,
                (msg.from_user.id, msg.from_user.username or "", docs_user["id"]),
            )

        bot.send_message(
            msg.chat.id,
            f"✅ เข้าสู่ระบบสำเร็จ! ยินดีต้อนรับคุณ <b>{docs_user['display_name']}</b> ({docs_user['role']})\n"
            "<i>(บอทลบข้อความรหัสผ่านของคุณเรียบร้อยแล้ว)</i>\n\n"
            "ตอนนี้สามารถส่งรูปบิล/สลิป หรือพิมพ์รายการจ่ายเข้ามาในแชทนี้ได้เลยครับ",
        )

    @bot.message_handler(commands=["logout"])
    def handle_logout(msg: types.Message) -> None:
        with docs_cursor(commit=True) as cur:
            cur.execute("UPDATE docs_users SET telegram_user_id=NULL, telegram_username='' WHERE telegram_user_id=%s", (msg.from_user.id,))
        bot.reply_to(msg, "👋 ออกจากระบบเรียบร้อยแล้ว หากต้องการใช้งานใหม่พิมพ์ <code>/login ชื่อผู้ใช้ รหัสผ่าน</code> ในแชทส่วนตัวครับ")

    @bot.message_handler(commands=["link"])
    def handle_link(msg: types.Message) -> None:
        if msg.chat.type != "private":
            bot.reply_to(msg, "กรุณาพิมพ์คำสั่ง <code>/link</code> ในแชทส่วนตัวกับ @Jadkanbill_bot ครับ")
            return
        parts = (msg.text or "").strip().split()
        if len(parts) < 2:
            bot.reply_to(msg, "กรุณาพิมพ์รหัสจับคู่ เช่น <code>/link 123456</code>")
            return
        code = parts[1].strip()
        with docs_cursor(commit=True) as cur:
            cur.execute(
                "SELECT * FROM docs_users WHERE telegram_pair_code = %s AND is_active = 1 LIMIT 1",
                (code,),
            )
            target = cur.fetchone()
            if not target:
                bot.reply_to(msg, "❌ ไม่พบรหัสจับคู่นี้ หรือรหัสหมดอายุแล้วครับ")
                return
            cur.execute("UPDATE docs_users SET telegram_user_id=NULL, telegram_username='' WHERE telegram_user_id=%s", (msg.from_user.id,))
            cur.execute(
                """
                UPDATE docs_users
                SET telegram_user_id = %s,
                    telegram_username = %s,
                    telegram_pair_code = NULL
                WHERE id = %s
                """,
                (msg.from_user.id, msg.from_user.username or "", target["id"]),
            )
        bot.reply_to(
            msg,
            f"✅ เชื่อมบัญชีสำเร็จ! ยินดีต้อนรับคุณ <b>{target['display_name']}</b> ({target['role']})\n"
            "ตอนนี้สามารถส่งรูปบิลหรือพิมพ์รายการจ่ายเข้ามาในแชทนี้ได้เลยครับ",
        )

    @bot.message_handler(commands=["setgroup"])
    def handle_setgroup(msg: types.Message) -> None:
        if msg.chat.type == "private":
            bot.reply_to(
                msg,
                "คำสั่ง <code>/setgroup</code> ต้องไปพิมพ์ใน <b>ห้องกลุ่ม Telegram</b> ที่สร้างไว้สำหรับคนดูแลครับ\n"
                "(สร้างกลุ่ม -> ดึง @Jadkanbill_bot เข้ากลุ่ม -> พิมพ์ /setgroup ในกลุ่มนั้น)",
            )
            return

        user = _get_authorized_user(msg.from_user.id)
        if not user:
            bot.reply_to(
                msg,
                "กรุณาทักแชทส่วนตัวกับ @Jadkanbill_bot พิมพ์ <code>/login ชื่อผู้ใช้ รหัสผ่าน</code> เพื่อยืนยันตัวตนก่อนพิมพ์ <code>/setgroup</code> ในกลุ่มครับ",
            )
            return
        if user["role"] != "ADMIN":
            bot.reply_to(msg, "❌ เฉพาะผู้ดูแลระบบ (ADMIN) เท่านั้นที่ผูกห้องกลุ่มคนดูแลได้ครับ")
            return

        title = msg.chat.title or "ห้องรวมบิลคนดูแล"
        set_admin_hub_chat(msg.chat.id, title)
        bot.reply_to(
            msg,
            f"✅ ตั้งค่าห้อง <b>「{title}」</b> เป็นห้องรวมบิลสำหรับคนดูแลเรียบร้อยแล้วครับ!\n\n"
            "• พนักงานส่งบิลในแชทส่วนตัว @Jadkanbill_bot แล้วกด <b>📨 ส่งขออนุมัติ</b> -> บอทจะส่งรูปบิล + ผลตรวจคุณแอริคเข้าห้องนี้\n"
            "• พี่ติหรือคุณกิ๊กกด <b>✅ อนุมัติเลย</b> ในห้องนี้ -> บอทจะสร้างไฟล์ <b>PDF ขาว-ดำฉบับจริง</b> ส่งลงห้องนี้ทันทีครับ",
        )

    @bot.message_handler(commands=["unsetgroup"])
    def handle_unsetgroup(msg: types.Message) -> None:
        user = _get_authorized_user(msg.from_user.id)
        if not user or user["role"] != "ADMIN":
            bot.reply_to(msg, "❌ เฉพาะผู้ดูแลระบบ (ADMIN) เท่านั้นที่ยกเลิกห้องกลุ่มคนดูแลได้ครับ")
            return
        set_admin_hub_chat(None)
        bot.reply_to(msg, "✅ ยกเลิกการผูกห้องกลุ่มคนดูแลเรียบร้อยแล้วครับ")

    @bot.message_handler(commands=["pettycash"])
    def handle_pettycash(msg: types.Message) -> None:
        user = _get_authorized_user(msg.from_user.id)
        if not user:
            if msg.chat.type == "private":
                bot.reply_to(msg, _login_prompt_text(msg.from_user.id))
            else:
                bot.reply_to(msg, "กรุณาล็อกอินในแชทส่วนตัวกับ @Jadkanbill_bot ก่อนใช้งานครับ")
            return
        pc = get_petty_cash_status()
        bot.reply_to(
            msg,
            "💵 <b>สถานะกล่องเงินสดย่อย (รอบปัจจุบัน)</b>\n"
            f"• วงเงินตั้งต้น: <b>{pc['limit']:,.2f}</b> บาท (สูงสุดต่อครั้ง {pc['max_per_tx']:,.2f} บ.)\n"
            f"• เบิกจ่ายแล้ว (รอชดเชย): <b>{pc['spent']:,.2f}</b> บาท ({pc['open_count']} ใบ)\n"
            f"• คงเหลือในกล่อง: <b>{pc['remaining']:,.2f}</b> บาท\n"
            f"• จัดการเบิกชดเชยที่: {settings.public_base_url}/petty-cash",
        )

    @bot.message_handler(content_types=["photo", "document", "text"])
    def handle_expense_input(msg: types.Message) -> None:
        # Ignore ordinary chat messages/photos inside group chats so admins can discuss freely
        if msg.chat.type != "private":
            return

        user = _get_authorized_user(msg.from_user.id)
        if not user:
            bot.reply_to(msg, _login_prompt_text(msg.from_user.id))
            return

        caption_or_text = (msg.caption or msg.text or "").strip()
        if caption_or_text.startswith("/"):
            return

        wait_msg = bot.reply_to(msg, "⏳ กำลังอ่านข้อมูลและให้คุณแอริคช่วยตรวจเอกสารสักครู่นะครับ...")
        image_bytes: bytes | None = None
        mime_type = "image/jpeg"
        orig_name = ""

        try:
            if msg.content_type == "photo" and msg.photo:
                file_info = bot.get_file(msg.photo[-1].file_id)
                image_bytes = bot.download_file(file_info.file_path)
                orig_name = os.path.basename(file_info.file_path) or "photo.jpg"
            elif msg.content_type == "document" and msg.document:
                mtype = msg.document.mime_type or ""
                if mtype.startswith("image/"):
                    file_info = bot.get_file(msg.document.file_id)
                    image_bytes = bot.download_file(file_info.file_path)
                    mime_type = mtype
                    orig_name = msg.document.file_name or "attachment.jpg"

            extracted = extract_expense_with_ai(caption_or_text, image_bytes=image_bytes, mime_type=mime_type)
            items = extracted.get("items") or []
            if not items:
                items = [
                    {
                        "description": caption_or_text or "รายจ่ายจากรูปบิล (กรุณาระบุรายละเอียด)",
                        "location_vendor": "",
                        "reason_no_receipt": "ไม่มีใบเสร็จรับเงิน" if extracted["doc_type"] == "SR" else "",
                        "amount": 0.0,
                        "wht_rate": 0.0,
                    }
                ]

            cfg = get_all_settings()
            doc_type = extracted["doc_type"]
            counterparty_name = extracted.get("counterparty_name") or (user["display_name"] if doc_type == "SR" else "")
            payload = {
                "doc_type": doc_type,
                "doc_date": extracted.get("doc_date") or date.today().isoformat(),
                "status": "DRAFT",
                "source_db": cfg.get("default_source_db", settings.pos_company_db),
                "counterparty_name": counterparty_name,
                "counterparty_id_card": extracted.get("counterparty_id_card") or (user.get("id_card") if doc_type == "SR" else ""),
                "counterparty_address": extracted.get("counterparty_address") or "",
                "counterparty_position": user.get("position") or "พนักงาน" if doc_type == "SR" else "",
                "payment_method": extracted.get("payment_method") or ("PETTY_CASH" if doc_type == "SR" else "TRANSFER"),
                "bank_name": extracted.get("bank_name") or "",
                "slip_ref_no": extracted.get("slip_ref_no") or "",
                "evidence_flags": {
                    "transfer_slip": bool(extracted.get("slip_ref_no") or "สลิป" in (extracted.get("attachment_label") or "")),
                    "tax_invoice": doc_type == "PV",
                    "substitute_receipt": doc_type == "SR",
                    "receipt_voucher": doc_type == "RV",
                },
                "include_attachments_pdf": True,
                "ai_raw_json": extracted,
                "telegram_chat_id": msg.chat.id,
                "telegram_message_id": msg.message_id,
            }
            doc_id = create_or_update_document(
                payload,
                items,
                actor_user_id=user["id"],
                actor_name=user["display_name"],
            )

            if image_bytes:
                os.makedirs(settings.upload_dir, exist_ok=True)
                ext = os.path.splitext(orig_name)[1] or ".jpg"
                save_name = f"tg_{doc_id}_{uuid.uuid4().hex[:8]}{ext}"
                save_path = os.path.join(settings.upload_dir, save_name)
                with open(save_path, "wb") as f:
                    f.write(image_bytes)
                add_attachment(doc_id, save_path, orig_name or save_name, mime_type=mime_type, label=extracted.get("attachment_label") or "หลักฐานจาก Telegram")

            doc, db_items, atts = get_document_bundle(doc_id)
            pc_status = get_petty_cash_status()
            audit_res = audit_document(
                doc,
                db_items,
                atts,
                petty_cash_limit=pc_status["limit"],
                petty_cash_max_per_tx=pc_status["max_per_tx"],
                petty_cash_remaining=pc_status["remaining"],
            )
            summary = _format_draft_summary(doc, db_items, audit_res, ai_advice=extracted.get("eric_advice", ""))
            bot.edit_message_text(
                summary,
                chat_id=msg.chat.id,
                message_id=wait_msg.message_id,
                reply_markup=_build_markup(doc_id, user["role"], doc["status"]),
            )
        except Exception as exc:
            bot.edit_message_text(
                f"❌ เกิดข้อผิดพลาดในการสร้างร่างเอกสาร: {exc}",
                chat_id=msg.chat.id,
                message_id=wait_msg.message_id,
            )

    @bot.callback_query_handler(func=lambda call: True)
    def handle_callback(call: types.CallbackQuery) -> None:
        user = _get_authorized_user(call.from_user.id)
        if not user:
            bot.answer_callback_query(call.id, "กรุณา /login ด้วยบัญชี S-Link ในแชทส่วนตัวก่อนใช้งาน", show_alert=True)
            return

        action, _, raw_id = (call.data or "").partition(":")
        if not raw_id.isdigit():
            bot.answer_callback_query(call.id, "ข้อมูลไม่ถูกต้อง")
            return
        doc_id = int(raw_id)
        doc, items, atts = get_document_bundle(doc_id)
        if not doc:
            bot.answer_callback_query(call.id, "ไม่พบเอกสารนี้ในระบบ", show_alert=True)
            return

        if action == "pdf":
            if doc.get("status") != "APPROVED":
                bot.answer_callback_query(
                    call.id,
                    "สร้าง PDF ได้เฉพาะเอกสารที่อนุมัติแล้วเท่านั้นครับ",
                    show_alert=True,
                )
                return
            bot.answer_callback_query(call.id, "กำลังสร้างไฟล์ PDF ขาว-ดำฉบับจริง...")
            cfg = get_all_settings()
            shop = get_shop_info(doc.get("source_db"))
            pdf_bytes = render_document_pdf(doc, items, atts, shop, cfg)
            bot.send_document(
                call.message.chat.id,
                (f"{doc['doc_no']}.pdf", pdf_bytes),
                caption=f"📄 {doc['doc_no']} (อนุมัติแล้ว — ฉบับจริง)",
            )
        elif action == "submit":
            if doc.get("status") != "DRAFT":
                bot.answer_callback_query(call.id, f"เอกสารนี้อยู่ในสถานะ {doc.get('status')} แล้ว")
                return
            with docs_cursor(commit=True) as cur:
                cur.execute("UPDATE accounting_documents SET status='PENDING_APPROVAL' WHERE id=%s AND status='DRAFT'", (doc_id,))
            bot.answer_callback_query(call.id, "📨 ส่งเข้าห้องคนดูแลเรียบร้อยครับ")
            doc, items, atts = get_document_bundle(doc_id)
            pc_status = get_petty_cash_status()
            audit_res = audit_document(
                doc,
                items,
                atts,
                petty_cash_limit=pc_status["limit"],
                petty_cash_max_per_tx=pc_status["max_per_tx"],
                petty_cash_remaining=pc_status["remaining"],
            )
            summary = _format_draft_summary(doc, items, audit_res)
            _edit_card_message(
                bot,
                call.message,
                f"⏳ <b>ส่งเข้าห้องคนดูแลเพื่อรออนุมัติแล้ว</b>\n\n{summary}",
                _build_markup(doc_id, user["role"], doc["status"]),
            )
            _post_to_admin_hub(
                bot,
                doc,
                atts,
                summary,
                f"🔔 <b>รายการขออนุมัติใหม่จาก {user['display_name']}</b>",
                exclude_chat_id=call.message.chat.id,
            )
        elif action == "approve":
            if user["role"] not in ("ADMIN", "APPROVER"):
                bot.answer_callback_query(call.id, "เฉพาะผู้มีสิทธิ์อนุมัติ (ADMIN/APPROVER) เท่านั้น", show_alert=True)
                return
            if doc.get("status") == "APPROVED":
                bot.answer_callback_query(call.id, "เอกสารนี้ได้รับการอนุมัติไปแล้วครับ")
                return
            pc_status = get_petty_cash_status()
            audit_res = audit_document(
                doc,
                items,
                atts,
                petty_cash_limit=pc_status["limit"],
                petty_cash_max_per_tx=pc_status["max_per_tx"],
                petty_cash_remaining=pc_status["remaining"],
            )
            if not audit_res.can_approve:
                bot.answer_callback_query(call.id, "ติดเงื่อนไขคุณแอริค: " + audit_res.errors[0].message, show_alert=True)
                return

            approve_document(doc_id, user["id"], user["display_name"])
            bot.answer_callback_query(call.id, "✅ อนุมัติแล้ว กำลังสร้างไฟล์ PDF ฉบับจริง...")

            doc, items, atts = get_document_bundle(doc_id)
            summary = _format_draft_summary(doc, items, audit_res)
            approved_header = f"✅ <b>อนุมัติเรียบร้อยโดย {user['display_name']}</b>"
            _edit_card_message(
                bot,
                call.message,
                f"{approved_header}\n\n{summary}",
                _build_markup(doc_id, user["role"], doc["status"]),
            )

            # Generate official B&W PDF (with page-break attachments) upon approval
            cfg = get_all_settings()
            shop = get_shop_info(doc.get("source_db"))
            pdf_bytes = render_document_pdf(doc, items, atts, shop, cfg)
            pdf_filename = f"{doc['doc_no']}.pdf"
            pdf_caption = f"✅ <b>{doc['doc_no']}</b> (อนุมัติโดย {user['display_name']}) — ฿{float(doc.get('net_amount') or 0):,.2f}"

            hub_chat_id, _ = get_admin_hub_chat()
            if hub_chat_id is not None:
                if call.message.chat.id == hub_chat_id:
                    bot.send_document(
                        hub_chat_id,
                        (pdf_filename, pdf_bytes),
                        caption=pdf_caption,
                        reply_to_message_id=call.message.message_id,
                    )
                else:
                    # Approved from ADMIN/APPROVER private chat: send PDF here AND archive into Admin Hub Group
                    bot.send_document(
                        call.message.chat.id,
                        (pdf_filename, pdf_bytes),
                        caption=pdf_caption,
                    )
                    try:
                        reply_id = doc.get("hub_message_id") if doc.get("hub_chat_id") == hub_chat_id else None
                        if reply_id:
                            bot.send_document(
                                hub_chat_id,
                                (pdf_filename, pdf_bytes),
                                caption=pdf_caption,
                                reply_to_message_id=int(reply_id),
                            )
                        else:
                            hub_msg_id = _post_to_admin_hub(
                                bot,
                                doc,
                                atts,
                                summary,
                                approved_header,
                            )
                            bot.send_document(
                                hub_chat_id,
                                (pdf_filename, pdf_bytes),
                                caption=pdf_caption,
                                reply_to_message_id=hub_msg_id,
                            )
                    except Exception:
                        pass
            else:
                bot.send_document(
                    call.message.chat.id,
                    (pdf_filename, pdf_bytes),
                    caption=pdf_caption,
                )

            # Notify original staff submitter in private chat
            submitter_chat_id = doc.get("telegram_chat_id")
            if submitter_chat_id and int(submitter_chat_id) not in (call.message.chat.id, call.from_user.id):
                try:
                    bot.send_message(
                        int(submitter_chat_id),
                        f"✅ เอกสาร <code>{doc['doc_no']}</code> ({float(doc.get('net_amount') or 0):,.2f} บ.) ได้รับการอนุมัติโดย <b>{user['display_name']}</b> เรียบร้อยแล้วครับ",
                    )
                except Exception:
                    pass

    print("Standalone Accounting Telegram Bot started.", flush=True)
    bot.infinity_polling(timeout=30, long_polling_timeout=30)


if __name__ == "__main__":
    run_bot()
