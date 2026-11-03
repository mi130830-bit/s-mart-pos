import json
import os

SYN_FILE = '/opt/smartpos_ai/supplier_synonyms.json'

with open(SYN_FILE, 'r', encoding='utf-8') as f:
    data = json.load(f)

s1 = data.setdefault("1", {})
print(f"Current keys for Supplier 1 (ธงชัย): {len(s1)}")

# 10 mappings:
new_mappings = [
    # 1. แร็ก 2 ช่อง
    ("แร็ก 2 ช่อง", 1783, 1, "อัน"),
    ("แร็ค 2 ช่อง", 1783, 1, "อัน"),
    ("แรค 2 ช่อง", 1783, 1, "อัน"),
    ("ขาแลค 2 ช่อง", 1783, 1, "อัน"),
    ("ขาแล็ค 2 ช่อง", 1783, 1, "อัน"),

    # 2. บล็อกลอย
    ("บล็อกลอย M403", 3011, 50, "ลัง"),
    ("บล็อกลอย M-403", 3011, 50, "ลัง"),
    ("บล็อกลอย 103", 3011, 50, "ลัง"),
    ("บล็อกลอย 2x4", 3011, 50, "ลัง"),
    ("บล็อกลอย 2*4", 3011, 50, "ลัง"),
    ("บล็อกลอย 2x4 O-Sawa", 3011, 1, "อัน"),

    # 3. ท่อขาว 25mm
    ("ท่อขาว 25mm 50x48", 3124, 50, "มัด"),
    ("ท่อขาว 25mm", 3124, 50, "มัด"),
    ("ท่อขาว 25มม", 3124, 50, "มัด"),
    ("ท่อบาง 25mm 50x48", 3124, 50, "มัด"),

    # 4. ท่อขาว 16mm
    ("ท่อขาว 16mm 50x24", 527, 50, "มัด"),
    ("ท่อขาว 16mm", 527, 50, "มัด"),
    ("ท่อขาว 16มม", 527, 50, "มัด"),
    ("ท่อบาง 16mm 50x24", 527, 50, "มัด"),

    # 5. THW 1x2.5 แดง icon
    ("THW 1x2.5 แดง icon", 5980, 1, "ม้วน"),
    ("THW 1x2.5 แดง", 5980, 1, "ม้วน"),
    ("THW 1*2.5 แดง", 5980, 1, "ม้วน"),

    # 6. VAF 2x2.5 100ม. KTO
    ("VAF 2x2.5 100ม. KTO", 6207, 1, "ม้วน"),
    ("VAF 2x2.5 100ม.", 6207, 1, "ม้วน"),
    ("VAF 2*2.5 100ม.", 6207, 1, "ม้วน"),

    # 7. VAF 2x2.5 50ม. STT
    ("VAF 2x2.5 50ม. STT", 2979, 1, "ม้วน"),
    ("VAF 2x2.5 50ม.", 2979, 1, "ม้วน"),
    ("VAF 2*2.5 50ม.", 2979, 1, "ม้วน"),

    # 8. VAF 2x1 100ม. STT
    ("VAF 2x1 100ม. STT", 6205, 1, "ม้วน"),
    ("VAF 2x1 100ม.", 6205, 1, "ม้วน"),
    ("VAF 2*1 100ม.", 6205, 1, "ม้วน"),

    # 9. VAF 2x1 30ม. STT
    ("VAF 2x1 30ม. STT", 2972, 1, "ม้วน"),
    ("VAF 2x1 30ม.", 2972, 1, "ม้วน"),
    ("VAF 2*1 30ม.", 2972, 1, "ม้วน"),

    # 10. ลูกถ้วย (ลูกแลค)
    ("ลูกถ้วย", 4948, 48, "ลัง"),
    ("ลูกแลค", 4948, 48, "ลัง"),
    ("ลูกถ้วยแร็ค", 4948, 48, "ลัง"),
    ("ลูกถ้วย 48ลูก", 4948, 48, "ลัง"),
]

def norm(t):
    import re
    return re.sub(r'[\s\-_\./*]+', '', str(t).lower())

count_added = 0
for name, pid, factor, unit in new_mappings:
    keys = [
        f"name:{norm(name)}|unit:{norm(unit)}",
        f"name:{norm(name)}"
    ]
    val = {
        "product_id": pid,
        "quantity_factor": factor,
        "source_name": name,
        "source_unit": unit,
        "verified": True
    }
    for k in keys:
        s1[k] = val
        count_added += 1

with open(SYN_FILE, 'w', encoding='utf-8') as f:
    json.dump(data, f, ensure_ascii=False, indent=2)

print(f"Added {count_added} keys. Total keys for Supplier 1 now: {len(s1)}")
