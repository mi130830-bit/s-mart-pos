"""Standalone Accounting AI Telegram Bot (Dedicated for Receipts/Vouchers/Petty Cash).

Completely separated from Store Jenny (LXC 104).
Supports:
- /start, /help
- /login <slink_username> <slink_password> (log in using existing S-Link credentials; password message is deleted immediately)
- /link <code> (pair staff Telegram account using 6-digit code from Web App)
- /logout (unlink Telegram session)
- /pettycash (check current 1,000 THB petty cash fund remaining)
- Photo/Image (bill, slip, receipt) + caption -> AI Vision extraction -> Draft Voucher + Eric Audit
- Text message (e.g. "ค่าปะยางรถส่งของ 250 ร้านลุงแดง ไม่มีบิล") -> Draft Voucher + Eric Audit
- Inline buttons: Print/Send B&W PDF (with page-break attachments), Submit for Approval (auto-notifies ADMIN/APPROVER), or Approve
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
    get_all_settings,
    get_approver_telegram_ids,
    get_document_bundle,
    get_petty_cash_status,
    init_schema,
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


def _format_draft_summary(doc: dict[str, Any], items: list[dict[str, Any]], audit_res: Any, ai_advice: str = "") -> str:
    doc_type = doc.get("doc_type", "SR")
    label = DOC_TYPE_LABELS.get(doc_type, doc_type)
    lines = [
        f"📄 <b>{label}</b>",
        f"เลขที่: <code>{doc.get('doc_no')}</code> | สถานะ: <b>{doc.get('status')}</b>",
        f"วันที่: {str(doc.get('doc_date'))[:10]}",
    ]
    if doc.get("created_by_name"):
        lines.append(f"ผู้ส่งเรื่อง: {doc['created_by_name']}")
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
    kb = types.InlineKeyboardMarkup(row_width=2)
    buttons = [
        types.InlineKeyboardButton("📄 ส่งไฟล์ PDF (ขาว-ดำ)", callback_data=f"pdf:{doc_id}"),
        types.InlineKeyboardButton("🌐 เปิดแก้ไขในเว็บ", url=f"{settings.public_base_url}/documents/{doc_id}/edit"),
    ]
    kb.add(*buttons)
    if status in ("DRAFT", "PENDING_APPROVAL"):
        action_btns = []
        if status == "DRAFT":
            action_btns.append(types.InlineKeyboardButton("📨 ส่งขออนุมัติ", callback_data=f"submit:{doc_id}"))
        if user_role in ("ADMIN", "APPROVER"):
            action_btns.append(types.InlineKeyboardButton("✅ อนุมัติเลย", callback_data=f"approve:{doc_id}"))
        if action_btns:
            kb.add(*action_btns)
    return kb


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
        print("TELEGRAM_BOT_TOKEN is empty. Bot is standing by until token is configured in .env.")
        while True:
            time.sleep(60)

    init_schema()
    bot = telebot.TeleBot(settings.telegram_bot_token, parse_mode="HTML")

    @bot.message_handler(commands=["start", "help"])
    def handle_start(msg: types.Message) -> None:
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
            # Clear previous binding if this Telegram account was linked to another user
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
        bot.reply_to(msg, "👋 ออกจากระบบเรียบร้อยแล้ว หากต้องการใช้งานใหม่พิมพ์ <code>/login ชื่อผู้ใช้ รหัสผ่าน</code> ครับ")

    @bot.message_handler(commands=["link"])
    def handle_link(msg: types.Message) -> None:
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

    @bot.message_handler(commands=["pettycash"])
    def handle_pettycash(msg: types.Message) -> None:
        user = _get_authorized_user(msg.from_user.id)
        if not user:
            bot.reply_to(msg, _login_prompt_text(msg.from_user.id))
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
            bot.answer_callback_query(call.id, "กรุณา /login ด้วยบัญชี S-Link ก่อนใช้งาน", show_alert=True)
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
            bot.answer_callback_query(call.id, "กำลังสร้างไฟล์ PDF ขาว-ดำ...")
            cfg = get_all_settings()
            shop = get_shop_info(doc.get("source_db"))
            pdf_bytes = render_document_pdf(doc, items, atts, shop, cfg)
            bot.send_document(
                call.message.chat.id,
                (f"{doc['doc_no']}.pdf", pdf_bytes),
                caption=f"📄 {doc['doc_no']} ({doc['status']})",
            )
        elif action == "submit":
            with docs_cursor(commit=True) as cur:
                cur.execute("UPDATE accounting_documents SET status='PENDING_APPROVAL' WHERE id=%s AND status='DRAFT'", (doc_id,))
            bot.answer_callback_query(call.id, "ส่งขออนุมัติแล้ว ระบบกำลังแจ้งหัวหน้าครับ")
            doc, items, atts = get_document_bundle(doc_id)
            pc_status = get_petty_cash_status()
            audit_res = audit_document(doc, items, atts, petty_cash_limit=pc_status["limit"], petty_cash_max_per_tx=pc_status["max_per_tx"], petty_cash_remaining=pc_status["remaining"])
            summary = _format_draft_summary(doc, items, audit_res)
            bot.edit_message_text(
                summary,
                chat_id=call.message.chat.id,
                message_id=call.message.message_id,
                reply_markup=_build_markup(doc_id, user["role"], doc["status"]),
            )
            # Notify linked ADMIN/APPROVER accounts automatically
            for approver_tg_id in get_approver_telegram_ids():
                if approver_tg_id == call.from_user.id:
                    continue
                try:
                    bot.send_message(
                        approver_tg_id,
                        f"🔔 <b>มีรายการขออนุมัติใหม่จาก {user['display_name']}</b>\n\n{summary}",
                        reply_markup=_build_markup(doc_id, "APPROVER", doc["status"]),
                    )
                except Exception:
                    pass
        elif action == "approve":
            if user["role"] not in ("ADMIN", "APPROVER"):
                bot.answer_callback_query(call.id, "เฉพาะผู้มีสิทธิ์อนุมัติเท่านั้น", show_alert=True)
                return
            pc_status = get_petty_cash_status()
            audit_res = audit_document(doc, items, atts, petty_cash_limit=pc_status["limit"], petty_cash_max_per_tx=pc_status["max_per_tx"], petty_cash_remaining=pc_status["remaining"])
            if not audit_res.can_approve:
                bot.answer_callback_query(call.id, "ติดเงื่อนไขคุณแอริค: " + audit_res.errors[0].message, show_alert=True)
                return
            approve_document(doc_id, user["id"], user["display_name"])
            bot.answer_callback_query(call.id, "✅ อนุมัติเอกสารเรียบร้อย")
            doc, items, atts = get_document_bundle(doc_id)
            bot.edit_message_text(
                _format_draft_summary(doc, items, audit_res),
                chat_id=call.message.chat.id,
                message_id=call.message.message_id,
                reply_markup=_build_markup(doc_id, user["role"], doc["status"]),
            )
            # Notify original submitter if different from approver
            if doc.get("telegram_chat_id") and int(doc["telegram_chat_id"]) != call.from_user.id:
                try:
                    bot.send_message(
                        int(doc["telegram_chat_id"]),
                        f"✅ เอกสาร <code>{doc['doc_no']}</code> ({float(doc['net_amount']):,.2f} บ.) ได้รับการอนุมัติโดย <b>{user['display_name']}</b> เรียบร้อยแล้วครับ",
                    )
                except Exception:
                    pass

    print("Standalone Accounting Telegram Bot started.")
    bot.infinity_polling(timeout=30, long_polling_timeout=30)


if __name__ == "__main__":
    run_bot()
