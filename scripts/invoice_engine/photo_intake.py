"""Durable invoice photo batches with explicit completion and retry."""
import hashlib
import html
import json
import logging
import os
from pathlib import Path
import tempfile
import threading
import uuid

LOG = logging.getLogger(__name__)


def photo_hashes(paths):
    hashes = [hashlib.sha256(Path(path).read_bytes()).digest() for path in paths]
    return (hashlib.sha256(b''.join(sorted(hashes))).hexdigest(),
            hashlib.sha256(b''.join(hashes)).hexdigest())


class PhotoIntake:
    def __init__(self, bot, types, engine, processor, store=None):
        self.bot, self.types, self.engine, self.processor = bot, types, engine, processor
        self.path = Path(store) if store else Path(engine.INVOICE_DRAFTS_FILE).with_name('invoice_uploads.json')
        self.lock = threading.RLock()
        with self.lock:
            data = self.read()
            interrupted = False
            for state in data.values():
                if state['status'] == 'BUSY':
                    state['status'] = 'FAILED'
                    interrupted = True
            if interrupted:
                self.write(data)

    def read(self):
        if not self.path.exists():
            return {}
        return json.loads(self.path.read_text(encoding='utf-8'))

    def write(self, data):
        fd, name = tempfile.mkstemp(dir=self.path.parent, suffix='.tmp')
        try:
            with os.fdopen(fd, 'w', encoding='utf-8') as handle:
                json.dump(data, handle, ensure_ascii=False)
            os.replace(name, self.path)
        finally:
            if os.path.exists(name):
                os.remove(name)

    def key(self, chat, user):
        return f'{chat}:{user}'

    def message(self, chat, text, **kwargs):
        return self.bot.send_message(chat, html.escape(text), parse_mode='HTML', **kwargs)

    def fresh(self, chat, user):
        return dict(chat=chat, user=user, token=uuid.uuid4().hex[:12], paths=[],
                    captions=[], status='READY', hashes=[])

    def pause_reviews(self, chat, user):
        with self.engine.DRAFT_LOCK:
            for draft in self.engine.get_invoice_drafts().values():
                state = draft.get('reviewFlow', {})
                if (draft.get('status') == 'PENDING' and draft.get('ownerChatId') == chat and
                    draft.get('ownerUserId') == user and state and state.get('stage') != 'paused'):
                    state.update(resume_stage=state['stage'], stage='paused', token=uuid.uuid4().hex[:8])
                    state.pop('prompt', None)
                    self.engine.save_invoice_draft(draft['draftId'], draft)

    def show(self, state):
        markup = self.types.InlineKeyboardMarkup()
        if state['status'] == 'BUSY':
            self.message(state['chat'], 'กำลังอ่านบิลชุดนี้อยู่ค่ะ กรุณารอสักครู่')
            return
        if state['paths']:
            markup.row(self.types.InlineKeyboardButton(
                'ลองอ่านอีกครั้ง' if state['status'] == 'FAILED' else 'ส่งรูปครบแล้ว / เริ่มอ่านบิล',
                callback_data=f"ib:{state['token']}:submit"))
        markup.row(self.types.InlineKeyboardButton('ยกเลิกชุดรูปนี้', callback_data=f"ib:{state['token']}:cancel"))
        markup.row(self.types.InlineKeyboardButton('งานค้างของฉัน', callback_data='jlist:0'))
        captions = '\n'.join(state['captions'])
        msg = self.message(state['chat'], f"รับรูปแล้ว {len(state['paths'])} หน้า\n"
            'ส่งรูปหน้าถัดไปได้เลย เมื่อครบหนึ่งบิลแล้วกดปุ่มเริ่มอ่านค่ะ\n'
            'พิมพ์คำอธิบายเพิ่มได้ เช่น กล่องละ 12 ตัว หรือชื่อผู้ขาย'
            + (f'\nคำอธิบาย: {captions[:1000]}' if captions else ''), reply_markup=markup)
        data = self.read()
        key = self.key(state['chat'], state['user'])
        if data.get(key, {}).get('token') == state['token']:
            data[key]['prompt'] = msg.message_id
            self.write(data)

    def begin(self, message):
        with self.lock:
            data = self.read()
            key = self.key(message.chat.id, message.from_user.id)
            state = data.get(key)
            if not state or state['status'] in ('DONE', 'CANCELLED'):
                state = self.fresh(message.chat.id, message.from_user.id)
                self.pause_reviews(message.chat.id, message.from_user.id)
                data[key] = state
                self.write(data)
            elif state['status'] == 'PAUSED':
                state.update(status='READY', token=uuid.uuid4().hex[:12])
                self.pause_reviews(message.chat.id, message.from_user.id)
                self.write(data)
            self.show(state)

    def active(self, chat, user):
        with self.lock:
            state = self.read().get(self.key(chat, user))
            return state if state and state['status'] in ('READY', 'FAILED', 'BUSY') else None

    def pause(self, chat, user):
        with self.lock:
            data = self.read()
            state = data.get(self.key(chat, user))
            if state and state['status'] in ('READY', 'FAILED'):
                state['status'] = 'PAUSED'
                state['token'] = uuid.uuid4().hex[:12]
                self.write(data)

    def add_paths(self, chat, user, paths, caption=''):
        with self.lock:
            data = self.read()
            key = self.key(chat, user)
            state = data.get(key)
            if not state or state['status'] in ('DONE', 'CANCELLED'):
                state = self.fresh(chat, user)
                self.pause_reviews(chat, user)
            if state['status'] == 'BUSY':
                self.message(chat, 'ชุดเดิมกำลังอ่านอยู่ค่ะ รูปใหม่นี้ยังไม่ได้เพิ่ม รอเสร็จแล้วส่งอีกครั้งนะคะ')
                return
            for path in paths:
                digest = hashlib.sha256(Path(path).read_bytes()).hexdigest()
                if digest in state['hashes']:
                    continue
                if len(state['paths']) >= 20:
                    raise ValueError('รองรับสูงสุด 20 หน้าต่อบิลค่ะ')
                # Keep auto-classified /tmp photos across service/host restarts.
                folder = self.path.parent / 'invoice_upload_images'
                folder.mkdir(exist_ok=True)
                target = folder / f'{chat}_{user}_{digest}.jpg'
                if Path(path).resolve() != target.resolve():
                    target.write_bytes(Path(path).read_bytes())
                state['paths'].append(str(target))
                state['hashes'].append(digest)
            if caption.strip() and caption.strip() not in state['captions']:
                if sum(len(t) for t in state['captions']) + len(caption.strip()[:2000]) > 8000:
                    raise ValueError('คำอธิบายรวมยาวเกิน 8,000 ตัวอักษรค่ะ')
                state['captions'].append(caption.strip()[:2000])
            state.update(token=uuid.uuid4().hex[:12], status='READY')
            data[key] = state
            self.write(data)
            self.show(state)

    def receive_photo(self, message):
        try:
            file = self.bot.get_file(message.photo[-1].file_id)
            content = self.bot.download_file(file.file_path)
            folder = self.path.parent / 'invoice_upload_images'
            folder.mkdir(exist_ok=True)
            path = folder / f'{message.chat.id}_{message.from_user.id}_{message.message_id}.jpg'
            path.write_bytes(content)
            self.add_paths(message.chat.id, message.from_user.id, [path], message.caption or '')
        except Exception:
            LOG.exception('Invoice photo intake failed')
            self.message(message.chat.id, 'ยังเก็บรูปไม่ได้ค่ะ กรุณาส่งรูปนี้อีกครั้ง')

    def note_filter(self, message):
        if not message.text or message.text.startswith('/'):
            return False
        state = self.active(message.chat.id, message.from_user.id)
        return bool(state and (message.chat.type == 'private' or
                    getattr(message.reply_to_message, 'message_id', None) == state.get('prompt')))

    def add_note(self, message):
        with self.lock:
            data = self.read()
            key = self.key(message.chat.id, message.from_user.id)
            state = data.get(key)
            if not state or state['status'] not in ('READY', 'FAILED'):
                self.message(message.chat.id, 'กำลังอ่านบิลค่ะ รอผลก่อนแก้ข้อมูลนะคะ')
                return
            text = message.text.strip()
            if len(text) > 2000 or sum(len(t) for t in state['captions']) + len(text) > 8000:
                self.message(message.chat.id, 'คำอธิบายยาวเกินไป กรุณาสรุปเฉพาะข้อมูลบิลค่ะ')
                return
            if text and text not in state['captions']:
                state['captions'].append(text)
            state['token'] = uuid.uuid4().hex[:12]
            self.write(data)
            self.show(state)

    def duplicate(self, state):
        digest, source = photo_hashes(state['paths'])
        with self.engine.DRAFT_LOCK:
            for draft in self.engine.get_invoice_drafts().values():
                if (draft.get('ownerChatId') == state['chat'] and
                    draft.get('ownerUserId') in (None, state['user']) and
                    draft.get('status') not in ('REJECTED', 'CANCELLED') and
                    (draft.get('uploadHash') == digest or draft.get('sourceHash') == source)):
                    return digest, draft
        return digest, None

    def callback(self, call):
        chat, user = call.message.chat.id, call.from_user.id
        key = self.key(chat, user)
        processing = False
        try:
            try:
                self.bot.answer_callback_query(call.id)
            except Exception:
                pass
            with self.lock:
                data = self.read()
                state = data.get(key)
                _, token, action = call.data.split(':')
                if not state or token != state['token'] or state['status'] not in ('READY', 'FAILED'):
                    raise ValueError('ปุ่มนี้หมดอายุหรือกำลังทำงานค่ะ ใช้ปุ่มล่าสุดหรือพิมพ์ /po')
                if action == 'cancel':
                    state['status'] = 'CANCELLED'
                    self.write(data)
                    self.message(chat, 'ยกเลิกชุดรูปแล้วค่ะ ยังไม่ได้สร้าง PO เริ่มใหม่ด้วย /po ได้เลย')
                    return
                if action != 'submit' or not state['paths']:
                    raise ValueError('กรุณาส่งรูปก่อนค่ะ')
                digest, existing = self.duplicate(state)
                if existing:
                    state.update(status='DONE', draftId=existing['draftId'])
                    self.write(data)
                    if existing.get('poId'):
                        self.message(chat, f"บิลรูปชุดนี้สร้าง PO #{existing['poId']} แล้วค่ะ")
                    else:
                        from .product_setup import send_entry
                        self.message(chat, 'พบรูปบิลชุดเดิมค่ะ เปิดฉบับร่างเดิมให้ตรวจต่อ')
                        send_entry(self.bot, self.types, existing)
                    return
                state['status'] = 'BUSY'
                self.write(data)
                processing = True
            # OCR is outside the intake lock; other users can keep uploading.
            result = self.processor(chat, list(state['paths']), '\n'.join(state['captions']), user, digest)
            with self.lock:
                data = self.read()
                state = data[key]
                state['status'] = 'DONE' if result else 'FAILED'
                if result:
                    state['draftId'] = result['draftId']
                self.write(data)
                processing = False
                if not result:
                    self.message(chat, 'ยังอ่านไม่สำเร็จ เก็บรูปและคำอธิบายไว้แล้วค่ะ')
                    self.show(state)
        except ValueError as exc:
            if processing:
                self.fail_processing(key)
            self.message(chat, str(exc))
        except Exception:
            LOG.exception('Invoice batch processing failed')
            if processing:
                self.fail_processing(key)
            self.message(chat, 'อ่านบิลไม่สำเร็จค่ะ พิมพ์ /po เพื่อเปิดชุดรูปเดิมและลองใหม่')

    def fail_processing(self, key):
        with self.lock:
            data = self.read()
            if data.get(key, {}).get('status') == 'BUSY':
                data[key]['status'] = 'FAILED'
                self.write(data)


def install(bot, types, processor):
    from . import engine
    intake = PhotoIntake(bot, types, engine, processor)
    bot.register_callback_query_handler(intake.callback, func=lambda call: call.data.startswith('ib:'))
    bot.register_message_handler(intake.begin,
        func=lambda m: bool(m.text and m.text.strip().lower().split('@')[0] in ('/po', 'po', 'ทำ po', 'สร้าง po')),
        content_types=['text'])
    bot.register_message_handler(intake.receive_photo,
        func=lambda m: bool(intake.active(m.chat.id, m.from_user.id)), content_types=['photo'])
    bot.register_message_handler(intake.add_note, func=intake.note_filter, content_types=['text'])
    return intake
