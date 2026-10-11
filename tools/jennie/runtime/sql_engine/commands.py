import re
from datetime import datetime
from core.config import logger, get_db_connection

def auto_detect_expense_category(title):
    """Auto-classifies expense category based on Thai keywords"""
    t = (title or "").lower()
    if any(k in t for k in ['น้ำมัน', 'ดีเซล', 'เบนซิน', 'ปตท', 'shell', 'บางจาก', 'caltex', 'esso', 'แก๊ส', 'ngv', 'lpg']):
        return 'น้ำมัน'
    elif any(k in t for k in ['เงินเดือน', 'ค่าแรง', 'เบิกล่วงหน้า', 'โอที', 'ot', 'เบิกเงิน']):
        return 'เงินเดือน'
    elif any(k in t for k in ['ถุงมือ', 'ใบตัด', 'เทป', 'กระดาษทราย', 'น็อต', 'แปรง', 'หลอดไฟ', 'สายไฟ', 'กาว', 'ลวด', 'ถุงขยะ', 'สิ้นเปลือง']):
        return 'สินค้าสิ้นเปลือง'
    elif any(k in t for k in ['ซ่อม', 'เปลี่ยนยาง', 'ถ่ายน้ำมันเครื่อง', 'ปะยาง', 'อะไหล่', 'ล้างแอร์', 'ปั๊มน้ำ', 'เปลี่ยนถ่าย', 'ช่างซ่อม']):
        return 'ซ่อมบำรุง'
    else:
        return 'ทั่วไป'


def record_expense_to_db(title, amount, category=None, note='บันทึกผ่านน้องเจนนี่ (Telegram)', expense_date=None):
    """Inserts a new expense record into MySQL table `expense` and returns info with today's total."""
    if not category or category == 'ทั่วไป':
        category = auto_detect_expense_category(title)
        
    now = datetime.now()
    date_val = expense_date if expense_date else now.strftime('%Y-%m-%d %H:%M:%S')
    
    conn = get_db_connection()
    if not conn:
        logger.error("Cannot connect to DB to insert expense")
        return None
        
    try:
        with conn.cursor() as cur:
            cur.execute("""
                INSERT INTO expense (title, amount, category, expenseDate, note, type, branchId)
                VALUES (%s, %s, %s, %s, %s, 'EXPENSE', 1)
            """, (title, amount, category, date_val, note))
            new_id = cur.lastrowid
            
            # Fetch today's total expenses
            cur.execute("""
                SELECT COALESCE(SUM(amount), 0) as today_total
                FROM expense
                WHERE DATE(expenseDate) = CURDATE()
            """)
            row = cur.fetchone()
            today_total = float(row['today_total'] if row and 'today_total' in row else 0)
        conn.commit()
        return {
            'id': new_id,
            'title': title,
            'amount': float(amount),
            'category': category,
            'expense_date': date_val,
            'today_total': today_total
        }
    except Exception as e:
        logger.error(f"Error inserting expense to DB: {e}")
        return None
    finally:
        conn.close()


def create_auto_po_draft(supplier_id=None, item_limit=6, note="สร้างอัตโนมัติโดยน้องเจนนี่ AI Assistant"):
    conn = get_db_connection()
    if not conn:
        return {"success": False, "error": "ไม่สามารถเชื่อมต่อฐานข้อมูลได้ค่ะ"}
    try:
        with conn.cursor() as cur:
            supp_filter = f"AND p.supplierId = {int(supplier_id)}" if supplier_id else ""
            sql = f"""
                SELECT p.id, p.name, p.costPrice, p.retailPrice, p.stockQuantity, p.reorderPoint, p.supplierId, s.name as supplierName,
                       COALESCE(SUM(oi.quantity), 0) as sold_qty
                FROM product p
                LEFT JOIN supplier s ON p.supplierId = s.id
                LEFT JOIN orderitem oi ON p.id = oi.productId
                LEFT JOIN `order` o ON oi.orderId = o.id AND o.status != 'CANCELLED'
                WHERE p.isActive = 1 AND p.deletedAt IS NULL
                  AND (p.stockQuantity <= 0 OR (p.reorderPoint > 0 AND p.stockQuantity <= p.reorderPoint))
                  {supp_filter}
                GROUP BY p.id, p.name, p.costPrice, p.retailPrice, p.stockQuantity, p.reorderPoint, p.supplierId, s.name
                ORDER BY sold_qty DESC
                LIMIT {int(item_limit)}
            """
            cur.execute(sql)
            items = cur.fetchall()
            if not items:
                return {"success": False, "error": "ไม่พบรายการสินค้าที่มีการเคลื่อนไหวและขาดสต็อกในขณะนี้ค่ะ"}
            
            target_sup_id = supplier_id or items[0].get('supplierId') or 1
            sup_name = items[0].get('supplierName') or "ซัพพลายเออร์ทั่วไป"
            
            po_items = []
            total_amount = 0.0
            for it in items:
                cost = float(it.get('costPrice') or 0.0)
                reorder = float(it.get('reorderPoint') or 10.0)
                stock = float(it.get('stockQuantity') or 0.0)
                order_qty = max(reorder * 2 - stock, 10.0) if reorder > 0 else 10.0
                item_total = cost * order_qty
                total_amount += item_total
                po_items.append({
                    'productId': it['id'],
                    'productName': it['name'],
                    'quantity': order_qty,
                    'costPrice': cost,
                    'total': item_total,
                    'stock': stock,
                    'reorder': reorder
                })
            
            doc_no = f"PO-AI-{datetime.now().strftime('%y%m%d%H%M')}"
            cur.execute("""
                INSERT INTO purchase_order (documentNo, supplierId, branchId, totalAmount, status, note, vatType, isPaid, createdAt, updatedAt)
                VALUES (%s, %s, 1, %s, 'DRAFT', %s, 0, 0, NOW(), NOW())
            """, (doc_no, target_sup_id, total_amount, note))
            po_id = cur.lastrowid
            
            for pit in po_items:
                cur.execute("""
                    INSERT INTO purchase_order_item (poId, productId, productName, quantity, costPrice, total, receivedQuantity)
                    VALUES (%s, %s, %s, %s, %s, %s, 0)
                """, (po_id, pit['productId'], pit['productName'], pit['quantity'], pit['costPrice'], pit['total']))
            
            conn.commit()
            return {
                "success": True,
                "poId": po_id,
                "documentNo": doc_no,
                "supplierName": sup_name,
                "totalAmount": total_amount,
                "items": po_items
            }
    except Exception as e:
        logger.error(f"Error creating PO draft: {e}")
        if conn:
            conn.rollback()
        return {"success": False, "error": str(e)}
    finally:
        conn.close()

