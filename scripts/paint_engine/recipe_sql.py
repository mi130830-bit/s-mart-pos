"""Compare and save one reviewed recipe under a database lock."""
import hashlib
import json
import uuid
from .recipe_rules import components, compare, amount
from decimal import Decimal


def snapshot(cur, parsed, lock=False):
    cur.execute('SELECT id,name,barcode,retailPrice,costPrice,productType FROM product WHERE name=%s AND isActive=1 AND deletedAt IS NULL' + (' FOR UPDATE' if lock else ''), (parsed['prod_name'],))
    rows = cur.fetchall()
    if len(rows) > 1:
        raise ValueError('พบชื่อสินค้าซ้ำหลายตัว กรุณาจัดการใน POS ก่อน')
    existing = rows[0] if rows else None
    if existing and int(existing['productType']) != 3:
        raise ValueError('สินค้าชื่อเดียวกันไม่ใช่สินค้าสูตรผสม กรุณาตรวจใน POS')
    rows = []
    if existing:
        cur.execute('SELECT child_product_id,quantity FROM product_components WHERE parent_product_id=%s ORDER BY child_product_id' + (' FOR UPDATE' if lock else ''), (existing['id'],))
        rows = cur.fetchall()
    digest = hashlib.sha256(json.dumps([existing, rows], sort_keys=True, default=str).encode()).hexdigest()
    return existing, rows, digest


def save(parsed, expected, connection_fn, keep_price=False):
    conn = connection_fn()
    locked = False
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT GET_LOCK('jenny_paint_recipe',10) acquired")
            locked = cur.fetchone()['acquired'] == 1
            if not locked:raise ValueError('มีสูตรกำลังบันทึก กรุณาลองใหม่')
            conn.begin()
            existing, rows, digest = snapshot(cur, parsed, lock=True)
            if digest != expected:
                raise ValueError('สูตรหรือราคาใน POS เปลี่ยนแล้ว กดดูสรุปล่าสุดก่อนยืนยันอีกครั้ง')
            parsed = dict(parsed)
            if keep_price:
                if not existing:raise ValueError('ไม่พบราคาเดิม กรุณาดูสรุปใหม่')
                parsed['total_price'] = float(existing['retailPrice'])
            wanted = components(parsed)
            cur.execute('SELECT id,name,costPrice FROM product WHERE id IN (' + ','.join(['%s']*len(wanted)) + ') AND isActive=1 AND deletedAt IS NULL FOR UPDATE', tuple(wanted))
            found = {r['id']: r for r in cur.fetchall()}
            if set(found) != set(wanted):raise ValueError('เบสหรือแม่สีบางตัวถูกปิดใช้งาน')
            for item in parsed['recipe_items']:
                if found[item['id']]['name'].replace(' ', '') != item['name']:
                    raise ValueError('รหัสแม่สีใน SQL ไม่ตรงชื่อ กรุณาตรวจรายการ')
            # Same component-cost calculation as POS; never infer costs from the photo.
            cost = sum((amount(found[pid]['costPrice'], 'ทุนสินค้าใน POS', zero=True) * qty
                        for pid, qty in wanted.items()), Decimal(0)).quantize(Decimal('.01'))
            parsed['cost_price'] = float(cost)
            price_changed, formula_changed = compare(parsed, existing, rows)
            if existing and not price_changed and not formula_changed and Decimal(str(existing['costPrice'])) == cost:
                conn.commit()
                return dict(productId=existing['id'], barcode=existing['barcode'], unchanged=True,
                            retailPrice=parsed['total_price'])
            if existing:
                pid, barcode = existing['id'], existing['barcode']
                cur.execute('UPDATE product SET retailPrice=%s,costPrice=%s,updatedAt=NOW() WHERE id=%s',
                            (parsed['total_price'], parsed['cost_price'], pid))
            else:
                # A formula is not newly received stock. Availability comes from its BOM.
                barcode = 'PC' + uuid.uuid4().hex[:20]
                cur.execute('''INSERT INTO product (barcode,name,productType,categoryId,unitId,supplierId,
                    costPrice,retailPrice,stockQuantity,trackStock,isActive,branchId)
                    VALUES (%s,%s,3,10,4,1,%s,%s,0,1,1,1)''',
                    (barcode, parsed['prod_name'], parsed['cost_price'], parsed['total_price']))
                pid = cur.lastrowid
            if formula_changed:
                cur.execute('DELETE FROM product_components WHERE parent_product_id=%s', (pid,))
                for child, qty in wanted.items():
                    cur.execute('INSERT INTO product_components (parent_product_id,child_product_id,quantity) VALUES (%s,%s,%s)', (pid,child,qty))
            conn.commit()
            return dict(productId=pid, barcode=barcode, unchanged=False, retailPrice=parsed['total_price'])
    except Exception:
        conn.rollback()
        raise
    finally:
        if locked:
            try:
                with conn.cursor() as cur:cur.execute("SELECT RELEASE_LOCK('jenny_paint_recipe')")
            except Exception:pass
        conn.close()
