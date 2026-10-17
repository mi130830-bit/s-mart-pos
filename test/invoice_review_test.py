"""Offline conversation/transaction regressions; never connects to SQL or Telegram."""
import copy
import importlib
import json
import os
import pathlib
import sys
import threading
import types
import unittest

# Load only pure review modules, avoiding the production bot/database bootstrap.
ROOT = pathlib.Path(__file__).resolve().parents[1]
pkg = types.ModuleType('invoice_review_fixture')
pkg.__path__ = [os.environ.get('INVOICE_REVIEW_MODULE_ROOT', str(ROOT / 'scripts' / 'invoice_engine'))]
sys.modules[pkg.__name__] = pkg
flow = importlib.import_module(pkg.__name__ + '.product_setup')
receiving = importlib.import_module(pkg.__name__ + '.receiving')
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


class ReceivingTests(unittest.TestCase):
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

    def test_inactive_product_rolls_back(self):
        data, conn = draft(), Connection(inactive=True)
        data['items'][0]['product_id'] = 3
        with self.assertRaises(ValueError):
            receiving.create_receiving(data, lambda: conn)
        self.assertEqual((conn.commits, conn.rollbacks), (0, 1))


if __name__ == '__main__':
    unittest.main()
