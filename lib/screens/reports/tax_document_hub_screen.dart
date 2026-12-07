import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../widgets/common/slip_attachment_widget.dart';

import 'package:excel/excel.dart' show Excel;
import '../../services/pdf/accounting_pack_pdf.dart';
import '../../services/pdf/substitute_receipt_pdf.dart';
import '../../services/slip_storage_service.dart';
import '../../services/alert_service.dart';
import '../../repositories/purchase_repository.dart';
import 'accounting_export_tab.dart';
import 'tabs/wht_filing_tab.dart';
import 'tabs/pp30_summary_tab.dart';
import '../../services/accounting_export_service.dart';
import 'dialogs/accounting_pack_preview.dart';
import 'dialogs/accounting_pack_options.dart';
import 'dialogs/tax_persons_manager_dialog.dart';
import 'dialogs/weekly_payroll_voucher_dialog.dart';
import '../../services/accounting_plan_reference.dart';
import '../../state/auth_provider.dart';
import 'tax_expense_item_model.dart';
part 'tax_hub_plan_section_part.dart';
part 'tax_hub_expense_dialogs_part.dart';
part 'tax_hub_receipt_audit_part.dart';

/// ╔══════════════════════════════════════════════════════════════════════════╗

/// ╔══════════════════════════════════════════════════════════════════════════╗
/// ║  TaxDocumentHubScreen — ศูนย์จัดการเอกสารภาษี 3 ประสาน & ส่งออกบัญชี    ║
/// ║  แท็บ 1: 🛡️ จัดการเอกสารภาษี & แผนจัดสรรค่าใช้จ่าย 3 หมวด (เช่า/ปรึกษา/เงินเดือน)║
/// ║  แท็บ 2: 📦 ศูนย์ส่งออกบัญชี & ภาษี (Accounting & Tax Export Center)     ║
/// ╚══════════════════════════════════════════════════════════════════════════╝
class TaxDocumentHubScreen extends ConsumerStatefulWidget {
  final int initialTabIndex;
  const TaxDocumentHubScreen({super.key, this.initialTabIndex = 0});

  @override
  ConsumerState<TaxDocumentHubScreen> createState() =>
      _TaxDocumentHubScreenState();
}

class _TaxDocumentHubScreenState extends ConsumerState<TaxDocumentHubScreen> {
  final PurchaseRepository _purchaseRepo = PurchaseRepository();

  int _selectedYear = DateTime.now().year;
  int _selectedMonth = DateTime.now().month;
  bool _isLoading = false;
  bool _creatingAccountingPack = false;
  bool _expensePlanLoaded = false;
  List<Map<String, dynamic>> _paidOrders = [];

  final _currencyFmt = NumberFormat('#,##0.00');
  String _f(double val) => _currencyFmt.format(val);

  // ══════════════════════════════════════════════════════════════════════════
  // 📋 รายชื่อบุคคลสำหรับ Auto-Fill ข้อมูล (โหลด/แก้ไขได้จากฐานข้อมูล)
  // ══════════════════════════════════════════════════════════════════════════
  List<Map<String, String>> _familyMasterPersons = [];

  Future<void> _loadMasterPersons() async {
    final list = await TaxPersonStorage.loadPersons();
    if (mounted) {
      setState(() => _familyMasterPersons = list);
    }
  }

  // รายการค่าใช้จ่าย 3 หมวด
  List<TaxExpenseItem> _expenseItems = [];

  @override
  void initState() {
    super.initState();
    _loadMasterPersons();
    _loadExpenseItems();
    _loadData();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 💾 โหลดและบันทึกข้อมูล SharedPreferences
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> _loadExpenseItems() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final decoded = await loadAccountingPlan(prefs);
      if (mounted) {
        setState(() {
          _expenseItems = decoded.map(TaxExpenseItem.fromJson).toList();
          _expensePlanLoaded = true;
        });
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(context: context, message: 'โหลดแผนไม่สำเร็จ: $e', type: 'error');
      }
    }
  }
  Future<void> _saveExpenseItems() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonList = _expenseItems.map((e) => e.toJson()).toList();
      await prefs.setString(
          'tax_family_expense_items_v2', jsonEncode(jsonList));
    } catch (e) {
      debugPrint('Error saving expense items: $e');
    }
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final start = DateTime(_selectedYear, _selectedMonth, 1);
      final end = DateTime(_selectedYear, _selectedMonth + 1, 0, 23, 59, 59);
      final orders = await _purchaseRepo.getPaidPOsByDateRange(start, end);
      if (mounted) {
        setState(() {
          _paidOrders = orders;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading TaxDocumentHub data: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 🖥️ UI Main Builder
  // ══════════════════════════════════════════════════════════════════════════
  void _applyState(VoidCallback fn) { if (mounted) setState(fn); }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final bool canManagePersons =
        auth.hasSubPermission('access_tax_documents', 'tax_manage_persons');
    final bool showExpensePlan =
        auth.hasSubPermission('access_tax_documents', 'tax_expense_plan');
    final bool showSubstituteReceipt =
        auth.hasSubPermission('access_tax_documents', 'tax_substitute_receipt');
    final bool showWeeklyPayroll =
        auth.hasSubPermission('access_tax_documents', 'tax_weekly_payroll');
    final bool showPoSlipAudit =
        auth.hasSubPermission('access_tax_documents', 'tax_po_slip_audit');

    final bool showTab1 = showExpensePlan ||
        showSubstituteReceipt ||
        showWeeklyPayroll ||
        showPoSlipAudit;
    final bool showTab2 = auth.hasSubPermission(
            'access_tax_documents', 'tax_export_master_pack') ||
        auth.hasSubPermission('access_tax_documents', 'tax_export_vat_sales') ||
        auth.hasSubPermission(
            'access_tax_documents', 'tax_export_vat_purchase') ||
        auth.hasSubPermission('access_tax_documents', 'tax_export_stock_card') ||
        auth.hasSubPermission('access_tax_documents', 'tax_export_ending_inv') ||
        auth.hasSubPermission(
            'access_tax_documents', 'tax_export_sales_recon') ||
        auth.hasSubPermission('access_tax_documents', 'tax_export_ar_aging') ||
        auth.hasSubPermission(
            'access_tax_documents', 'tax_export_wht_summary') ||
        auth.hasSubPermission(
            'access_tax_documents', 'tax_export_payroll_summary');
    final bool showTab3 =
        auth.hasSubPermission('access_tax_documents', 'tax_wht_filing');
    final bool showTab4 =
        auth.hasSubPermission('access_tax_documents', 'tax_pp30_summary') ||
            auth.hasSubPermission(
                'access_tax_documents', 'tax_export_vat_sales');

    final periodTitle =
        '${DateFormat('MMMM', 'th').format(DateTime(2022, _selectedMonth))} ${_selectedYear + 543}';

    final paidWithSlip = _paidOrders
        .where((o) => (o['slipImageUrl']?.toString() ?? '').trim().isNotEmpty)
        .length;
    final paidWithoutSlip = _paidOrders.length - paidWithSlip;
    final totalPaidAmount = _paidOrders.fold(
        0.0,
        (s, o) =>
            s + (double.tryParse(o['totalAmount']?.toString() ?? '0') ?? 0.0));

    final List<Tab> tabs = [
      if (showTab1)
        const Tab(
          icon: Icon(Icons.verified_user_outlined),
          text: '🛡️ เอกสารภาษี & แผนจัดสรรค่าใช้จ่าย',
        ),
      if (showTab2)
        const Tab(
          icon: Icon(Icons.archive_outlined),
          text: '📦 ศูนย์ส่งออกบัญชี & ภาษี (Excel/ZIP)',
        ),
      if (showTab3)
        const Tab(
          icon: Icon(Icons.receipt_long_outlined),
          text: '📄 หัก ณ ที่จ่าย (50 ทวิ & e-Filing)',
        ),
      if (showTab4)
        const Tab(
          icon: Icon(Icons.calculate_outlined),
          text: '📊 สรุป ภ.พ.30 (VAT)',
        ),
    ];

    final List<Widget> tabViews = [
      if (showTab1)
        _isLoading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: _loadData,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeaderBanner(periodTitle),
                      const SizedBox(height: 24),

                      // ── การ์ดที่ 1: แผนจัดสรรค่าใช้จ่าย 3 หมวด ──
                      if (showExpensePlan) ...[
                        _buildCategorizedExpenseSection(periodTitle),
                        const SizedBox(height: 28),
                      ],

                      // ── การ์ดที่ 2: ใบรับรองแทนใบเสร็จ (บ.ช.111) ──
                      if (showSubstituteReceipt) ...[
                        _buildSubstituteReceiptCard(periodTitle),
                        const SizedBox(height: 18),
                      ],

                      // ── การ์ดที่ 2.1: ใบสำคัญจ่าย / ทะเบียนจ่ายค่าแรงรายสัปดาห์ (เงินสด) ──
                      if (showWeeklyPayroll) ...[
                        _buildWeeklyPayrollVoucherCard(),
                        const SizedBox(height: 28),
                      ],

                      // ── การ์ดที่ 3: ตรวจสลิปสินค้า (PO Slip Audit) ──
                      if (showPoSlipAudit)
                        _buildPOSlipAuditCard(
                            totalPaidAmount, paidWithSlip, paidWithoutSlip),
                    ],
                  ),
                ),
              ),
      if (showTab2)
        AccountingExportTab(
          expensePlan: _expenseItems.map((e) => e.toJson()).toList(),
          planReady: _expensePlanLoaded,
        ),
      if (showTab3)
        WhtFilingTab(
          initialYear: _selectedYear,
          initialMonth: _selectedMonth,
          taxExpensePlan: _expenseItems.map((e) => e.toJson()).toList(),
        ),
      if (showTab4)
        Pp30SummaryTab(
          initialYear: _selectedYear,
          initialMonth: _selectedMonth,
        ),
    ];

    final appBar = AppBar(
      title: const Row(
        children: [
          Icon(Icons.shield_outlined, color: Colors.indigo),
          SizedBox(width: 10),
          Text(
            'ศูนย์จัดการเอกสารภาษี 3 ประสาน & ส่งออกบัญชี',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
        ],
      ),
      backgroundColor: Colors.white,
      foregroundColor: const Color(0xFF0F172A),
      elevation: 1,
      actions: [
        if (canManagePersons) ...[
          OutlinedButton.icon(
            onPressed: () async {
              await TaxPersonsManagerDialog.show(context);
              await _loadMasterPersons();
            },
            icon: const Icon(Icons.badge_outlined, size: 18),
            label: const Text('จัดการรายชื่อบุคคล'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.indigo,
              side: BorderSide(color: Colors.indigo.shade200),
            ),
          ),
          const SizedBox(width: 12),
        ],
        // Month Selector
        DropdownButton<int>(
          value: _selectedMonth,
          underline: const SizedBox.shrink(),
          items: List.generate(12, (index) => index + 1)
              .map((m) => DropdownMenuItem(
                  value: m,
                  child: Text(
                      DateFormat('MMMM', 'th').format(DateTime(2022, m)))))
              .toList(),
          onChanged: (v) {
            if (v != null) {
              setState(() => _selectedMonth = v);
              _loadData();
            }
          },
        ),
        const SizedBox(width: 12),
        // Year Selector
        DropdownButton<int>(
          value: _selectedYear,
          underline: const SizedBox.shrink(),
          items: List.generate(5, (index) => DateTime.now().year - index)
              .map((y) => DropdownMenuItem(value: y, child: Text('${y + 543}')))
              .toList(),
          onChanged: (v) {
            if (v != null) {
              setState(() => _selectedYear = v);
              _loadData();
            }
          },
        ),
        const SizedBox(width: 16),
      ],
      bottom: tabs.isEmpty
          ? null
          : TabBar(
              labelColor: Colors.indigo,
              unselectedLabelColor: Colors.black54,
              indicatorColor: Colors.indigo,
              indicatorWeight: 3,
              labelStyle:
                  const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              tabs: tabs,
            ),
    );

    if (tabs.isEmpty) {
      return Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: appBar,
        body: const Center(
          child: Text(
            'ยังไม่ได้รับสิทธิ์เข้าถึงการ์ดหรือแท็บใดในส่วนเอกสารภาษี',
            style: TextStyle(fontSize: 16, color: Colors.grey),
          ),
        ),
      );
    }

    return DefaultTabController(
      key: ValueKey('tax_tabs_${tabs.length}'),
      length: tabs.length,
      initialIndex: widget.initialTabIndex.clamp(0, tabs.length - 1),
      child: Scaffold(
        backgroundColor: const Color(0xFFF8FAFC),
        appBar: appBar,
        body: TabBarView(children: tabViews),
      ),
    );
  }

}
