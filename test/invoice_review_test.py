"""Offline conversation/transaction regressions; never connects to SQL or Telegram."""
import copy
import importlib
import json
import os
import pathlib
import sys
import threading
import tempfile
import types
import unittest
from unittest.mock import patch

# Load only pure review modules, avoiding the production bot/database bootstrap.
ROOT = pathlib.Path(__file__).resolve().parents[1]
pkg = types.ModuleType('invoice_review_fixture')
pkg.__path__ = [os.environ.get('INVOICE_REVIEW_MODULE_ROOT', str(ROOT / 'scripts' / 'invoice_engine'))]
sys.modules[pkg.__name__] = pkg
flow = importlib.import_module(pkg.__name__ + '.product_setup')
receiving = importlib.import_module(pkg.__name__ + '.receiving')
intake_module = importlib.import_module(pkg.__name__ + '.photo_intake')
editing = importlib.import_module(pkg.__name__ + '.review_editing')
NS = types.SimpleNamespace


class Markup:
    def __init__(self):
        self.buttons = []

    def row(self, *buttons):
        self.buttons.extend(buttons)


class Bot:
    def __init__(self):
        self.messages = []

    def send_message(self, chat, text, **kwargs):
        self.messages.append((chat, text, kwargs))
        markup = kwargs.get('reply_markup')
        for button in getattr(markup, 'buttons', []):
            assert len(button.callback_data.encode('utf-8')) <= 64
        return NS(message_id=len(self.messages))

    def answer_callback_query(self, *args, **kwargs):
        pass


def draft():
    return dict(draftId='INV-12345678901234567890', ownerChatId=1, status='PENDING',
                invoiceNo='TEST-1', supplierId=1, supplierName='Supplier', vat=0,
                grandTotal=120, items=[dict(name='Unknown', qty=2, cost_price=60,
                amount=120, unit='box', product_id=None)])


class Engine:
    def __init__(self):
        self.DRAFT_LOCK = threading.RLock()
        self.drafts = {draft()['draftId']: draft()}
        self.creates = 0

    def get_invoice_drafts(self):
        return copy.deepcopy(self.drafts)

    def save_invoice_draft(self, key, value):
        # Actual persisted drafts must be JSON-compatible.
        self.drafts[key] = json.loads(json.dumps(value))

    def create_purchase_order_from_invoice(self, key):
        receiving.validate_draft(self.drafts[key])
        self.creates += 1
        self.drafts[key].update(status='PO_CREATED', poId=99)
        return dict(success=True, po_id=99)


class ReviewTests(unittest.TestCase):
    def setUp(self):
        self.engine, self.bot = Engine(), Bot()
        self.types = NS(InlineKeyboardMarkup=Markup,
            InlineKeyboardButton=lambda label, **kw: NS(label=label, **kw),
            ForceReply=lambda **kw: NS())
        self.review = flow.InvoiceReview(self.bot, self.types, self.engine)
        self.products = [dict(id=3, name='Elbow PVC 1/2 blue', barcode=None,
                              retailPrice=15, unitId=1, unit_name='piece')]
        self.review.query = self.query
        self.key = draft()['draftId']

    def query(self, sql, args=()):
        if 'WHERE p.id=' in sql:
            return [row for row in self.products if row['id'] == args[0]]
        if 'FROM product p' in sql:
            return copy.deepcopy(self.products)
        if 'FROM product WHERE name=' in sql:
            return [row for row in self.products if row['name'] == args[0]]
        return [dict(id=1, name='piece' if 'FROM unit' in sql else 'Tools')]

    def current(self):
        return self.engine.get_invoice_drafts()[self.key]

    def callback(self, data, user=7):
        self.review.callback(NS(data=data, id='callback', from_user=NS(id=user),
                                message=NS(chat=NS(id=1), message_id=1)))

    def start(self):
        self.callback('jstart:' + self.key)

    def click(self, action):
        state = self.current()['reviewFlow']
        self.callback(f'jpo:{self.key}:{state["token"]}:{action}')

    def reply(self, text, user=7, prompt=None, chat_type='private'):
        msg = NS(text=text, chat=NS(id=1, type=chat_type), from_user=NS(id=user),
                 reply_to_message=NS(message_id=prompt) if prompt else None)
        self.review.answer(msg)
        return msg

    def new_product(self):
        self.start()
        self.click('newname')
        self.reply('New fitting 20 mm')
        self.click('option.0')
        self.click('option.0')
        self.reply('15')
        self.reply('12')

    def test_new_product_stays_draft_then_approves_once(self):
        self.new_product()
        self.assertNotIn('new_product', self.current()['items'][0])
        self.click('confirm')
        item = self.current()['items'][0]
        self.assertIsNone(item['barcode'])
        self.assertEqual((item['qty'], item['cost_price']), (24, 5))
        self.assertTrue(item['new_product']['confirmed'])
        state = self.current()['reviewFlow']
        approval = f'jpo:{self.key}:{state["token"]}:approve'
        self.callback(approval)
        self.callback(approval)
        self.assertEqual(self.engine.creates, 1)

    def test_search_select_existing_without_barcode(self):
        self.start()
        self.click('search')
        self.reply('PVC 1/2')
        self.click('choose')
        self.reply('12')
        self.click('confirm')
        self.assertEqual(self.current()['items'][0]['product_id'], 3)
        self.assertNotIn('new_product', self.current()['items'][0])

    def test_owner_and_stale_buttons_cannot_change_draft(self):
        self.start()
        state = self.current()['reviewFlow']
        old = f'jpo:{self.key}:{state["token"]}:search'
        before = self.current()
        self.callback(old, user=8)
        self.assertEqual(before, self.current())
        self.callback(old)
        before = self.current()
        self.callback(old)
        self.assertEqual(before, self.current())

    def test_wrong_user_and_old_reply_do_not_advance(self):
        self.start()
        self.click('newname')
        before = self.current()
        self.reply('Another name', user=8)
        self.reply('Another name', prompt=999)
        self.reply('Another name', chat_type='group')
        self.assertEqual(before, self.current())

    def test_pause_restart_retains_question(self):
        self.start()
        self.click('newname')
        self.click('pause')
        self.reply('Ignored while paused')
        self.assertEqual(self.current()['reviewFlow']['stage'], 'paused')
        self.review = flow.InvoiceReview(self.bot, self.types, self.engine)
        self.review.query = self.query
        self.start()
        self.assertEqual(self.current()['reviewFlow']['stage'], 'newname')

    def test_invalid_numbers_keep_question(self):
        self.new_product()
        self.click('factor')
        for value in ('0', '-1', 'NaN', 'Infinity', 'hello'):
            self.reply(value)
            self.assertEqual(self.current()['reviewFlow']['stage'], 'factor')
        self.reply('1')
        self.assertEqual(self.current()['reviewFlow']['stage'], 'review')

    def test_duplicate_name_rejected(self):
        self.start()
        self.click('newname')
        self.reply(self.products[0]['name'])
        self.assertEqual(self.current()['reviewFlow']['stage'], 'newname')

    def test_legacy_approve_requires_review(self):
        self.callback('approve_inv:' + self.key)
        self.assertEqual(self.engine.creates, 0)
        self.assertTrue(self.current()['guidedReview'])

    def test_other_draft_is_paused(self):
        self.start()
        self.click('search')
        other = draft()
        other['draftId'] = 'INV-second'
        self.engine.save_invoice_draft(other['draftId'], other)
        self.callback('jstart:INV-second')
        self.assertEqual(self.current()['reviewFlow']['stage'], 'paused')

    def test_changed_total_blocks_approval(self):
        self.new_product()
        self.click('confirm')
        self.engine.drafts[self.key]['grandTotal'] = 999
        self.click('approve')
        self.assertEqual(self.engine.creates, 0)

    def test_changed_line_requires_new_confirmation(self):
        self.new_product()
        self.click('confirm')
        self.engine.drafts[self.key]['items'][0]['qty'] = 12
        self.engine.drafts[self.key]['items'][0]['cost_price'] = 10
        self.click('approve')
        self.assertEqual(self.engine.creates, 0)
        self.assertFalse(receiving.is_reviewed(self.current()['items'][0]))

    def test_html_names_are_escaped_for_bot_default_html(self):
        self.start()
        self.click('newname')
        self.reply('Fitting <blue> & brass')
        self.click('option.0')
        self.click('option.0')
        self.reply('15')
        self.reply('1')
        self.assertIn('&lt;blue&gt; &amp;', self.bot.messages[-1][1])

    def test_cancel_requires_second_click(self):
        self.new_product()
        self.click('confirm')
        self.click('cancel')
        self.assertEqual(self.current()['status'], 'PENDING')
        self.click('discard')
        self.assertEqual(self.current()['status'], 'REJECTED')

    def test_edit_invoice_header_and_thai_date(self):
        self.new_product()
        self.click('editmenu')
        self.click('field.invoiceNo')
        self.reply('INV-NEW')
        self.click('field.invoiceDate')
        self.reply('17/10/2569')
        self.assertEqual(self.current()['invoiceNo'], 'INV-NEW')
        self.assertEqual(self.current()['invoiceDate'], '2026-10-17')

    def test_arithmetic_failure_shows_item_and_escape_controls(self):
        self.engine.drafts[self.key]['items'][0].update(name='รวมจำนวนฟุต', qty=2600, amount=3200)
        self.new_product()
        self.reply('1')
        self.assertEqual(self.current()['reviewFlow']['stage'], 'review')
        text = self.bot.messages[-1][1]
        self.assertIn('New fitting 20 mm', text)
        self.assertNotIn('รวมจำนวนฟุต', text)
        self.assertIn('รายการที่ 1/1', text)
        self.assertIn('3,200.00', text)
        actions = self.current()['reviewFlow']['actions']
        self.assertIn('line_amount', actions)
        self.assertIn('quantity', actions)
        self.assertNotIn('confirm', actions)

    def test_force_reply_keeps_product_and_question_context(self):
        self.start()
        self.click('search')
        self.assertIn('Unknown', self.bot.messages[-1][1])
        self.assertIn('120.00', self.bot.messages[-1][1])
        self.assertIn('ชื่อ', self.bot.messages[-1][1])

    def test_missing_price_requires_explicit_amount(self):
        self.engine.drafts[self.key]['items'][0].update(product_id=3, requires_price_review=True, amount=0)
        self.start()
        self.assertNotIn('confirm', self.current()['reviewFlow']['actions'])
        self.click('line_amount')
        self.reply('120')
        self.assertFalse(self.current()['items'][0]['requires_price_review'])
        self.assertIn('confirm', self.current()['reviewFlow']['actions'])

    def test_invalid_date_does_not_advance(self):
        self.new_product()
        self.click('editmenu')
        self.click('field.invoiceDate')
        self.reply('31/02/2569')
        self.assertEqual(self.current()['reviewFlow']['stage'], 'header')

    def test_due_date_and_credit_can_be_corrected_or_explicitly_cleared(self):
        self.new_product()
        self.click('editmenu')
        self.click('field.dueDate')
        self.reply('2569-10-31')
        self.assertEqual(self.current()['dueDate'], '2026-10-31')
        self.click('field.creditDays')
        self.reply('2.5')
        self.assertEqual(self.current()['reviewFlow']['stage'], 'header')
        self.reply('30')
        self.assertEqual(self.current()['creditDays'], 30)
        self.click('field.dueDate')
        self.reply('-')
        self.assertEqual(self.current()['dueDate'], '')

    def test_fractional_stock_quantity_stops_without_rounding(self):
        self.engine.drafts[self.key]['items'][0].update(
            product_id=3, qty=.125, cost_price=960)
        self.start()
        self.assertEqual(self.current()['items'][0]['qty'], .125)
        self.assertIn('2', self.bot.messages[-1][1])
        self.assertFalse(any(b.callback_data.endswith(':confirm')
            for b in self.bot.messages[-1][2]['reply_markup'].buttons))
        self.click('quantity')
        self.reply('0.12')
        self.click('confirm')
        self.assertEqual(self.current()['items'][0]['qty'], .12)

    def test_edit_amount_requires_reconfirmation_and_total_check(self):
        self.new_product()
        self.click('line_amount')
        self.reply('240')
        self.assertFalse(receiving.is_reviewed(self.current()['items'][0]))
        self.click('confirm')
        self.assertNotIn('approve', self.current()['reviewFlow']['actions'])
        self.click('editmenu')
        self.click('field.grandTotal')
        self.reply('240')
        self.click('continue')
        self.click('approve')
        self.assertEqual(self.engine.creates, 1)

    def test_edit_new_retail_before_confirmation(self):
        self.new_product()
        self.click('new_retail')
        self.reply('1,200.50')
        self.click('confirm')
        self.assertEqual(self.current()['items'][0]['new_product']['retail_price'], 1200.5)

    def test_supplier_change_invalidates_confirmed_rows(self):
        self.new_product()
        self.click('confirm')
        self.click('editmenu')
        self.click('supplier_query')
        self.reply('Vendor')
        self.click('supplier.0')
        self.assertFalse(receiving.is_reviewed(self.current()['items'][0]))

    def test_edit_specific_line_command_and_job_privacy(self):
        self.new_product()
        self.review.job_command(NS(text='แก้รายการ 1', chat=NS(id=1), from_user=NS(id=7)))
        self.assertEqual(self.current()['reviewFlow']['index'], 0)
        self.review.list_jobs(1, 8)
        self.assertNotIn('TEST-1', self.bot.messages[-1][1])
        self.review.list_jobs(1, 7)
        self.assertEqual(len(self.bot.messages[-1][2]['reply_markup'].buttons), 1)

    def test_stale_header_blocks_same_total_different_supplier(self):
        self.new_product()
        self.click('confirm')
        self.engine.drafts[self.key]['supplierId'] = 2
        self.click('approve')
        self.assertEqual(self.engine.creates, 0)

    def test_size_mismatch_is_flagged(self):
        result = flow.search_products('ข้องอ 1/2', [dict(id=1, name='ข้องอ 3/4')])
        self.assertTrue(result[0]['spec_warning'])

    def test_numeric_input_keeps_decimal_separator_unambiguous(self):
        self.assertEqual(editing.numeric_text('1,234.50'), '1234.50')
        with self.assertRaises(ValueError):
            editing.numeric_text('12,50')

    def test_ranking_preserves_size_and_exact_name_first(self):
        products = [dict(id=1, name='Glue 500g'), dict(id=2, name='Glue 50g')]
        self.assertEqual(flow.search_products('Glue 50g', products)[0]['id'], 2)
        self.assertEqual(flow.search_products('', products), [])


class Connection:
    def __init__(self, duplicate=False, inactive=False):
        self.duplicate, self.inactive = duplicate, inactive
        self.calls, self.lastrowid = [], 0
        self.commits = self.rollbacks = 0

    def cursor(self):
        return self

    def __enter__(self):
        return self

    def __exit__(self, *args):
        pass

    def execute(self, sql, args=()):
        self.calls.append((' '.join(sql.split()), args))
        if 'INSERT INTO product' in sql:
            self.lastrowid = 88
        if 'INSERT INTO purchase_order\n' in sql:
            self.lastrowid = 99

    def fetchone(self):
        sql, args = self.calls[-1]
        if 'GET_LOCK' in sql:
            return dict(acquired=1)
        if 'FROM purchase_order WHERE' in sql:
            return dict(id=99) if self.duplicate else None
        if 'FROM product WHERE name=' in sql:
            return None
        if 'FROM product WHERE id=' in sql:
            return None if self.inactive else dict(id=args[0], name='Fitting', barcode=None, retailPrice=15)
        return dict(id=1)

    def begin(self):
        pass

    def commit(self):
        self.commits += 1

    def rollback(self):
        self.rollbacks += 1

    def close(self):
        pass


class MatchingSafetyTests(unittest.TestCase):
    def test_missing_price_is_not_free_but_explicit_gift_remains_skipped(self):
        from unittest.mock import MagicMock
        matcher = importlib.import_module(pkg.__name__ + '.pos_matcher')
        conn = MagicMock()
        conn.cursor.return_value.__enter__.return_value.fetchall.return_value = []
        rows = [dict(name='sheet', qty=100, amount=0, cost_price=0, is_free=False,
                     source_line={'amount': None}),
                dict(name='gift', qty=1, amount=0, cost_price=0, is_free=True)]
        with patch.object(matcher, 'get_supplier_synonyms', return_value={}):
            result = matcher.match_items_against_pos(rows, {'id': 1}, lambda: conn)[0]
        self.assertFalse(result[0].get('skipped'))
        self.assertTrue(result[0]['requires_price_review'])
        self.assertTrue(result[1]['skipped'])


class ReceivingTests(unittest.TestCase):
    def test_invalid_terms_rejected_before_database_connection(self):
        for changes in ({'dueDate': 'not-a-date'}, {'dueDate': '2026-02-31'},
                        {'creditDays': -1}, {'creditDays': 2.5}):
            data = draft()
            data.update(changes)
            data['items'][0]['product_id'] = 3
            with self.subTest(changes=changes), self.assertRaises(ValueError):
                receiving.create_receiving(data, lambda: self.fail('Must reject before SQL'))

    def test_buddhist_due_dates_normalize_and_absence_stays_null(self):
        for raw, expected in [('2569-10-31', '2026-10-31'),
                              ('31/10/2569', '2026-10-31'),
                              ('2026-10-31', '2026-10-31'), ('', None)]:
            data, conn = draft(), Connection()
            data.update(dueDate=raw, creditDays=30)
            data['items'][0]['product_id'] = 3
            receiving.create_receiving(data, lambda: conn)
            args = next(a for s, a in conn.calls if s.startswith('INSERT INTO purchase_order '))
            self.assertEqual(args[-1], expected)
            self.assertEqual(args[-2], 30)

    def test_three_decimal_quantity_cannot_bypass_review(self):
        data = draft()
        data['items'][0].update(product_id=3, qty=.125, cost_price=960)
        with self.assertRaisesRegex(ValueError, '2'):
            receiving.create_receiving(data, lambda: self.fail('Must reject before SQL'))
        self.assertEqual(data['items'][0]['qty'], .125)
        # A fractional invoice unit is valid when its conversion yields exact stock units.
        self.assertEqual(flow.converted_item(data['items'][0], 8, .125)['qty'], 1)

    def test_database_duplicate_rolls_back_with_actionable_message(self):
        data, conn = draft(), Connection()
        data['items'][0]['product_id'] = 3
        execute = conn.execute
        def fail_insert(sql, args=()):
            if sql.strip().startswith('INSERT INTO purchase_order\n'):
                raise Exception(1062, 'Duplicate entry for po_document_guard.PRIMARY')
            return execute(sql, args)
        conn.execute = fail_insert
        with self.assertRaisesRegex(ValueError, 'POS'):
            receiving.create_receiving(data, lambda: conn)
        self.assertEqual((conn.commits, conn.rollbacks), (0, 1))

    def test_document_number_is_trimmed_for_lookup_and_write(self):
        data, conn = draft(), Connection()
        data['invoiceNo'] = ' TEST-1 '
        data['items'][0]['product_id'] = 3
        receiving.create_receiving(data, lambda: conn)
        self.assertEqual(next(a[1] for s, a in conn.calls if 'FROM purchase_order WHERE' in s), 'TEST-1')
        self.assertEqual(next(a[0] for s, a in conn.calls if s.startswith('INSERT INTO purchase_order ')), 'TEST-1')

    def test_skipped_gift_is_note_and_not_received(self):
        data, conn = draft(), Connection()
        data['items'][0]['product_id'] = 3
        data['items'].insert(0, dict(name='Gift', qty=1, amount=0, cost_price=0, skipped=True))
        result = receiving.create_receiving(data, lambda: conn)
        self.assertEqual(result['item_product_ids'], [3])
        po_args = next(args for sql, args in conn.calls if sql.startswith('INSERT INTO purchase_order '))
        self.assertIn('Gift', po_args[3])

    def test_new_product_null_barcode_atomic_ordered_no_stock(self):
        data, conn = draft(), Connection()
        data['items'][0]['new_product'] = dict(name='New fitting', unit_id=1,
            product_type=1, retail_price=15, confirmed=True)
        result = receiving.create_receiving(data, lambda: conn)
        insert = next(args for sql, args in conn.calls if sql.startswith('INSERT INTO product '))
        self.assertIsNone(insert[0])
        self.assertIsNone(result['created_items'][0]['barcode'])
        self.assertEqual(conn.commits, 1)
        self.assertTrue(any("'ORDERED'" in sql for sql, _ in conn.calls))
        self.assertFalse(any(sql.startswith('UPDATE product') for sql, _ in conn.calls))

    def test_existing_null_barcode_no_unbound_variable(self):
        data, conn = draft(), Connection()
        data['items'][0]['product_id'] = 3
        result = receiving.create_receiving(data, lambda: conn)
        self.assertIsNone(result['created_items'][0]['barcode'])

    def test_duplicate_invoice_rolls_back(self):
        data, conn = draft(), Connection(duplicate=True)
        data['items'][0]['product_id'] = 3
        with self.assertRaises(ValueError):
            receiving.create_receiving(data, lambda: conn)
        self.assertEqual((conn.commits, conn.rollbacks), (0, 1))


class IntakeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='jenny_test_', dir=ROOT)
        pathlib.Path(self.temp.name).resolve().relative_to(ROOT.resolve())
        self.addCleanup(self.temp.cleanup)
        self.folder = pathlib.Path(self.temp.name)
        self.engine, self.bot = Engine(), Bot()
        self.types = NS(InlineKeyboardMarkup=Markup,
            InlineKeyboardButton=lambda label, **kw: NS(label=label, **kw))
        self.calls = []
        self.intake = intake_module.PhotoIntake(self.bot, self.types, self.engine,
            self.process, self.folder/'uploads.json')
        self.photos = []
        for i in range(2):
            path = self.folder/f'page{i}.jpg'
            path.write_bytes(f'image {i}'.encode())
            self.photos.append(path)

    def process(self, chat, paths, caption, user, digest):
        self.calls.append((chat, paths, caption, user, digest))
        result = draft()
        result.update(draftId='INV-batch', ownerUserId=user, uploadHash=digest)
        self.engine.save_invoice_draft(result['draftId'], result)
        return result

    def state(self, user=7):
        return self.intake.read().get(f'1:{user}')

    def click(self, action='submit', user=7, token=None):
        token = token or self.state(user)['token']
        self.intake.callback(NS(data=f'ib:{token}:{action}', id='cb',
            message=NS(chat=NS(id=1)), from_user=NS(id=user)))

    def test_multiple_photos_wait_until_explicit_submit_and_keep_captions(self):
        self.intake.add_paths(1, 7, [self.photos[0]], 'box has 12')
        self.intake.add_paths(1, 7, [self.photos[1]], 'vendor ABC')
        self.assertEqual(self.calls, [])
        self.click()
        self.assertEqual(len(self.calls[0][1]), 2)
        self.assertIn('box has 12\nvendor ABC', self.calls[0][2])
        self.assertEqual(self.state()['status'], 'DONE')

    def test_duplicate_page_and_old_buttons_do_not_process(self):
        self.intake.add_paths(1, 7, [self.photos[0]])
        old = self.state()['token']
        self.intake.add_paths(1, 7, [self.photos[0]])
        self.assertEqual(len(self.state()['paths']), 1)
        self.click(token=old)
        self.assertEqual(self.calls, [])

    def test_resending_same_batch_opens_previous_draft(self):
        self.intake.add_paths(1, 7, self.photos)
        self.click()
        self.intake.add_paths(1, 7, list(reversed(self.photos)))
        self.click()
        self.assertEqual(len(self.calls), 1)

    def test_user_sessions_are_separate(self):
        self.intake.add_paths(1, 7, [self.photos[0]])
        self.intake.add_paths(1, 8, [self.photos[1]])
        self.click(user=8, token=self.state(7)['token'])
        self.assertEqual(self.calls, [])
        self.click(user=7)
        self.assertEqual(self.state(8)['status'], 'READY')

    def test_failure_preserves_photos_and_can_retry(self):
        self.intake.add_paths(1, 7, self.photos, 'keep this')
        self.intake.processor = lambda *args: None
        self.click()
        self.assertEqual(self.state()['status'], 'FAILED')
        self.intake.processor = self.process
        self.click()
        self.assertEqual(self.calls[0][2], 'keep this')

    def test_processing_value_error_does_not_leave_batch_busy(self):
        self.intake.add_paths(1, 7, self.photos)
        def fail(*args):
            raise ValueError('bad invoice')
        self.intake.processor = fail
        self.click()
        self.assertEqual(self.state()['status'], 'FAILED')

    def test_restart_recovers_interrupted_upload(self):
        self.intake.add_paths(1, 7, self.photos)
        states = self.intake.read()
        states['1:7']['status'] = 'BUSY'
        self.intake.write(states)
        self.intake = intake_module.PhotoIntake(self.bot, self.types, self.engine,
            self.process, self.folder/'uploads.json')
        self.assertEqual(self.state()['status'], 'FAILED')

    def test_double_submit_while_busy_does_not_call_processor_twice(self):
        self.intake.add_paths(1, 7, self.photos)
        started, finish = threading.Event(), threading.Event()
        original = self.process
        def slow(*args):
            started.set()
            finish.wait(3)
            return original(*args)
        self.intake.processor = slow
        worker = threading.Thread(target=self.click)
        worker.start()
        self.assertTrue(started.wait(2))
        self.click()
        finish.set()
        worker.join(3)
        self.assertEqual(len(self.calls), 1)

    def test_group_notes_require_reply_to_latest_upload_card(self):
        self.intake.add_paths(1, 7, self.photos)
        msg = NS(text='note', chat=NS(id=1, type='group'), from_user=NS(id=7), reply_to_message=None)
        self.assertFalse(self.intake.note_filter(msg))
        msg.reply_to_message = NS(message_id=self.state()['prompt'])
        self.assertTrue(self.intake.note_filter(msg))

    def test_caption_reaches_vision_as_context_not_transaction_override(self):
        parser_module = importlib.import_module(pkg.__name__ + '.parsers.vision_parser')
        calls = []
        def vision(paths, prompt, **kwargs):
            calls.append((paths, prompt))
            return dict(invoice_no='TEST', invoice_date='2026-10-17', supplier_name='Supplier',
                subtotal=120, vat=0, grand_total=120,
                items=[dict(name='Fitting', qty=2, amount=120, unit='box')])
        result = parser_module.VisionInvoiceParser({}).parse(
            [str(self.photos[0])], ocr_text='box has 12', vision_fn=vision)
        self.assertIn('box has 12', calls[0][1])
        self.assertEqual(result['items'][0]['qty'], 2)
        self.assertEqual(result['grand_total'], 120)

    def test_switching_to_draft_pauses_upload_notes_and_resumes(self):
        self.intake.add_paths(1, 7, self.photos, 'keep me')
        self.intake.pause(1, 7)
        self.assertIsNone(self.intake.active(1, 7))
        self.intake.begin(NS(chat=NS(id=1), from_user=NS(id=7)))
        self.assertEqual(self.state()['captions'], ['keep me'])
        self.assertEqual(self.state()['status'], 'READY')

    def test_vision_retry_budget_stops_after_deadline(self):
        client = importlib.import_module(pkg.__name__ + '.vision_client')
        with patch.object(client.time, 'monotonic', side_effect=[0, 0, 121, 122]), \
             patch.object(client.time, 'sleep'), \
             patch.object(client.urllib.request, 'urlopen', side_effect=TimeoutError) as request:
            with self.assertRaises(ValueError):
                client.call_vision([str(self.photos[0])], 'read', api_key='fake-test-key', models=['first', 'second'])
        self.assertEqual(request.call_count, 1)

    def test_inactive_product_rolls_back(self):
        data, conn = draft(), Connection(inactive=True)
        data['items'][0]['product_id'] = 3
        with self.assertRaises(ValueError):
            receiving.create_receiving(data, lambda: conn)
        self.assertEqual((conn.commits, conn.rollbacks), (0, 1))


if __name__ == '__main__':
    unittest.main()
