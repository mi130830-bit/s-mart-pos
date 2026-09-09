from .base_parser import BaseInvoiceParser
from .vision_parser import VisionInvoiceParser

def get_parser_for_profile(profile):
    return VisionInvoiceParser(profile)
