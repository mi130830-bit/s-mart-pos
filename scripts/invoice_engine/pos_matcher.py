import os
import json
import pymysql.cursors

SYNONYMS_FILE = "/opt/smartpos_ai/supplier_synonyms.json" if os.path.exists("/opt/smartpos_ai") else "c:/pos_desktop/scripts/supplier_synonyms.json"

def get_supplier_synonyms() -> dict:
    if os.path.exists(SYNONYMS_FILE):
        try:
            with open(SYNONYMS_FILE, 'r', encoding='utf-8') as f:
                return json.load(f)
        except Exception:
            return {}
    return {}

def save_supplier_learned_mapping(supplier_id: int, invoice_item_name: str, pos_product_id: int):
    data = get_supplier_synonyms()
    sup_key = str(supplier_id)
    if sup_key not in data:
        data[sup_key] = {}
    data[sup_key][invoice_item_name.strip()] = int(pos_product_id)
    try:
        with open(SYNONYMS_FILE, 'w', encoding='utf-8') as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
    except Exception as e:
        print(f"⚠️ Error saving synonym: {e}")

def match_items_against_pos(items_raw: list, supplier_profile: dict, db_connection_fn) -> tuple:
    """
    Matches parsed raw items against POS database catalog with domain keyword bias.
    Uses persistent learned synonyms from previously approved bills.
    Detects cost price fluctuations.
    Returns: (matched_items, price_changes, price_change_count, found_count)
    """
    conn = db_connection_fn()
    cursor = conn.cursor()

    raw_matched = []
    found_count = 0
    price_change_count = 0
    price_changes = []

    core_kws = supplier_profile.get("core_keywords", [])
    sup_id_str = str(supplier_profile.get("id", ""))
    learned_synonyms = get_supplier_synonyms().get(sup_id_str, {})

    for it in items_raw:
        tid = it.get('target_id')
        barcode = it.get('barcode', '')
        item_name = it.get('name', '')
        new_cost = float(it.get('cost_price', 0.0))

        # Check previously learned synonyms from past approved bills
        if not tid and item_name and item_name.strip() in learned_synonyms:
            tid = learned_synonyms[item_name.strip()]

        row = None
        # 1. Target ID match
        if tid:
            cursor.execute(
                "SELECT id, barcode, name, costPrice, retailPrice, stockQuantity FROM product WHERE id = %s LIMIT 1",
                (tid,)
            )
            row = cursor.fetchone()

        # 2. Barcode match
        if not row and barcode and barcode != "-":
            cursor.execute(
                "SELECT id, barcode, name, costPrice, retailPrice, stockQuantity FROM product WHERE barcode = %s LIMIT 1",
                (barcode,)
            )
            row = cursor.fetchone()

        # 3. Domain Keyword & Name Search
        if not row and item_name:
            # Check specific keywords
            query_parts = []
            params = []
            
            # Extract key tokens
            tokens = [t for t in item_name.split() if len(t) >= 3 and t not in ['40kg', '50kg', 'W003', 'BAG', 'SCG']]
            # Check for high-signal words
            high_signals = []
            for kw in ['เสือ', 'ช้าง', 'ซูเปอร์', 'ซุบเปอร์', 'โครงสร้าง', 'ไม้ฝา', 'สมาร์ทบอร์ด', 'ระบายอากาศ', 'ซิลิโคน', 'ก๊อก', 'ระดับน้ำ']:
                if kw in item_name:
                    high_signals.append(kw)

            search_kws = high_signals if high_signals else tokens[:2]
            if search_kws:
                like_clauses = " AND ".join(["name LIKE %s" for _ in search_kws])
                sql = f"SELECT id, barcode, name, costPrice, retailPrice, stockQuantity FROM product WHERE {like_clauses} LIMIT 5"
                cursor.execute(sql, tuple([f"%{k}%" for k in search_kws]))
                candidates = cursor.fetchall()
                if candidates:
                    # Pick candidate with closest cost price
                    best_cand = None
                    min_diff = 999999
                    for cand in candidates:
                        c_cost = float(cand.get('costPrice') or 0.0)
                        diff = abs(c_cost - new_cost)
                        if diff < min_diff:
                            min_diff = diff
                            best_cand = cand
                    row = best_cand

        if row:
            found_count += 1
            old_cost = float(row['costPrice'] or 0.0)
            cost_diff = round(new_cost - old_cost, 2)

            if abs(cost_diff) > 0.01:
                price_change_count += 1
                price_changes.append({
                    'name': row['name'],
                    'old_cost': old_cost,
                    'new_cost': new_cost,
                    'diff': cost_diff
                })

            raw_matched.append({
                **it,
                'barcode': row['barcode'],
                'product_id': row['id'],
                'pos_name': row['name'],
                'old_cost': old_cost,
                'cost_diff': cost_diff,
                'retail_price': float(row['retailPrice'] or 0.0),
                'current_stock': float(row['stockQuantity'] or 0.0),
            })
        else:
            raw_matched.append({
                **it,
                'product_id': None,
                'pos_name': item_name,
                'old_cost': new_cost,
                'cost_diff': 0.0,
                'retail_price': 0.0,
                'current_stock': 0.0,
            })

    conn.close()
    return raw_matched, price_changes, price_change_count, found_count
