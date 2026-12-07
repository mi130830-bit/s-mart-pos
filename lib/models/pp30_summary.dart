class Pp30VatLineItem {
  final String sourceType; // 'ORDER', 'RETURN', 'PO', 'EXPENSE'
  final int sourceId;
  final DateTime docDate;
  final String docNo;
  final String refNo;
  final String partyName;
  final String partyTaxId;
  final double taxableBase;
  final double vatAmount;
  final double grandTotal;
  final String statusNote;
  final bool eligible;

  const Pp30VatLineItem({
    required this.sourceType,
    required this.sourceId,
    required this.docDate,
    required this.docNo,
    required this.refNo,
    required this.partyName,
    required this.partyTaxId,
    required this.taxableBase,
    required this.vatAmount,
    required this.grandTotal,
    required this.statusNote,
    required this.eligible,
  });
}

class Pp30MonthlyLedgerEntry {
  final String ym;
  final double openingCreditVat;
  final double manualSalesAdjVat;
  final double manualPurchaseAdjVat;
  final String filingStatus; // 'DRAFT' or 'FILED'
  final DateTime? filedAt;
  final String note;

  const Pp30MonthlyLedgerEntry({
    required this.ym,
    this.openingCreditVat = 0.0,
    this.manualSalesAdjVat = 0.0,
    this.manualPurchaseAdjVat = 0.0,
    this.filingStatus = 'DRAFT',
    this.filedAt,
    this.note = '',
  });
}

class Pp30Summary {
  final int year;
  final int month;
  final DateTime periodStart;
  final DateTime periodEnd;
  final DateTime paperDeadline;
  final DateTime eFilingDeadline;

  // Output VAT (ภาษีขาย)
  final double outputSalesBase;
  final double outputVat;
  final double salesReturnBase;
  final double salesReturnVat; // positive magnitude deducted from outputVat
  final double manualSalesAdjVat;
  final double netOutputVat;

  // Input VAT (ภาษีซื้อ)
  final double inputPurchaseBase;
  final double inputVat;
  final double manualPurchaseAdjVat;
  final double netInputVat;

  // Carry-forward & Net PP.30
  final double openingCreditVat;
  final double totalCreditAvailable;
  final double taxPayable;
  final double excessCarryForward;

  // Audit & readiness warnings
  final int verifiedSalesCount;
  final int unverifiedSalesCount;
  final double unverifiedSalesGross;
  final int pendingTaxInvoiceCount;
  final int cancelledTaxInvoiceCount;
  final int eligibleInputCount;
  final int pendingInputCount;
  final double pendingInputGross;
  final int disallowedInputCount;
  final double disallowedInputGross;
  final int openClaimsCount;

  final Pp30MonthlyLedgerEntry ledger;
  final List<Pp30VatLineItem> outputItems;
  final List<Pp30VatLineItem> inputItems;
  final List<Pp30VatLineItem> excludedItems;

  const Pp30Summary({
    required this.year,
    required this.month,
    required this.periodStart,
    required this.periodEnd,
    required this.paperDeadline,
    required this.eFilingDeadline,
    required this.outputSalesBase,
    required this.outputVat,
    required this.salesReturnBase,
    required this.salesReturnVat,
    required this.manualSalesAdjVat,
    required this.netOutputVat,
    required this.inputPurchaseBase,
    required this.inputVat,
    required this.manualPurchaseAdjVat,
    required this.netInputVat,
    required this.openingCreditVat,
    required this.totalCreditAvailable,
    required this.taxPayable,
    required this.excessCarryForward,
    required this.verifiedSalesCount,
    required this.unverifiedSalesCount,
    required this.unverifiedSalesGross,
    required this.pendingTaxInvoiceCount,
    required this.cancelledTaxInvoiceCount,
    required this.eligibleInputCount,
    required this.pendingInputCount,
    required this.pendingInputGross,
    required this.disallowedInputCount,
    required this.disallowedInputGross,
    required this.openClaimsCount,
    required this.ledger,
    required this.outputItems,
    required this.inputItems,
    required this.excludedItems,
  });

  bool get hasTaxPayable => taxPayable > 0.0;
  bool get hasReadyWarnings =>
      unverifiedSalesCount > 0 ||
      pendingTaxInvoiceCount > 0 ||
      pendingInputCount > 0 ||
      openClaimsCount > 0;
}
