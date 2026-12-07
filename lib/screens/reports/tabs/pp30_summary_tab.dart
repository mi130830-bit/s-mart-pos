import 'dart:io';
import 'package:excel/excel.dart' show Excel;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';

import '../../../models/pp30_summary.dart';
import '../../../services/alert_service.dart';
import '../../../services/pdf/accounting_pack_pdf.dart';
import '../../../services/pp30_service.dart';
import '../dialogs/accounting_pack_preview.dart';

/// Tab 4 in TaxDocumentHubScreen: Monthly PP.30 (ภ.พ.30) VAT Summary & Audit.
class Pp30SummaryTab extends StatefulWidget {
  final int initialYear;
  final int initialMonth;

  const Pp30SummaryTab({
    super.key,
    required this.initialYear,
    required this.initialMonth,
  });

  @override
  State<Pp30SummaryTab> createState() => _Pp30SummaryTabState();
}

class _Pp30SummaryTabState extends State<Pp30SummaryTab> {
  final Pp30Service _service = Pp30Service();
  final _nf = NumberFormat('#,##0.00');
  final _df = DateFormat('dd/MM/yyyy');

  late int _year;
  late int _month;
  bool _loading = false;
  bool _exporting = false;
  Pp30Summary? _summary;
  int _detailTab = 0; // 0=Output, 1=Input, 2=Excluded/Pending

  @override
  void initState() {
    super.initState();
    _year = widget.initialYear;
    _month = widget.initialMonth;
    _loadData();
  }

  @override
  void didUpdateWidget(covariant Pp30SummaryTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialYear != oldWidget.initialYear ||
        widget.initialMonth != oldWidget.initialMonth) {
      _year = widget.initialYear;
      _month = widget.initialMonth;
      _loadData();
    }
  }

  Future<void> _loadData() async {
    setState(() => _loading = true);
    try {
      final summary = await _service.buildMonthlySummary(_year, _month);
      if (!mounted) return;
      setState(() => _summary = summary);
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'โหลดสรุป ภ.พ.30 ไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _copy(String label, double value) {
    final text = value.toStringAsFixed(2);
    Clipboard.setData(ClipboardData(text: text));
    AlertService.show(
      context: context,
      message: 'คัดลอก $label: $text',
      type: 'success',
    );
  }

  Future<void> _pullPrevCarryForward() async {
    final summary = _summary;
    if (summary == null) return;
    setState(() => _loading = true);
    try {
      final prevCredit =
          await _service.loadPreviousMonthCarryForward(_year, _month);
      await _service.saveLedger(Pp30MonthlyLedgerEntry(
        ym: summary.ledger.ym,
        openingCreditVat: prevCredit,
        manualSalesAdjVat: summary.ledger.manualSalesAdjVat,
        manualPurchaseAdjVat: summary.ledger.manualPurchaseAdjVat,
        filingStatus: summary.ledger.filingStatus,
        filedAt: summary.ledger.filedAt,
        note: summary.ledger.note,
      ));
      await _loadData();
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'ดึงภาษีซื้อยกมาจากเดือนก่อน: ฿${_nf.format(prevCredit)}',
          type: 'success',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        AlertService.show(
          context: context,
          message: 'ดึงยอดยกมาไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    }
  }

  Future<void> _showAdjustDialog(Pp30Summary summary) async {
    final openingCtrl = TextEditingController(
        text: summary.ledger.openingCreditVat.toStringAsFixed(2));
    final salesAdjCtrl = TextEditingController(
        text: summary.ledger.manualSalesAdjVat.toStringAsFixed(2));
    final purchaseAdjCtrl = TextEditingController(
        text: summary.ledger.manualPurchaseAdjVat.toStringAsFixed(2));
    final noteCtrl = TextEditingController(text: summary.ledger.note);
    String filingStatus = summary.ledger.filingStatus;
    DateTime? filedAt = summary.ledger.filedAt;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          title: Text('ปรับปรุง ภ.พ.30 งวด ${summary.ledger.ym}'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: openingCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'ภาษีซื้อยกมาจากเดือนก่อน (บาท)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: salesAdjCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true, signed: true),
                    decoration: const InputDecoration(
                      labelText: 'ปรับปรุงภาษีขายเพิ่ม/ลด (+/- บาท)',
                      helperText: 'ใส่ค่าลบหากมีใบลดหนี้กระดาษเพิ่มเติม',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: purchaseAdjCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                        decimal: true, signed: true),
                    decoration: const InputDecoration(
                      labelText: 'ปรับปรุงภาษีซื้อเพิ่ม/ลด (+/- บาท)',
                      helperText: 'ใส่ค่าลบหากได้รับใบลดหนี้ซื้อจากผู้ขาย',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: filingStatus,
                    decoration: const InputDecoration(
                      labelText: 'สถานะการยื่น ภ.พ.30',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'DRAFT', child: Text('ฉบับร่าง (รอตรวจ/รอยื่น)')),
                      DropdownMenuItem(value: 'FILED', child: Text('ยื่นแบบแล้ว (Filed)')),
                    ],
                    onChanged: (v) => setDlgState(() {
                      filingStatus = v ?? 'DRAFT';
                      if (filingStatus == 'FILED') {
                        filedAt ??= DateTime.now();
                      }
                    }),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'หมายเหตุงวดภาษี',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ยกเลิก'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('บันทึก'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      await _service.saveLedger(Pp30MonthlyLedgerEntry(
        ym: summary.ledger.ym,
        openingCreditVat: double.tryParse(openingCtrl.text) ?? 0.0,
        manualSalesAdjVat: double.tryParse(salesAdjCtrl.text) ?? 0.0,
        manualPurchaseAdjVat: double.tryParse(purchaseAdjCtrl.text) ?? 0.0,
        filingStatus: filingStatus,
        filedAt: filingStatus == 'FILED' ? (filedAt ?? DateTime.now()) : null,
        note: noteCtrl.text.trim(),
      ));
      await _loadData();
    }
    openingCtrl.dispose();
    salesAdjCtrl.dispose();
    purchaseAdjCtrl.dispose();
    noteCtrl.dispose();
  }

  Future<void> _export({required bool previewPdf}) async {
    final summary = _summary;
    if (summary == null) return;
    setState(() => _exporting = true);
    File? file;
    try {
      file = await _service.exportPp30Excel(summary);
      if (!mounted) return;
      if (previewPdf) {
        final bytes = await AccountingPackPdf().generate(
          [Excel.decodeBytes(await file.readAsBytes())],
          start: summary.periodStart,
          end: summary.periodEnd,
        );
        if (!mounted) return;
        await showAccountingPackPreview(
          context,
          bytes: bytes,
          title: 'สรุป ภ.พ.30 งวด ${summary.ledger.ym}',
          workbook: file,
        );
      } else {
        AlertService.show(
          context: context,
          message: 'สร้างไฟล์ Excel สรุป ภ.พ.30 สำเร็จ',
          type: 'success',
        );
        OpenFile.open(file.path);
        file = null; // keep opened file
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'ส่งออก ภ.พ.30 ไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    } finally {
      if (previewPdf && file != null) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _summary == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final summary = _summary;
    if (summary == null) {
      return Center(
        child: ElevatedButton(
          onPressed: _loadData,
          child: const Text('โหลดข้อมูล ภ.พ.30 ใหม่'),
        ),
      );
    }

    final detailList = _detailTab == 0
        ? summary.outputItems
        : _detailTab == 1
            ? summary.inputItems
            : summary.excludedItems;

    return RefreshIndicator(
      onRefresh: _loadData,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildTopBanner(summary),
            const SizedBox(height: 14),
            if (summary.hasReadyWarnings || summary.disallowedInputCount > 0)
              _buildWarningsBanner(summary),
            const SizedBox(height: 14),
            _buildSummaryFormulaCard(summary),
            const SizedBox(height: 16),
            _buildDetailSection(summary, detailList),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBanner(Pp30Summary s) {
    final isPayable = s.hasTaxPayable;
    final netLabel = isPayable
        ? 'ภาษีที่ต้องชำระเพิ่ม (ภ.พ.30)'
        : 'ภาษีชำระเกิน / ยกไปเดือนถัดไป';
    final netValue = isPayable ? s.taxPayable : s.excessCarryForward;
    final netColor = isPayable ? Colors.deepOrange.shade700 : Colors.teal.shade700;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'สรุปภาษีมูลค่าเพิ่ม ภ.พ.30 (เฉพาะฝั่งบริษัท COMPANY)',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      Chip(
                        label: Text(
                          s.ledger.filingStatus == 'FILED' ? 'ยื่นแล้ว' : 'ฉบับร่าง',
                          style: const TextStyle(color: Colors.white, fontSize: 11),
                        ),
                        backgroundColor: s.ledger.filingStatus == 'FILED'
                            ? Colors.green
                            : Colors.indigo,
                        padding: EdgeInsets.zero,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'งวด ${_df.format(s.periodStart)} - ${_df.format(s.periodEnd)} • '
                    'ยื่นกระดาษภายใน ${_df.format(s.paperDeadline)} • '
                    'e-Filing ภายใน ${_df.format(s.eFilingDeadline)}',
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: netColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: netColor.withValues(alpha: 0.35)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(netLabel,
                      style: TextStyle(
                          fontSize: 12,
                          color: netColor,
                          fontWeight: FontWeight.w600)),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('฿${_nf.format(netValue)}',
                          style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: netColor)),
                      IconButton(
                        icon: Icon(Icons.copy, size: 16, color: netColor),
                        tooltip: 'คัดลอกยอดสุทธิ',
                        onPressed: () => _copy(netLabel, netValue),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWarningsBanner(Pp30Summary s) {
    final notes = <String>[
      if (s.unverifiedSalesCount > 0)
        '• บิลขายขาด Snapshot/ใบกำกับเต็มรูป ${s.unverifiedSalesCount} บิล (฿${_nf.format(s.unverifiedSalesGross)}) ยังไม่ถูกรวมเป็นภาษีขาย',
      if (s.pendingTaxInvoiceCount > 0)
        '• มีคำขอออกใบกำกับภาษีรออนุมัติ (PENDING) ${s.pendingTaxInvoiceCount} ใบ',
      if (s.pendingInputCount > 0)
        '• PO/รายจ่ายที่ขาดเลขใบกำกับ หรือวันที่ใบกำกับไม่ตรงงวด ${s.pendingInputCount} รายการ (฿${_nf.format(s.pendingInputGross)}) ยังไม่นับภาษีซื้อ',
      if (s.disallowedInputCount > 0)
        '• ภาษีซื้อต้องห้าม (ม.82/5) ${s.disallowedInputCount} รายการ (฿${_nf.format(s.disallowedInputGross)}) ถูกกันออกแล้ว',
      if (s.openClaimsCount > 0)
        '• มีรายการเคลม/คืนซัพพลายเออร์ ${s.openClaimsCount} รายการในงวด ตรวจใบลดหนี้ซื้อ (CN) ก่อนยื่นจริง',
    ];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.amber.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'จุดตรวจสอบความครบถ้วนก่อนยื่น ภ.พ.30',
            style: TextStyle(
                fontWeight: FontWeight.bold, color: Colors.amber.shade900),
          ),
          const SizedBox(height: 4),
          for (final n in notes)
            Text(n, style: TextStyle(fontSize: 12.5, color: Colors.amber.shade900)),
        ],
      ),
    );
  }

  Widget _buildSummaryFormulaCard(Pp30Summary s) {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'ตารางคำนวณตามแบบ ภ.พ.30 (ประมวลรัษฎากร ม.82/3)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.history, size: 16),
                      label: const Text('ดึงเครดิตยกมาจากเดือนก่อน'),
                      onPressed: _loading ? null : _pullPrevCarryForward,
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.edit_note, size: 18),
                      label: const Text('ปรับปรุงยอด / สถานะยื่น'),
                      onPressed: () => _showAdjustDialog(s),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                      label: const Text('ดูตัวอย่าง PDF'),
                      onPressed:
                          _exporting ? null : () => _export(previewPdf: true),
                    ),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.download, size: 18),
                      label: const Text('Export .xlsx'),
                      onPressed:
                          _exporting ? null : () => _export(previewPdf: false),
                    ),
                  ],
                ),
              ],
            ),
            const Divider(height: 20),
            _lineRow('1. ยอดขายที่ต้องเสียภาษี 7% (ก่อน VAT)',
                s.outputSalesBase, 'ฐานภาษีขาย ${s.verifiedSalesCount} บิล'),
            _lineRow('2. ภาษีขายตามบิล (7%)', s.outputVat, 'Output VAT'),
            _lineRow('3. หัก ภาษีขายจากบิลคืนสินค้า / ลดหนี้',
                -s.salesReturnVat, 'ฐานคืน ฿${_nf.format(s.salesReturnBase)}'),
            if (s.manualSalesAdjVat != 0)
              _lineRow('4. ปรับปรุงภาษีขายด้วยมือ', s.manualSalesAdjVat, ''),
            _lineRow('5. รวมภาษีขายสุทธิเดือนนี้ (ข้อ 5)', s.netOutputVat, '',
                bold: true, copyable: true),
            const Divider(height: 16),
            _lineRow('6. ยอดซื้อที่มีสิทธิหักภาษีซื้อ (ก่อน VAT)',
                s.inputPurchaseBase, 'พร้อมเคลม ${s.eligibleInputCount} รายการ'),
            _lineRow('7. ภาษีซื้อเดือนนี้ (ข้อ 7)', s.inputVat, 'Input VAT',
                copyable: true),
            if (s.manualPurchaseAdjVat != 0)
              _lineRow('8. ปรับปรุงภาษีซื้อด้วยมือ', s.manualPurchaseAdjVat, ''),
            _lineRow('9. บวก ภาษีซื้อยกมาจากเดือนก่อน (ข้อ 10)',
                s.openingCreditVat, ''),
            _lineRow('10. รวมภาษีซื้อทั้งสิ้นที่ใช้หักได้',
                s.totalCreditAvailable, '',
                bold: true),
            const Divider(height: 16),
            _lineRow(
              s.hasTaxPayable
                  ? '11. ภาษีที่ต้องชำระเพิ่มสุทธิ (ข้อ 11)'
                  : '12. ภาษีชำระเกิน / ยกไปเครดิตเดือนถัดไป (ข้อ 12)',
              s.hasTaxPayable ? s.taxPayable : s.excessCarryForward,
              '',
              bold: true,
              copyable: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _lineRow(String label, double amount, String note,
      {bool bold = false, bool copyable = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(label,
                style: TextStyle(
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
          ),
          Expanded(
            flex: 2,
            child: Text(note,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12)),
          ),
          SizedBox(
            width: 140,
            child: Text(
              _nf.format(amount),
              textAlign: TextAlign.right,
              style: TextStyle(
                  fontWeight: bold ? FontWeight.bold : FontWeight.w500),
            ),
          ),
          SizedBox(
            width: 36,
            child: copyable
                ? IconButton(
                    icon: const Icon(Icons.copy, size: 15),
                    tooltip: 'คัดลอก',
                    onPressed: () => _copy(label, amount),
                  )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildDetailSection(Pp30Summary s, List<Pp30VatLineItem> list) {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text('ภาษีขาย (${s.outputItems.length})'),
                  selected: _detailTab == 0,
                  onSelected: (_) => setState(() => _detailTab = 0),
                ),
                ChoiceChip(
                  label: Text('ภาษีซื้อที่มีสิทธิ (${s.inputItems.length})'),
                  selected: _detailTab == 1,
                  onSelected: (_) => setState(() => _detailTab = 1),
                ),
                ChoiceChip(
                  label: Text('รอตรวจ / ต้องห้าม (${s.excludedItems.length})'),
                  selected: _detailTab == 2,
                  onSelected: (_) => setState(() => _detailTab = 2),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (list.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text('ไม่มีรายการในหมวดนี้')),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('วันที่')),
                    DataColumn(label: Text('เลขใบกำกับ/เอกสาร')),
                    DataColumn(label: Text('อ้างอิง')),
                    DataColumn(label: Text('คู่ค้า / ลูกค้า')),
                    DataColumn(label: Text('เลข 13 หลัก')),
                    DataColumn(label: Text('ฐานภาษี'), numeric: true),
                    DataColumn(label: Text('VAT 7%'), numeric: true),
                    DataColumn(label: Text('ยอดรวม'), numeric: true),
                    DataColumn(label: Text('หมายเหตุ')),
                  ],
                  rows: list.take(200).map((it) {
                    return DataRow(cells: [
                      DataCell(Text(_df.format(it.docDate))),
                      DataCell(Text(it.docNo)),
                      DataCell(Text(it.refNo)),
                      DataCell(Text(it.partyName)),
                      DataCell(Text(it.partyTaxId)),
                      DataCell(Text(_nf.format(it.taxableBase))),
                      DataCell(Text(_nf.format(it.vatAmount))),
                      DataCell(Text(_nf.format(it.grandTotal))),
                      DataCell(Text(it.statusNote)),
                    ]);
                  }).toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
