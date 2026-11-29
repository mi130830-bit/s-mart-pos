"""Convert numeric amounts to standard Thai Baht reading text."""
from __future__ import annotations

from decimal import Decimal, ROUND_HALF_UP

_THAI_DIGITS = ["ศูนย์", "หนึ่ง", "สอง", "สาม", "สี่", "ห้า", "หก", "เจ็ด", "แปด", "เก้า"]
_THAI_PLACES = ["", "สิบ", "ร้อย", "พัน", "หมื่น", "แสน", "ล้าน"]


def _int_to_thai(num: int) -> str:
    if num == 0:
        return "ศูนย์"
    if num >= 1_000_000:
        high = num // 1_000_000
        low = num % 1_000_000
        prefix = _int_to_thai(high) + "ล้าน"
        return prefix + (_int_to_thai(low) if low > 0 else "")

    digits = [int(ch) for ch in str(num)]
    n = len(digits)
    parts: list[str] = []
    for idx, d in enumerate(digits):
        pos = n - idx - 1
        if d == 0:
            continue
        if pos == 1:
            if d == 1:
                parts.append("สิบ")
            elif d == 2:
                parts.append("ยี่สิบ")
            else:
                parts.append(_THAI_DIGITS[d] + "สิบ")
        elif pos == 0:
            if d == 1 and n > 1 and digits[-2] != 0:
                parts.append("เอ็ด")
            elif d == 1 and n > 1 and any(digits[:-1]):
                parts.append("เอ็ด")
            else:
                parts.append(_THAI_DIGITS[d])
        else:
            parts.append(_THAI_DIGITS[d] + _THAI_PLACES[pos])
    return "".join(parts)


def thai_baht_text(amount: float | int | Decimal | str) -> str:
    """Format a monetary amount as official Thai Baht words (e.g. หนึ่งพันบาทถ้วน)."""
    val = Decimal(str(amount or 0)).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
    if val < 0:
        return "ลบ" + thai_baht_text(abs(val))
    baht = int(val)
    satang = int((val - Decimal(baht)) * 100)
    baht_str = _int_to_thai(baht) + "บาท"
    if satang == 0:
        return baht_str + "ถ้วน"
    return baht_str + _int_to_thai(satang) + "สตางค์"
