import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import '../../services/accounting_export_service.dart';
import '../../services/alert_service.dart';
import 'dialogs/accounting_pack_preview.dart';
import 'dialogs/accounting_pack_options.dart';

/// ╔══════════════════════════════════════════════════════════════════════════╗
/// ║  AccountingExportTab — ศูนย์ส่งออกบัญชีและภาษี (Phase 1)               ║
/// ║  ใช้งานจากหน้า FinancialReportScreen เป็นแท็บใหม่                       ║
/// ╚══════════════════════════════════════════════════════════════════════════╝
class AccountingExportTab extends StatefulWidget {
  const AccountingExportTab({super.key, this.expensePlan = const [], this.planReady = true});
  final List<Map<String, dynamic>> expensePlan;
  final bool planReady;

  @override
  State<AccountingExportTab> createState() => _AccountingExportTabState();
}

class _AccountingExportTabState extends State<AccountingExportTab> {
  final _svc = AccountingExportService();
  // ─── Date range state ───
  DateTime _start = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _end = DateTime(
      DateTime.now().year, DateTime.now().month + 1, 0, 23, 59, 59);

  // ─── Per-report loading states ───
  final Map<String, bool> _loading = {};
  String? _lastZipPath;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── หัวข้อ + คำอธิบาย ──
          _buildHeader(),
          const SizedBox(height: 20),

          // ── ตัวเลือกช่วงวันที่ ──
          _buildDateRangePicker(),
          const SizedBox(height: 24),

          // ── ปุ่มวิเศษ 1 คลิก ──
          _buildMasterPackButton(),
          const SizedBox(height: 24),

          // ── การ์ด Export แยกรายหมวด ──
          _buildSectionTitle('📋 Export แยกรายหมวด (กรณีต้องการเฉพาะบางรายการ)'),
          const SizedBox(height: 12),
          _buildExportGrid(),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Colors.indigo.shade700, Colors.indigo.shade500],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.account_balance, color: Colors.white, size: 36),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ศูนย์ส่งออกบัญชีและภาษี',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'ดึงข้อมูลจาก POS จริง • ฉบับร่างเตรียมบริษัท/จด VAT • ช่องภาษีที่ขาดข้อมูลต้องตรวจเอกสาร',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildDateRangePicker() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.date_range, color: Colors.indigo),
                const SizedBox(width: 8),
                const Text(
                  'ช่วงวันที่',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // ── Quick presets ──
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _quickDateChip('เดือนนี้', () {
                  final now = DateTime.now();
                  setState(() {
                    _start = DateTime(now.year, now.month, 1);
                    _end = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
                  });
                }),
                _quickDateChip('เดือนที่แล้ว', () {
                  final now = DateTime.now();
                  setState(() {
                    _start = DateTime(now.year, now.month - 1, 1);
                    _end = DateTime(now.year, now.month, 0, 23, 59, 59);
                  });
                }),
                _quickDateChip('ไตรมาสนี้', () {
                  final now = DateTime.now();
                  final q = ((now.month - 1) ~/ 3) * 3 + 1;
                  setState(() {
                    _start = DateTime(now.year, q, 1);
                    _end = DateTime(now.year, q + 3, 0, 23, 59, 59);
                  });
                }),
                _quickDateChip('ปีนี้ (ทั้งปี)', () {
                  final now = DateTime.now();
                  setState(() {
                    _start = DateTime(now.year, 1, 1);
                    _end = DateTime(now.year, 12, 31, 23, 59, 59);
                  });
                }),
                _quickDateChip('📅 กำหนดเอง...', () async {
                  final range = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now().add(const Duration(days: 1)),
                    initialDateRange: DateTimeRange(start: _start, end: _end),
                    locale: const Locale('th'),
                    helpText: 'เลือกช่วงวันที่',
                    cancelText: 'ยกเลิก',
                    confirmText: 'ตกลง',
                  );
                  if (range != null && mounted) {
                    setState(() {
                      _start = range.start;
                      _end = DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59);
                    });
                  }
                }, isPrimary: false),
              ],
            ),
            const SizedBox(height: 12),
            // ── แสดงช่วงที่เลือก ──
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.indigo.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.indigo.shade200),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.calendar_today, size: 16, color: Colors.indigo),
                  const SizedBox(width: 8),
                  Text(
                    '${DateFormat('d MMM yyyy', 'th').format(_start)} — ${DateFormat('d MMM yyyy', 'th').format(_end)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.indigo,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _quickDateChip(String label, VoidCallback onTap,
      {bool isPrimary = true}) {
    return ActionChip(
      label: Text(label),
      backgroundColor: isPrimary ? Colors.indigo.shade50 : Colors.grey.shade100,
      labelStyle: TextStyle(
        color: isPrimary ? Colors.indigo.shade700 : Colors.grey.shade700,
        fontWeight: FontWeight.w500,
      ),
      side: BorderSide(
          color: isPrimary ? Colors.indigo.shade200 : Colors.grey.shade300),
      onPressed: onTap,
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildMasterPackButton() {
    final isLoading = _loading['master'] == true;
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.green.shade600,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 18),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              elevation: 4,
            ),
            icon: isLoading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2))
                : const Icon(Icons.archive, size: 28),
            label: Text(
              isLoading
                  ? 'กำลังสร้างไฟล์... โปรดรอสักครู่'
                  : '📦  Export Monthly Accounting Pack (.ZIP)\n'
                      'ดูตัวอย่าง PDF ทุกหมวด + Excel และแผนค่าใช้จ่าย สำหรับส่งบัญชี',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, height: 1.5),
            ),
            onPressed: isLoading || !widget.planReady ? null : _runMasterExport,
          ),
        ),
        if (_lastZipPath != null) ...[
          const SizedBox(height: 10),
          TextButton.icon(
            icon: const Icon(Icons.folder_open),
            label: Text(
              'เปิดไฟล์ ZIP ล่าสุด: ${_lastZipPath!.split(Platform.pathSeparator).last}',
              overflow: TextOverflow.ellipsis,
            ),
            onPressed: () => OpenFile.open(_lastZipPath!),
          ),
        ],
      ],
    );
  }

  Future<void> _runMasterExport() async {
    setState(() => _loading['master'] = true);
    try {
      final options = await showAccountingPackOptions(context);
      if (options == null || !mounted) return;
      final service = AccountingExportService(companyProfile: options.company);
      final zip = await service.exportMonthlyAccountingPack(_start, _end,
          includePreview: true, expensePlan: widget.expensePlan, bankStatements: options.statements);
      if (!mounted) return;
      if (zip != null) {
        setState(() => _lastZipPath = zip.path);
        AlertService.show(
          context: context,
          message: '✅ สร้างไฟล์ ZIP สำเร็จ! กดเปิดหรือลากส่งสำนักงานบัญชีได้เลย',
          type: 'success',
        );
        final bytes = await File(service.lastPreviewPath!).readAsBytes();
        if (!mounted) return;
        await showAccountingPackPreview(context, bytes: bytes,
            title: 'ชุดข้อมูลส่งสำนักงานบัญชี', archive: zip);
      } else {
        AlertService.show(
          context: context,
          message: service.lastError ?? 'สร้างชุดเอกสารไม่ครบ กรุณาตรวจสอบฐานข้อมูล',
          type: 'error',
        );
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(context: context,
            message: 'เปิดชุดเอกสารไม่สำเร็จ: $e', type: 'error');
      }
    } finally {
      if (mounted) setState(() => _loading['master'] = false);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildExportGrid() {
    final reports = [
      _ReportItem(
        id: 'vat_sales',
        icon: Icons.receipt_long,
        color: Colors.orange.shade700,
        title: 'รายงานภาษีขาย',
        subtitle: 'ยอดบิลตรงกับ POS • VAT ตามข้อมูลที่บันทึก',
        filename: 'VAT_Sales_Tax_Report',
        onExport: () async =>
            await _svc.buildSalesTaxReportPublic(_start, _end),
      ),
      _ReportItem(
        id: 'vat_purchase',
        icon: Icons.local_shipping,
        color: Colors.blue.shade700,
        title: 'รายงานภาษีซื้อ',
        subtitle: 'ยอด PO รับแล้วตรงหน้าการเงิน • รอตรวจภาษีซื้อ',
        filename: 'VAT_Purchase_Tax_Report',
        onExport: () async =>
            await _svc.buildPurchaseTaxReportPublic(_start, _end),
      ),
      _ReportItem(
        id: 'stock_card',
        icon: Icons.inventory_2,
        color: Colors.teal.shade700,
        title: 'ความเคลื่อนไหวสต็อกตาม POS',
        subtitle: 'ความเคลื่อนไหวสินค้าทุกรายการ',
        filename: 'Stock_Card_Sec87',
        onExport: () async =>
            await _svc.buildStockCardReportPublic(_start, _end),
      ),
      _ReportItem(
        id: 'ending_inv',
        icon: Icons.warehouse,
        color: Colors.purple.shade700,
        title: 'สินค้าคงเหลือปัจจุบัน',
        subtitle: 'จำนวน × ทุนปัจจุบัน • ไม่ใช่ยอดย้อนหลัง',
        filename: 'Ending_Inventory',
        onExport: () async =>
            await _svc.buildEndingInventoryReportPublic(_end),
      ),
      _ReportItem(
        id: 'sales_recon',
        icon: Icons.account_balance_wallet,
        color: Colors.green.shade700,
        title: 'กระทบยอดรายรับ',
        subtitle: 'รับเงินจริงตาม POS • หักเงินทอน + รับชำระหนี้',
        filename: 'Sales_Payment_Recon',
        onExport: () async =>
            await _svc.buildSalesPaymentReconReportPublic(_start, _end),
      ),
      _ReportItem(
        id: 'ar_aging',
        icon: Icons.people_alt,
        color: Colors.red.shade700,
        title: 'ลูกหนี้คงค้าง (AR Aging)',
        subtitle: 'ยอดปัจจุบัน • แยกอายุบิล ไม่ใช่ยอดย้อนหลัง',
        filename: 'AR_Aging_Report',
        onExport: () async => await _svc.buildArAgingReportPublic(_end),
      ),
          _ReportItem(
        id: 'wht_summary',
        icon: Icons.description,
        color: Colors.deepPurple.shade700,
        title: 'ภาษีหัก ณ ที่จ่าย (WHT)',
        subtitle: 'รายจ่ายจริงจาก POS • รอจำแนก WHT โดยบัญชี',
        filename: 'WHT_Summary_PND3_53',
        onExport: () async => await _svc.buildWhtSummaryReportPublic(_start, _end),
      ),
      _ReportItem(
        id: 'payroll_summary',
        icon: Icons.badge,
        color: Colors.blueGrey.shade800,
        title: 'เงินเดือน & ประกันสังคม',
        subtitle: 'ยอดงวดเงินเดือนที่บันทึกจริง • ไม่ประมาณการ',
        filename: 'Monthly_Payroll_Ledger',
        onExport: () async => await _svc.buildPayrollSummaryReportPublic(_start, _end),
      ),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 380,
        mainAxisExtent: 180,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: reports.length,
      itemBuilder: (ctx, i) => _buildReportCard(reports[i]),
    );
  }

  Widget _buildReportCard(_ReportItem item) {
    final isLoading = _loading[item.id] == true;
    return Card(
      elevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: item.color.withValues(alpha: 0.12),
                  child: Icon(item.icon, color: item.color, size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.title,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14)),
                      Text(item.subtitle,
                          style: TextStyle(
                              color: Colors.grey.shade600, fontSize: 11)),
                    ],
                  ),
                ),
              ],
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: item.color,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                icon: isLoading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.download, size: 18),
                label: Text(isLoading ? 'กำลังสร้าง...' : 'Export .xlsx'),
                onPressed: isLoading ? null : () => _runSingleExport(item),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _runSingleExport(_ReportItem item) async {
    setState(() => _loading[item.id] = true);
    try {
      final file = await item.onExport();
      if (!mounted) return;
      if (file != null) {
        AlertService.show(
          context: context,
          message: '✅ สร้าง ${item.title} สำเร็จ',
          type: 'success',
        );
        OpenFile.open(file.path);
      } else {
        AlertService.show(
          context: context,
          message: '❌ ไม่สามารถสร้างไฟล์ได้ กรุณาลองใหม่',
          type: 'error',
        );
      }
    } finally {
      if (mounted) setState(() => _loading[item.id] = false);
    }
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontWeight: FontWeight.bold,
        fontSize: 15,
        color: Colors.black87,
      ),
    );
  }
}

// ── Data class สำหรับ Report Card ──
class _ReportItem {
  final String id;
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String filename;
  final Future<File?> Function() onExport;

  const _ReportItem({
    required this.id,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.filename,
    required this.onExport,
  });
}
