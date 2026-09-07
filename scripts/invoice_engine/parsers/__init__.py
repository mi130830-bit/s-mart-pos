from .base_parser import BaseInvoiceParser
from .surasit_parser import SurasitInvoiceParser
from .standard_parser import StandardInvoiceParser
from .simple_parser import SimpleInvoiceParser

def get_parser_for_profile(profile: dict) -> BaseInvoiceParser:
    """
    Factory to return the appropriate parser instance based on supplier profile.
    """
    parser_type = profile.get("parser_type", "standard")
    if parser_type == "surasit":
        return SurasitInvoiceParser(profile)
    elif parser_type == "simple":
        return SimpleInvoiceParser(profile)
    else:
        return StandardInvoiceParser(profile)
