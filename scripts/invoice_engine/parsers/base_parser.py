import re
from abc import ABC, abstractmethod

class BaseInvoiceParser(ABC):
    """
    Base parser interface for all invoice layouts.
    Provides utility methods for number parsing, math validation, and text normalization.
    """

    def __init__(self, profile: dict):
        self.profile = profile

    @staticmethod
    def clean_number(val) -> float:
        if val is None:
            return 0.0
        if isinstance(val, (int, float)):
            return float(val)
        s = str(val).strip().replace(',', '')
        # Handle OCR mistaking 'O' or 'o' for '0'
        s = s.replace('O', '0').replace('o', '0')
        try:
            return float(re.findall(r'[-+]?\d*\.?\d+', s)[0])
        except Exception:
            return 0.0

    @staticmethod
    def validate_item_math(qty: float, unit_price: float, amount: float, tolerance: float = 1.0) -> bool:
        """
        Self-validates line math: qty * unit_price == amount
        """
        expected = qty * unit_price
        return abs(expected - amount) <= tolerance

    @staticmethod
    def validate_totals(items: list, grand_total: float, vat: float = 0.0, tolerance: float = 2.0) -> bool:
        """
        Self-validates that sum of item amounts equals grand total
        """
        items_sum = sum(it.get('amount', 0.0) for it in items)
        return abs((items_sum + vat) - grand_total) <= tolerance

    @abstractmethod
    def parse(self, image_path, ocr_text: str = None) -> dict:
        """
        Parses the physical invoice image and returns structured data.
        """
        pass
