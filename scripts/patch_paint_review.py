"""Surgical integration against inspected local/live sources."""
import ast


def replace_function(source, name, body):
    tree=ast.parse(source)
    matches=[n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name==name]
    if len(matches)!=1:raise ValueError('Expected one function: '+name)
    node=matches[0];lines=source.splitlines(keepends=True)
    lines[node.lineno-1:node.end_lineno]=[body.rstrip()+'\n']
    return ''.join(lines)


def patch_bot(source):
    anchor='invoice_review = install_invoice_product_setup(bot, types)'
    if source.count(anchor)!=1 or 'paint_review = install_paint_review' in source:raise ValueError('Bot baseline differs')
    source=source.replace(anchor,anchor+'\nfrom paint_engine.review_flow import install as install_paint_review\npaint_review = install_paint_review(bot, types)',1)
    return replace_function(source,'process_buffered_photos', '''def process_buffered_photos(chat_id):
    batch = PHOTO_BATCH_BUFFERS.pop(chat_id, None)
    if batch and batch.get('photos'):
        paint_review.begin(batch['photos'], [chat_id])
''')


def patch_face(source):
    source=replace_function(source,'api_paint_analyze','''def api_paint_analyze():
    from pathlib import Path
    import uuid
    from telegram_ai_bot import paint_review
    folder = Path('/opt/smartpos_ai/paint_incoming') / uuid.uuid4().hex
    folder.mkdir(parents=True)
    paths = []
    try:
        uploads = []
        for key in ('photo1', 'photo2', 'image', 'photo', 'photos'):
            uploads.extend(f for f in request.files.getlist(key) if f.filename)
        if not 1 <= len(uploads) <= 10:
            return jsonify({'error': 'Send 1-10 paint images'}), 400
        for i, upload in enumerate(uploads):
            path = folder / (str(i) + '.jpg')
            upload.save(path)
            with Image.open(path) as img:
                img.verify()
            paths.append(str(path))
        chats = list(TELEGRAM_CHATS)
        if not chats:
            raise ValueError('No Telegram destination configured')
        key = paint_review.begin(paths, chats, staff=request.form.get('staff_name', 'S-Link'))
        return jsonify({'status': 'PENDING_APPROVAL', 'draftId': key,
                        'message': 'ส่งรูปเข้าคิวตรวจ Telegram แล้ว อ่านไม่ชัดแก้จากรูปได้',
                        'data': {'name': 'รอตรวจสูตรจากรูป'}})
    except Exception:
        logger.exception('Paint photo intake failed')
        return jsonify({'error': 'Unable to queue paint photos; please retry'}), 500
    finally:
        # begin() copies originals into a durable draft folder before returning.
        for path in folder.iterdir():
            if path.is_file(): path.unlink()
        folder.rmdir()
''')
    return source


def patch_processor(source):
    source=replace_function(source,'get_paint_drafts','''def get_paint_drafts():
    from . import draft_store
    with draft_store.locked(PAINT_DRAFTS_FILE):
        return draft_store.read(PAINT_DRAFTS_FILE)
''')
    source=replace_function(source,'save_paint_draft','''def save_paint_draft(draft_id, data):
    from . import draft_store
    return draft_store.update(PAINT_DRAFTS_FILE, draft_id, lambda _: data)
''')
    source=replace_function(source,'update_paint_draft_status','''def update_paint_draft_status(draft_id, status, extra=None):
    from . import draft_store
    with draft_store.locked(PAINT_DRAFTS_FILE):
        data = draft_store.read(PAINT_DRAFTS_FILE)
        if draft_id not in data: return False
        data[draft_id].update(status=status, updated_at=time.strftime('%Y-%m-%d %H:%M:%S'))
        if extra: data[draft_id].update(extra)
        draft_store.write(PAINT_DRAFTS_FILE, data)
        return True
''')
    return source
