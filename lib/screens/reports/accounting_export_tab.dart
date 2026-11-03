import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import '../../services/accounting_export_service.dart';
import '../../services/alert_service.dart';

/// â•”â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•—
/// â•‘  AccountingExportTab â€” à¸¨à¸¹à¸™à¸¢à¹Œà¸ªà¹ˆà¸‡à¸­à¸­à¸à¸šà¸±à¸à¸Šà¸µà¹à¸¥à¸°à¸ à¸²à¸©à¸µ (Phase 1)               â•‘
/// â•‘  à¹ƒà¸Šà¹‰à¸‡à¸²à¸™à¸ˆà¸²à¸à¸«à¸™à¹‰à¸² FinancialReportScreen à¹€à¸›à¹‡à¸™à¹à¸—à¹‡à¸šà¹ƒà¸«à¸¡à¹ˆ                       â•‘
/// â•šâ•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
class AccountingExportTab extends StatefulWidget {
  const AccountingExportTab({super.key});

  @override
  State<AccountingExportTab> createState() => _AccountingExportTabState();
}

class _AccountingExportTabState extends State<AccountingExportTab> {
  final _svc = AccountingExportService();
  // â”€â”€â”€ Date range state â”€â”€â”€
  DateTime _start = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _end = DateTime(
      DateTime.now().year, DateTime.now().month + 1, 0, 23, 59, 59);

  // â”€â”€â”€ Per-report loading states â”€â”€â”€
  final Map<String, bool> _loading = {};
  String? _lastZipPath;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // â”€â”€ à¸«à¸±à¸§à¸‚à¹‰à¸­ + à¸„à¸³à¸­à¸˜à¸´à¸šà¸²à¸¢ â”€â”€
          _buildHeader(),
          const SizedBox(height: 20),

          // â”€â”€ à¸•à¸±à¸§à¹€à¸¥à¸·à¸­à¸à¸Šà¹ˆà¸§à¸‡à¸§à¸±à¸™à¸—à¸µà¹ˆ â”€â”€
          _buildDateRangePicker(),
          const SizedBox(height: 24),

          // â”€â”€ à¸›à¸¸à¹ˆà¸¡à¸§à¸´à¹€à¸¨à¸© 1 à¸„à¸¥à¸´à¸ â”€â”€
          _buildMasterPackButton(),
          const SizedBox(height: 24),

          // â”€â”€ à¸à¸²à¸£à¹Œà¸” Export à¹à¸¢à¸à¸£à¸²à¸¢à¸«à¸¡à¸§à¸” â”€â”€
          _buildSectionTitle('ðŸ“‹ Export à¹à¸¢à¸à¸£à¸²à¸¢à¸«à¸¡à¸§à¸” (à¸à¸£à¸“à¸µà¸•à¹‰à¸­à¸‡à¸à¸²à¸£à¹€à¸‰à¸žà¸²à¸°à¸šà¸²à¸‡à¸£à¸²à¸¢à¸à¸²à¸£)'),
          const SizedBox(height: 12),
          _buildExportGrid(),
        ],
      ),
    );
  }

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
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
                  'à¸¨à¸¹à¸™à¸¢à¹Œà¸ªà¹ˆà¸‡à¸­à¸­à¸à¸šà¸±à¸à¸Šà¸µà¹à¸¥à¸°à¸ à¸²à¸©à¸µ',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'à¸œà¸¥à¸´à¸•à¹„à¸Ÿà¸¥à¹Œ Excel à¸•à¸²à¸¡à¸¡à¸²à¸•à¸£à¸à¸²à¸™à¸›à¸£à¸°à¸¡à¸§à¸¥à¸£à¸±à¸©à¸Žà¸²à¸à¸£ (à¸¡.87) â€¢ à¸ªà¹ˆà¸‡à¸ªà¸³à¸™à¸±à¸à¸‡à¸²à¸™à¸šà¸±à¸à¸Šà¸µà¹„à¸”à¹‰à¸—à¸±à¸™à¸—à¸µ',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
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
                  'à¸Šà¹ˆà¸§à¸‡à¸§à¸±à¸™à¸—à¸µà¹ˆ',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // â”€â”€ Quick presets â”€â”€
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _quickDateChip('à¹€à¸”à¸·à¸­à¸™à¸™à¸µà¹‰', () {
                  final now = DateTime.now();
                  setState(() {
                    _start = DateTime(now.year, now.month, 1);
                    _end = DateTime(now.year, now.month + 1, 0, 23, 59, 59);
                  });
                }),
                _quickDateChip('à¹€à¸”à¸·à¸­à¸™à¸—à¸µà¹ˆà¹à¸¥à¹‰à¸§', () {
                  final now = DateTime.now();
                  setState(() {
                    _start = DateTime(now.year, now.month - 1, 1);
                    _end = DateTime(now.year, now.month, 0, 23, 59, 59);
                  });
                }),
                _quickDateChip('à¹„à¸•à¸£à¸¡à¸²à¸ªà¸™à¸µà¹‰', () {
                  final now = DateTime.now();
                  final q = ((now.month - 1) ~/ 3) * 3 + 1;
                  setState(() {
                    _start = DateTime(now.year, q, 1);
                    _end = DateTime(now.year, q + 3, 0, 23, 59, 59);
                  });
                }),
                _quickDateChip('à¸›à¸µà¸™à¸µà¹‰ (à¸—à¸±à¹‰à¸‡à¸›à¸µ)', () {
                  final now = DateTime.now();
                  setState(() {
                    _start = DateTime(now.year, 1, 1);
                    _end = DateTime(now.year, 12, 31, 23, 59, 59);
                  });
                }),
                _quickDateChip('ðŸ“… à¸à¸³à¸«à¸™à¸”à¹€à¸­à¸‡...', () async {
                  final range = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now().add(const Duration(days: 1)),
                    initialDateRange: DateTimeRange(start: _start, end: _end),
                    locale: const Locale('th'),
                    helpText: 'à¹€à¸¥à¸·à¸­à¸à¸Šà¹ˆà¸§à¸‡à¸§à¸±à¸™à¸—à¸µà¹ˆ',
                    cancelText: 'à¸¢à¸à¹€à¸¥à¸´à¸',
                    confirmText: 'à¸•à¸à¸¥à¸‡',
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
            // â”€â”€ à¹à¸ªà¸”à¸‡à¸Šà¹ˆà¸§à¸‡à¸—à¸µà¹ˆà¹€à¸¥à¸·à¸­à¸ â”€â”€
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
                    '${DateFormat('d MMM yyyy', 'th').format(_start)} â€” ${DateFormat('d MMM yyyy', 'th').format(_end)}',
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

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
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
                  ? 'à¸à¸³à¸¥à¸±à¸‡à¸ªà¸£à¹‰à¸²à¸‡à¹„à¸Ÿà¸¥à¹Œ... à¹‚à¸›à¸£à¸”à¸£à¸­à¸ªà¸±à¸à¸„à¸£à¸¹à¹ˆ'
                  : 'ðŸ“¦  Export Monthly Accounting Pack (.ZIP)\n'
                      'à¸ªà¸£à¹‰à¸²à¸‡à¹„à¸Ÿà¸¥à¹Œ Excel à¸—à¸¸à¸à¸«à¸¡à¸§à¸”à¸£à¸§à¸¡à¹ƒà¸™ ZIP à¹€à¸”à¸µà¸¢à¸§ â€” à¸ªà¹ˆà¸‡à¸ªà¸³à¸™à¸±à¸à¸‡à¸²à¸™à¸šà¸±à¸à¸Šà¸µà¹„à¸”à¹‰à¸—à¸±à¸™à¸—à¸µ!',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 15, height: 1.5),
            ),
            onPressed: isLoading ? null : _runMasterExport,
          ),
        ),
        if (_lastZipPath != null) ...[
          const SizedBox(height: 10),
          TextButton.icon(
            icon: const Icon(Icons.folder_open),
            label: Text(
              'à¹€à¸›à¸´à¸”à¹„à¸Ÿà¸¥à¹Œ ZIP à¸¥à¹ˆà¸²à¸ªà¸¸à¸”: ${_lastZipPath!.split(Platform.pathSeparator).last}',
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
      final zip = await _svc.exportMonthlyAccountingPack(_start, _end);
      if (!mounted) return;
      if (zip != null) {
        setState(() => _lastZipPath = zip.path);
        AlertService.show(
          context: context,
          message: 'âœ… à¸ªà¸£à¹‰à¸²à¸‡à¹„à¸Ÿà¸¥à¹Œ ZIP à¸ªà¸³à¹€à¸£à¹‡à¸ˆ! à¸à¸”à¹€à¸›à¸´à¸”à¸«à¸£à¸·à¸­à¸¥à¸²à¸à¸ªà¹ˆà¸‡à¸ªà¸³à¸™à¸±à¸à¸‡à¸²à¸™à¸šà¸±à¸à¸Šà¸µà¹„à¸”à¹‰à¹€à¸¥à¸¢',
          type: 'success',
        );
        OpenFile.open(zip.path);
      } else {
        AlertService.show(
          context: context,
          message: 'âŒ à¹€à¸à¸´à¸”à¸‚à¹‰à¸­à¸œà¸´à¸”à¸žà¸¥à¸²à¸”à¹ƒà¸™à¸à¸²à¸£à¸ªà¸£à¹‰à¸²à¸‡à¹„à¸Ÿà¸¥à¹Œ à¸à¸£à¸¸à¸“à¸²à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸à¸²à¸£à¹€à¸Šà¸·à¹ˆà¸­à¸¡à¸•à¹ˆà¸­à¸à¸²à¸™à¸‚à¹‰à¸­à¸¡à¸¹à¸¥',
          type: 'error',
        );
      }
    } finally {
      if (mounted) setState(() => _loading['master'] = false);
    }
  }

  // â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•â•
  Widget _buildExportGrid() {
    final reports = [
      _ReportItem(
        id: 'vat_sales',
        icon: Icons.receipt_long,
        color: Colors.orange.shade700,
        title: 'à¸£à¸²à¸¢à¸‡à¸²à¸™à¸ à¸²à¸©à¸µà¸‚à¸²à¸¢',
        subtitle: 'à¸¡.87(1) â€¢ à¹ƒà¸šà¸à¸³à¸à¸±à¸šà¹€à¸•à¹‡à¸¡à¸£à¸¹à¸› + à¸¢à¹ˆà¸­',
        filename: 'VAT_Sales_Tax_Report',
        onExport: () async =>
            await _svc.buildSalesTaxReportPublic(_start, _end),
      ),
      _ReportItem(
        id: 'vat_purchase',
        icon: Icons.local_shipping,
        color: Colors.blue.shade700,
        title: 'à¸£à¸²à¸¢à¸‡à¸²à¸™à¸ à¸²à¸©à¸µà¸‹à¸·à¹‰à¸­',
        subtitle: 'à¸¡.87(2) â€¢ à¸šà¸´à¸¥à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ + à¹€à¸¥à¸‚à¹ƒà¸šà¸à¸³à¸à¸±à¸š',
        filename: 'VAT_Purchase_Tax_Report',
        onExport: () async =>
            await _svc.buildPurchaseTaxReportPublic(_start, _end),
      ),
      _ReportItem(
        id: 'stock_card',
        icon: Icons.inventory_2,
        color: Colors.teal.shade700,
        title: 'Stock Card (à¸¡.87)',
        subtitle: 'à¸„à¸§à¸²à¸¡à¹€à¸„à¸¥à¸·à¹ˆà¸­à¸™à¹„à¸«à¸§à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸¸à¸à¸£à¸²à¸¢à¸à¸²à¸£',
        filename: 'Stock_Card_Sec87',
        onExport: () async =>
            await _svc.buildStockCardReportPublic(_start, _end),
      ),
      _ReportItem(
        id: 'ending_inv',
        icon: Icons.warehouse,
        color: Colors.purple.shade700,
        title: 'à¸ªà¸´à¸™à¸„à¹‰à¸²à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­à¸ªà¸´à¹‰à¸™à¸‡à¸§à¸”',
        subtitle: 'à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸ªà¸•à¹‡à¸­à¸ à¸“ à¸ªà¸´à¹‰à¸™à¹€à¸”à¸·à¸­à¸™ â€¢ à¸›à¸´à¸”à¸‡à¸š',
        filename: 'Ending_Inventory',
        onExport: () async =>
            await _svc.buildEndingInventoryReportPublic(_end),
      ),
      _ReportItem(
        id: 'sales_recon',
        icon: Icons.account_balance_wallet,
        color: Colors.green.shade700,
        title: 'à¸à¸£à¸°à¸—à¸šà¸¢à¸­à¸”à¸£à¸²à¸¢à¸£à¸±à¸š',
        subtitle: 'Cash / QR-à¹‚à¸­à¸™ / à¹€à¸Šà¸·à¹ˆà¸­ â€¢ à¸à¸£à¸°à¸—à¸š Bank Statement',
        filename: 'Sales_Payment_Recon',
        onExport: () async =>
            await _svc.buildSalesPaymentReconReportPublic(_start, _end),
      ),
      _ReportItem(
        id: 'ar_aging',
        icon: Icons.people_alt,
        color: Colors.red.shade700,
        title: 'à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰à¸„à¸‡à¸„à¹‰à¸²à¸‡ (AR Aging)',
        subtitle: 'à¹à¸¢à¸à¸•à¸²à¸¡à¸­à¸²à¸¢à¸¸à¸«à¸™à¸µà¹‰ 0-30 / 31-60 / 61-90 / >90 à¸§à¸±à¸™',
        filename: 'AR_Aging_Report',
        onExport: () async => await _svc.buildArAgingReportPublic(_end),
      ),
          _ReportItem(
        id: 'wht_summary',
        icon: Icons.description,
        color: Colors.deepPurple.shade700,
        title: 'ภาษีหัก ณ ที่จ่าย (WHT)',
        subtitle: 'ภ.ง.ด.3/53 • ค่าเช่า 5%, ขนส่ง 1%, บริการ 3%',
        filename: 'WHT_Summary_PND3_53',
        onExport: () async => await _svc.buildWhtSummaryReportPublic(_start, _end),
      ),
      _ReportItem(
        id: 'payroll_summary',
        icon: Icons.badge,
        color: Colors.blueGrey.shade800,
        title: 'เงินเดือน & ประกันสังคม',
        subtitle: 'สรุปพนักงาน 7 คน + สมทบประกันสังคมนายจ้าง',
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
                label: Text(isLoading ? 'à¸à¸³à¸¥à¸±à¸‡à¸ªà¸£à¹‰à¸²à¸‡...' : 'Export .xlsx'),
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
          message: 'âœ… à¸ªà¸£à¹‰à¸²à¸‡ ${item.title} à¸ªà¸³à¹€à¸£à¹‡à¸ˆ',
          type: 'success',
        );
        OpenFile.open(file.path);
      } else {
        AlertService.show(
          context: context,
          message: 'âŒ à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸ªà¸£à¹‰à¸²à¸‡à¹„à¸Ÿà¸¥à¹Œà¹„à¸”à¹‰ à¸à¸£à¸¸à¸“à¸²à¸¥à¸­à¸‡à¹ƒà¸«à¸¡à¹ˆ',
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

// â”€â”€ Data class à¸ªà¸³à¸«à¸£à¸±à¸š Report Card â”€â”€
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
