import csv
import subprocess
import sys

sql = """
SET NAMES utf8mb4;
SELECT 
    p.id,
    COALESCE(p.barcode, '') as barcode,
    REPLACE(REPLACE(p.name, '\r', ''), '\n', '') as name,
    COALESCE(c.name, 'ไม่ระบุหมวด') as category_name,
    COALESCE(u.name, 'ชิ้น') as unit_name,
    p.stockQuantity,
    p.costPrice,
    ROUND(p.costPrice * p.stockQuantity, 2) as total_cost,
    p.retailPrice,
    CASE 
        WHEN sl_total.productId IS NULL THEN 'สต็อกทิพย์ (ไม่มีประวัติในระบบเลย)'
        WHEN sl_sale.productId IS NULL THEN 'สินค้าตาย (เคยรับเข้าแต่ไม่เคยขายได้)'
        ELSE 'มีการขาย'
    END as movement_status
FROM product p
LEFT JOIN category c ON p.categoryId = c.id
LEFT JOIN unit u ON p.unitId = u.id
LEFT JOIN (SELECT DISTINCT productId FROM stockledger) sl_total ON p.id = sl_total.productId
LEFT JOIN (SELECT DISTINCT productId FROM stockledger WHERE transactionType = 'SALE') sl_sale ON p.id = sl_sale.productId
WHERE p.isActive = 1 
  AND p.stockQuantity > 0 
  AND sl_sale.productId IS NULL
ORDER BY 
    CASE WHEN sl_total.productId IS NULL THEN 1 ELSE 2 END,
    total_cost DESC;
"""

p = subprocess.Popen(
    ["mysql", "--default-character-set=utf8mb4", "-u", "root", "sorborikan", "-B", "-e", sql],
    stdout=subprocess.PIPE,
    stderr=subprocess.PIPE,
    text=True,
    encoding="utf-8"
)
stdout, stderr = p.communicate()
if p.returncode != 0:
    print(f"Error executing MySQL: {stderr}", file=sys.stderr)
    sys.exit(1)

lines = stdout.strip().split("\n")
if not lines or len(lines) <= 1:
    print("No dead stock records found.", file=sys.stderr)
    sys.exit(0)

tsv_reader = csv.reader(lines, delimiter="\t")
raw_header = next(tsv_reader)

thai_headers = [
    "รหัสสินค้า",
    "บาร์โค้ด",
    "ชื่อสินค้า",
    "หมวดหมู่",
    "หน่วยนับ",
    "จำนวนในระบบ",
    "ต้นทุนต่อหน่วย (บาท)",
    "มูลค่าต้นทุนรวม (บาท)",
    "ราคาขายปลีก (บาท)",
    "สถานะระบบ",
    "ผลตรวจนับ (มีจริง/ไม่มีแล้ว/ชำรุด)",
    "จำนวนที่นับได้จริง",
    "หมายเหตุ"
]

out_path = "/tmp/dead_stock_audit.csv"
with open(out_path, "w", encoding="utf-8-sig", newline="") as f:
    writer = csv.writer(f)
    writer.writerow(thai_headers)
    count = 0
    for row in tsv_reader:
        if len(row) >= 10:
            writer.writerow([
                row[0],  # id
                row[1],  # barcode
                row[2],  # name
                row[3],  # category
                row[4],  # unit
                row[5],  # stockQuantity
                row[6],  # costPrice
                row[7],  # total_cost
                row[8],  # retailPrice
                row[9],  # movement_status
                "",      # ผลตรวจนับ
                "",      # จำนวนที่นับได้จริง
                ""       # หมายเหตุ
            ])
            count += 1

print(f"DONE:{count}")
