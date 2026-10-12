import sys
sys.path.append("/opt/smartpos_ai")
from telegram_ai_bot import HARDWARE_SYNONYM_MAP

def test_parse(text):
    clean = text.lower()
    matched_clusters = []
    for cluster_id, synonyms in HARDWARE_SYNONYM_MAP.items():
        sorted_syns = sorted(synonyms, key=len, reverse=True)
        found_in_cluster = False
        for syn in sorted_syns:
            if syn in clean:
                found_in_cluster = True
                break
        if found_in_cluster:
            matched_clusters.append(cluster_id)
            for syn in sorted_syns:
                clean = clean.replace(syn, ' ')
                
    if 'BASE_PAINT' in matched_clusters and 'TINTED_PAINT' in matched_clusters:
        matched_clusters.remove('TINTED_PAINT')
        
    clauses = []
    for c_id in matched_clusters:
        syns = HARDWARE_SYNONYM_MAP[c_id]
        or_parts = [f"name LIKE '%{s}%'" for s in syns]
        clauses.append(f"({' OR '.join(or_parts)})")
    
    where_sql = ' AND '.join(clauses)
    return f"SELECT id, name, retailPrice, stockQuantity FROM product WHERE isActive = 1 AND deletedAt IS NULL AND {where_sql} ORDER BY stockQuantity DESC, name ASC LIMIT 30;"

print("Query 1:", test_parse("เช็คสต็อกสีผสม beger 2in1 มีเหลือเท่าไหร่"))
print("\nQuery 2:", test_parse("สต็อกถังเบสผสมสีมีเหลือเท่าไหร่บ้าง"))
print("\nQuery 3:", test_parse("เบส beger 2in1 มีเหลือเท่าไหร่"))

