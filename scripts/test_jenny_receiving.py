"""Isolated transaction tests: uses in-memory SQLite, no production connection."""
import importlib.util
from pathlib import Path
import sqlite3
import unittest

spec = importlib.util.spec_from_file_location('receiving', Path(__file__).parent / 'invoice_engine/receiving.py')
receiving = importlib.util.module_from_spec(spec)
spec.loader.exec_module(receiving)


class Cursor:
    def __init__(self, db): self.db = db; self.result = None
    def __enter__(self): return self
    def __exit__(self, *args): pass
    def execute(self, sql, args=()):
        if 'GET_LOCK' in sql: self.result = {'acquired': 1}; return
        if 'RELEASE_LOCK' in sql: return
        self.result = None
        sql = sql.replace('%s', '?').replace(' FOR UPDATE', '').replace('NOW()', 'CURRENT_TIMESTAMP')
        self.cur = self.db.execute(sql, tuple(str(v) if isinstance(v, receiving.Decimal) else v for v in args))
        self.lastrowid = self.cur.lastrowid
    def fetchone(self):
        if self.result is not None: return self.result
        row = self.cur.fetchone()
        return dict(row) if row else None


class Connection:
    def __init__(self):
        self.db = sqlite3.connect(':memory:'); self.db.row_factory = sqlite3.Row
        self.db.executescript('''
        CREATE TABLE supplier(id INTEGER PRIMARY KEY); INSERT INTO supplier VALUES(8);
        CREATE TABLE unit(id INTEGER PRIMARY KEY); INSERT INTO unit VALUES(7);
        CREATE TABLE product_type(id INTEGER PRIMARY KEY); INSERT INTO product_type VALUES(15);
        CREATE TABLE product(id INTEGER PRIMARY KEY,barcode TEXT UNIQUE,name TEXT,productType INTEGER,
        unitId INTEGER,supplierId INTEGER,costPrice NUMERIC,averageCostPrice NUMERIC,retailPrice NUMERIC,
        stockQuantity NUMERIC,trackStock INTEGER,isActive INTEGER,notes TEXT);
        INSERT INTO product VALUES(817,'0001662','à¹€à¸«à¸¥à¹‡à¸à¸£à¸¹',15,7,8,7.5,7.5,10,1,1,1,'');
        CREATE TABLE product_barcode(id INTEGER PRIMARY KEY, productId INTEGER, barcode TEXT);
        CREATE TABLE purchase_order(id INTEGER PRIMARY KEY,documentNo TEXT,supplierId INTEGER,branchId INTEGER,
        totalAmount NUMERIC,status TEXT,userId INTEGER,note TEXT,vatType INTEGER,creditDays INTEGER,dueDate TEXT,isPaid INTEGER,createdAt TEXT);
        CREATE TABLE purchase_order_item(id INTEGER PRIMARY KEY,poId INTEGER,productId INTEGER,
        productName TEXT,quantity NUMERIC,costPrice NUMERIC,total NUMERIC,receivedQuantity NUMERIC,retailPrice NUMERIC);
        ''')
    def cursor(self): return Cursor(self.db)
    def begin(self): self.db.execute('BEGIN')
    def commit(self): self.db.commit()
    def rollback(self): self.db.rollback()
    def close(self): pass


def draft():
    return dict(status='PENDING',supplierId=8,invoiceNo='TEST-1',grandTotal=565.5,vat=0,
                items=[dict(product_id=817,name='à¹€à¸«à¸¥à¹‡à¸à¸£à¸¹',qty=100,cost_price=5.655,amount=565.5)])


class ReceivingTests(unittest.TestCase):
    def test_preserves_fractional_cost_and_stock(self):
        conn = Connection(); result = receiving.create_receiving(draft(), lambda: conn)
        self.assertTrue(result['success'])
        row = conn.db.execute('SELECT * FROM purchase_order_item').fetchone()
        self.assertEqual(row['costPrice'], 5.655)
        self.assertEqual(row['receivedQuantity'], 0)
        self.assertEqual(conn.db.execute('SELECT stockQuantity FROM product').fetchone()[0], 1)

    def test_multiple_new_products_have_unique_auto_barcode_zero_stock(self):
        conn = Connection(); data = draft(); data['grandTotal'] = 170
        data['items'] = [dict(name=name,qty=1,cost_price=85,amount=85,
            new_product=dict(name=name,unit_id=7,product_type=15,retail_price=120,confirmed=True)) for name in ['à¸¥à¸¹à¸à¸šà¸´à¸” à¸','à¸¥à¸¹à¸à¸šà¸´à¸” à¸‚']]
        receiving.create_receiving(data, lambda: conn)
        barcodes = set()
        for row in conn.db.execute('SELECT * FROM product WHERE id<>817'):
            self.assertIsNotNone(row['barcode'])
            self.assertEqual(len(row['barcode']), 8)
            barcodes.add(row['barcode'])
            self.assertEqual(row['stockQuantity'], 0)
            self.assertEqual(row['costPrice'], 0); self.assertEqual(row['retailPrice'], 120)
        self.assertEqual(len(barcodes), 2)  # Two distinct barcodes generated!

    def test_failure_rolls_back_new_product_and_po(self):
        conn = Connection(); data = draft(); data['grandTotal'] = 650.5
        data['items'].insert(0, dict(name='à¹ƒà¸«à¸¡à¹ˆ',qty=1,cost_price=85,amount=85,
            new_product=dict(name='à¹ƒà¸«à¸¡à¹ˆ',unit_id=7,product_type=15,retail_price=120,confirmed=True)))
        data['items'][1]['product_id'] = 999
        with self.assertRaises(ValueError): receiving.create_receiving(data, lambda: conn)
        self.assertEqual(conn.db.execute('SELECT COUNT(*) FROM product').fetchone()[0], 1)
        self.assertEqual(conn.db.execute('SELECT COUNT(*) FROM purchase_order').fetchone()[0], 0)

    def test_duplicate_invoice_is_blocked(self):
        conn = Connection(); receiving.create_receiving(draft(), lambda: conn)
        with self.assertRaises(ValueError): receiving.create_receiving(draft(), lambda: conn)
        self.assertEqual(conn.db.execute('SELECT COUNT(*) FROM purchase_order').fetchone()[0], 1)

    def test_unmatched_mismatch_cancelled_nonfinite_rejected(self):
        for patch in [dict(product_id=None),dict(amount=565),dict(cost_price='NaN'),dict(qty=-1)]:
            data=draft();data['items'][0].update(patch)
            with self.assertRaises(ValueError): receiving.validate_draft(data)
        data=draft();data['status']='REJECTED'
        with self.assertRaises(ValueError): receiving.validate_draft(data)

    def test_duplicate_name_requires_explicit_existing_product(self):
        conn = Connection(); data=draft();data['items'][0].pop('product_id')
        data['items'][0]['new_product']=dict(name='à¹€à¸«à¸¥à¹‡à¸à¸£à¸¹',unit_id=7,product_type=15,retail_price=10,confirmed=True)
        with self.assertRaises(ValueError): receiving.create_receiving(data, lambda: conn)

    def test_free_line_and_vat(self):
        data=draft();data['items'].append(dict(product_id=817,qty=10,cost_price=0,amount=0))
        data.update(vat=39.59,grandTotal=605.09)
        receiving.validate_draft(data)
        conn=Connection(); receiving.create_receiving(data, lambda: conn)
        rows=conn.db.execute('SELECT * FROM purchase_order_item').fetchall()
        self.assertEqual(len(rows),1);self.assertEqual(rows[0]['quantity'],110)
        self.assertEqual(rows[0]['total'],565.5)


if __name__ == '__main__': unittest.main()

