import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:excel/excel.dart' show Excel;
import '../../services/pdf/accounting_pack_pdf.dart';
import '../../services/pdf/substitute_receipt_pdf.dart';
import '../../services/slip_storage_service.dart';
import '../../services/alert_service.dart';
import '../../repositories/purchase_repository.dart';
import 'accounting_export_tab.dart';
import 'tabs/wht_filing_tab.dart';
import '../../services/accounting_export_service.dart';
import 'dialogs/accounting_pack_preview.dart';
import 'dialogs/accounting_pack_options.dart';
import 'dialogs/tax_persons_manager_dialog.dart';
import 'dialogs/weekly_payroll_voucher_dialog.dart';
import '../../services/accounting_plan_reference.dart';
import '../../state/auth_provider.dart';

/// ╔══════════════════════════════════════════════════════════════════════════╗
/// ║  TaxExpenseItem — โมเดลรายการค่าใช้จ่ายจัดสรรภาษี 3 หมวด                 ║
/// ║  หมวด 1: ค่าเช่า (ม.40(5)) | หมวด 2: ที่ปรึกษา (ม.40(2)) | หมวด 3: เงินเดือน ║
/// ╚══════════════════════════════════════════════════════════════════════════╝
class TaxExpenseItem {
  String id;
  String category; // 'RENT', 'CONSULTING', 'SALARY'
  String payeeName;
  String payeeRole;
  String payeeIdCard;
  String payeeAddress;
  String bankName;
  String bankAccountNo;
  String description;
  double grossAmount;
  double whtRate; // 0.05, 0.03, 0.0
  double? fixedWhtAmount; // ใช้สำหรับ ภ.ง.ด.1 ที่คำนวณภาษีขั้นบันไดรายเดือน
  bool whtPending;
  String note;

  TaxExpenseItem({
    required this.id,
    required this.category,
    required this.payeeName,
    this.payeeRole = '',
    this.payeeIdCard = '',
    this.payeeAddress = '',
    this.bankName = '',
    this.bankAccountNo = '',
    required this.description,
    required this.grossAmount,
    required this.whtRate,
    this.fixedWhtAmount,
    this.whtPending = false,
    this.note = '',
  });

  double get whtAmount => fixedWhtAmount ?? (grossAmount * whtRate);
  double get netAmount => grossAmount - whtAmount;

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'payeeName': payeeName,
        'payeeRole': payeeRole,
        'payeeIdCard': payeeIdCard,
        'payeeAddress': payeeAddress,
        'bankName': bankName,
        'bankAccountNo': bankAccountNo,
        'description': description,
        'grossAmount': grossAmount,
        'whtRate': whtRate,
        if (fixedWhtAmount != null) 'fixedWhtAmount': fixedWhtAmount,
        'whtPending': whtPending,
        'note': note,
      };

  factory TaxExpenseItem.fromJson(Map<String, dynamic> json) => TaxExpenseItem(
        id: json['id'] ?? '',
        category: json['category'] ?? 'RENT',
        payeeName: json['payeeName'] ?? '',
        payeeRole: json['payeeRole'] ?? '',
        payeeIdCard: json['payeeIdCard'] ?? '',
        payeeAddress: json['payeeAddress'] ?? '',
        bankName: json['bankName'] ?? '',
        bankAccountNo: json['bankAccountNo'] ?? '',
        description: json['description'] ?? '',
        grossAmount: (json['grossAmount'] as num?)?.toDouble() ?? 0.0,
        whtRate: (json['whtRate'] as num?)?.toDouble() ?? 0.0,
        fixedWhtAmount: (json['fixedWhtAmount'] as num?)?.toDouble(),
        whtPending: json['whtPending'] == true,
        note: json['note'] ?? '',
      );
}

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

  // ══════════════════════════════════════════════════════════════════════════
  // 🛡️ Header Banner: เกราะป้องกันภาษี 3 ประสาน
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildHeaderBanner(String periodTitle) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF334155)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF1E293B),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(Icons.shield_outlined,
                color: Color(0xFF38BDF8), size: 30),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Text(
                      '🛡️ เกราะป้องกันภาษี 3 ประสาน (ประมวลรัษฎากร ม.65 ตรี (18))',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    SizedBox(width: 8),
                    Chip(
                      label: Text('คุณแอริค CFO Co-Pilot',
                          style: TextStyle(color: Colors.white, fontSize: 10)),
                      backgroundColor: Color(0xFF0284C7),
                      padding: EdgeInsets.zero,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'สรรพากรมีอำนาจตัดรายจ่ายที่ไม่สามารถพิสูจน์ผู้รับเงินได้ทิ้งทันที '
                  'ร้าน ส.บริการ ท่าข้าม จำกัด ใช้ชุดหลักฐาน 3 ประสาน: '
                  '1) สัญญา + ใบสำคัญรับเงิน/หัก 50 ทวิ  '
                  '2) สำเนาบัตร ปชช. เซ็นรับรอง  '
                  '3) สลิปโอนเงินธนาคารที่ชื่อผู้รับตรงกัน 100%',
                  style: TextStyle(
                      color: Color(0xFF94A3B8), fontSize: 13, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 🏢 1. การ์ดใหญ่: แผนจัดสรรค่าใช้จ่าย 3 หมวด (ค่าเช่า / ที่ปรึกษา / เงินเดือน)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildCategorizedExpenseSection(String periodTitle) {
    final rentItems =
        _expenseItems.where((i) => i.category == 'RENT').toList();
    final consultItems =
        _expenseItems.where((i) => i.category == 'CONSULTING').toList();
    final salaryItems =
        _expenseItems.where((i) => i.category == 'SALARY').toList();

    final totalGross =
        _expenseItems.fold(0.0, (s, i) => s + i.grossAmount);
    final totalWht = _expenseItems.fold(0.0, (s, i) => s + i.whtAmount);
    final totalNet = _expenseItems.fold(0.0, (s, i) => s + i.netAmount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Grand Total Planning Summary Bar ──
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.indigo.shade50,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.indigo.shade200),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.account_tree_outlined,
                          color: Colors.indigo, size: 22),
                      const SizedBox(width: 8),
                      Text(
                        '1. แผนจัดสรรค่าใช้จ่ายและภาษี 3 หมวด (รอบ: $periodTitle)',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: Colors.indigo),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _expenseItems.any((i) => i.whtPending)
                      ? 'ยอดตามแผน ฿${_f(totalGross)} | ภาษีและสุทธิรวมรอคำนวณครบทุกคน'
                      : 'ยอดตามแผน: ฿${_f(totalGross)} | ภาษีตามแผน: ฿${_f(totalWht)} | สุทธิตามแผน: ฿${_f(totalNet)}',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Colors.indigo.shade900),
                  ),
                ],
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.print, size: 18),
                label: Text(_creatingAccountingPack ? 'กำลังดึงข้อมูลบัญชี...' : 'ดูเอกสาร / ส่งชุดข้อมูลบัญชี'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo.shade700,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: _creatingAccountingPack || !_expensePlanLoaded ? null : _printMasterFamilyPack,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),

        OutlinedButton.icon(
          onPressed: !_expensePlanLoaded ? null : () => _previewExpensePlan(_expenseItems, 'Excel เงินเดือนและค่าเช่า'),
          icon: const Icon(Icons.table_chart), label: const Text('ดึง Excel เงินเดือนและค่าเช่า (ไม่ต้องโหลดรายงานอื่น)')),
        const SizedBox(height: 12),
        // 🏢 หมวดที่ 1: ค่าเช่าทรัพย์สิน (ม.40(5) — WHT 5%)
        const Text('แผนหน้า 4-5: รวมรายการ 187,500 บาท/เดือน (หัวสไลด์ 184,500 บาทต่าง 3,000 บาท) • ข้อมูลนี้ยังไม่ใช่หลักฐานการจ่าย'),
        const SizedBox(height: 12),
        _buildCategoryCard(
          categoryKey: 'RENT',
          title: '🏢 หมวดที่ 1: ค่าเช่าทรัพย์สิน (มาตรา 40(5) — หัก ณ ที่จ่าย 5%)',
          ericAdvice:
              'คุณแอริค: "ค่าเช่าที่ดิน โกดัง รถบรรทุก เครื่องจักร หักภาษี 5% (ยื่น ภ.ง.ด.3) '
              'ผู้ให้เช่าหักค่าใช้จ่ายเหมาปลายปีได้ 15-30% ได้เปรียบภาษีบุคคลธรรมดามากที่สุดครับ"',
          accentColor: Colors.blue.shade700,
          lightColor: Colors.blue.shade50,
          items: rentItems,
          defaultWhtRate: 0.05,
        ),
        const SizedBox(height: 18),

        // 📑 หมวดที่ 2: ค่าที่ปรึกษา / ค่าบริการ (ม.40(2) — WHT 3%)
        _buildCategoryCard(
          categoryKey: 'CONSULTING',
          title: '📑 หมวดที่ 2: ค่าที่ปรึกษา / ค่าบริการ (รอจำแนกประเภทเงินได้)',
          ericAdvice:
              'ให้บัญชีตรวจลักษณะงานและสถานะผู้รับก่อนเลือกประเภทเงินได้ อัตราหัก และแบบยื่น ไม่ใช้ 3% กับค่าที่ปรึกษาทุกกรณี',
          accentColor: Colors.teal.shade700,
          lightColor: Colors.teal.shade50,
          items: consultItems,
          defaultWhtRate: 0.03,
        ),
        const SizedBox(height: 18),

        // 👔 หมวดที่ 3: เงินเดือนกรรมการและพนักงาน (ม.40(1) — ภ.ง.ด.1 / ปกส.)
        _buildCategoryCard(
          categoryKey: 'COMPENSATION',
          title: 'ค่าตอบแทนกรรมการผู้ก่อตั้งตามแผนหน้า 4',
          ericAdvice: 'คุณพ่อ 20,000 บาท และคุณแม่ 25,000 บาท/เดือน • ให้บัญชียืนยันประเภทเงินได้และภาษีก่อนจ่าย',
          accentColor: Colors.brown.shade700,
          lightColor: Colors.brown.shade50,
          items: _expenseItems.where((i) => i.category == 'COMPENSATION').toList(),
          defaultWhtRate: 0,
        ),
        const SizedBox(height: 18),
        _buildCategoryCard(
          categoryKey: 'SALARY',
          title: '👔 หมวดที่ 3: เงินเดือนกรรมการบริหาร (มาตรา 40(1) — ยื่น ภ.ง.ด.1 / ไม่หัก ปกส.)',
          ericAdvice:
              'คุณแอริค: "กรรมการบริหาร (แม้ไม่เป็นผู้ลงนาม) ไม่มีสถานะลูกจ้าง จึงไม่ต้องขึ้นทะเบียนและไม่ต้องหักประกันสังคม (ปกส. = 0 บาท) ครับ '
              'ยื่นเฉพาะ ภ.ง.ด.1 รายเดือน (หักเหมา 50% ไม่เกิน 100,000 + ส่วนตัว 60,000 — '
              '5,000 และ 25,000 บ. ไม่ถึงเกณฑ์เสียภาษี หัก 0 บ. ส่วน 40,000 บ. หัก ภ.ง.ด.1 เดือนละ 791.67 บ.)"',
          accentColor: Colors.deepPurple.shade700,
          lightColor: Colors.deepPurple.shade50,
          items: salaryItems,
          defaultWhtRate: 0.0,
        ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📦 วิดเจ็ตการ์ดประจำแต่ละหมวด
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildCategoryCard({
    required String categoryKey,
    required String title,
    required String ericAdvice,
    required Color accentColor,
    required Color lightColor,
    required List<TaxExpenseItem> items,
    required double defaultWhtRate,
  }) {
    final subGross = items.fold(0.0, (s, i) => s + i.grossAmount);
    final subWht = items.fold(0.0, (s, i) => s + i.whtAmount);
    final subNet = items.fold(0.0, (s, i) => s + i.netAmount);

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header หมวด
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: accentColor),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        ericAdvice,
                        style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade700,
                            height: 1.3),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('เพิ่มรายการ'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accentColor,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => _showAddEditExpenseDialog(
                    category: categoryKey,
                    defaultWhtRate: defaultWhtRate,
                  ),
                ),
              ],
            ),
            const Divider(height: 20),

            // รายการในหมวด
            if (items.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'ยังไม่มีรายการในหมวดนี้ (คลิกปุ่ม "เพิ่มรายการ" ด้านบนเพื่อระบุ)',
                    style: TextStyle(
                        color: Colors.grey.shade500, fontSize: 13),
                  ),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: items.length,
                separatorBuilder: (_, __) => const Divider(height: 16),
                itemBuilder: (context, idx) {
                  final item = items[idx];
                  return Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: lightColor,
                        child: Text('${idx + 1}',
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: accentColor)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.payeeName,
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            if (item.payeeRole.isNotEmpty)
                              Text(item.payeeRole,
                                  style: TextStyle(
                                      color: Colors.grey.shade600,
                                      fontSize: 11.5)),
                            Text(
                              item.description,
                              style: TextStyle(
                                  color: accentColor,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'ยอดจ่าย: ฿${_f(item.grossAmount)}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              item.whtPending
                                  ? 'ภาษีและยอดสุทธิ: รอคำนวณ'
                                  : item.fixedWhtAmount != null
                                      ? 'ภาษี ภ.ง.ด.1: ฿${_f(item.whtAmount)} (ปกส. ฿0) | สุทธิ: ฿${_f(item.netAmount)}'
                                      : 'ภาษีตามแผน ${(item.whtRate * 100).toStringAsFixed(0)}%: ฿${_f(item.whtAmount)} | สุทธิ: ฿${_f(item.netAmount)}',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: item.whtAmount > 0
                                      ? Colors.orange.shade800
                                      : Colors.grey.shade600,
                                  fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      // Action buttons
                      IconButton(
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        color: Colors.blueGrey,
                        tooltip: 'แก้ไขรายละเอียด',
                        onPressed: () => _showAddEditExpenseDialog(
                          category: categoryKey,
                          existingItem: item,
                          defaultWhtRate: defaultWhtRate,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.print_outlined, size: 18),
                        color: Colors.indigo,
                        tooltip: 'ดูเอกสารทั้งหมดของผู้รับเงินคนนี้',
                        onPressed: () => _printSingleExpenseVoucher(item),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18),
                        color: Colors.red.shade400,
                        tooltip: 'ลบรายการ',
                        onPressed: () => _deleteExpenseItem(item),
                      ),
                    ],
                  );
                },
              ),

            // Subtotal Bar ประจำหมวด
            if (items.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: lightColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'รวมหมวดนี้ (${items.length} รายการ):',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: accentColor),
                    ),
                    Text(
                      items.any((i) => i.whtPending)
                        ? 'ยอดตามแผน ฿${_f(subGross)} | ภาษีและสุทธิรอคำนวณ'
                        : 'ยอดตามแผน ฿${_f(subGross)} | ภาษี ฿${_f(subWht)} | สุทธิ ฿${_f(subNet)}',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                          color: accentColor),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📝 Dialog เพิ่ม / แก้ไขรายการค่าใช้จ่าย (พร้อม Auto-Fill กันลืม)
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> _showAddEditExpenseDialog({
    required String category,
    TaxExpenseItem? existingItem,
    required double defaultWhtRate,
  }) async {
    final isEdit = existingItem != null;

    String selectedPersonKey = '';
    final nameCtrl =
        TextEditingController(text: existingItem?.payeeName ?? '');
    final roleCtrl =
        TextEditingController(text: existingItem?.payeeRole ?? '');
    final idCardCtrl =
        TextEditingController(text: existingItem?.payeeIdCard ?? '');
    final addressCtrl =
        TextEditingController(text: existingItem?.payeeAddress ?? '');
    final bankNameCtrl =
        TextEditingController(text: existingItem?.bankName ?? '');
    final bankAccCtrl =
        TextEditingController(text: existingItem?.bankAccountNo ?? '');
    final descCtrl =
        TextEditingController(text: existingItem?.description ?? '');
    final amountCtrl = TextEditingController(
        text: existingItem != null ? existingItem.grossAmount.toStringAsFixed(2) : '');
    final noteCtrl = TextEditingController(text: existingItem?.note ?? '');

    double currentWhtRate = existingItem?.whtRate ?? defaultWhtRate;
    bool currentWhtPending = existingItem?.whtPending ??
        (category == 'SALARY' || category == 'COMPENSATION' || category == 'CONSULTING');

    // หาว่าชื่อตรงกับ Master Person คนไหนหรือไม่
    for (var p in _familyMasterPersons) {
      if (p['name'] == existingItem?.payeeName) {
        selectedPersonKey = p['name']!;
        break;
      }
    }

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final parsedAmount = double.tryParse(amountCtrl.text) ?? 0.0;
          final calcWht = parsedAmount * currentWhtRate;
          final calcNet = parsedAmount - calcWht;

          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Row(
              children: [
                Icon(isEdit ? Icons.edit : Icons.add_circle_outline,
                    color: Colors.indigo),
                const SizedBox(width: 8),
                Text(
                  isEdit ? 'แก้ไขรายการค่าใช้จ่าย' : 'เพิ่มรายการค่าใช้จ่ายใหม่',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ],
            ),
            content: SizedBox(
              width: 580,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ตัวเลือก Auto-fill รายชื่อคนในครอบครัว
                    const Text('เลือกบุคคล (ดึงข้อมูลอัตโนมัติ):',
                        style: TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.indigo.shade50.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.indigo.shade200),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: selectedPersonKey.isNotEmpty
                              ? selectedPersonKey
                              : null,
                          hint: const Text('แตะเพื่อเลือกรายชื่อคนในครอบครัว (Auto-Fill)'),
                          items: [
                            ..._familyMasterPersons.map((p) => DropdownMenuItem(
                                  value: p['name'],
                                  child: Text('${p['name']} — ${p['role']}'),
                                )),
                            const DropdownMenuItem(
                              value: 'CUSTOM',
                              child: Text('➕ ระบุชื่อบุคคลอื่น...'),
                            ),
                          ],
                          onChanged: (val) {
                            if (val == null) return;
                            setDlgState(() {
                              selectedPersonKey = val;
                              if (val == 'CUSTOM') {
                                nameCtrl.clear();
                                roleCtrl.clear();
                                idCardCtrl.clear();
                                addressCtrl.clear();
                                bankNameCtrl.clear();
                                bankAccCtrl.clear();
                              } else {
                                final matched = _familyMasterPersons
                                    .firstWhere((p) => p['name'] == val);
                                nameCtrl.text = matched['name']!;
                                roleCtrl.text = matched['role']!;
                                idCardCtrl.text = matched['idCard']!;
                                addressCtrl.text = matched['address']!;
                                bankNameCtrl.text = matched['bankName']!;
                                bankAccCtrl.text = matched['bankAccountNo']!;
                              }
                            });
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),

                    // ช่องชื่อและบทบาท
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: nameCtrl,
                            decoration: const InputDecoration(
                              labelText: 'ชื่อ-นามสกุล ผู้รับเงิน *',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: roleCtrl,
                            decoration: const InputDecoration(
                              labelText: 'บทบาท / ความสัมพันธ์',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // รายละเอียดสัญญา / รายการ
                    TextField(
                      controller: descCtrl,
                      decoration: const InputDecoration(
                        labelText: 'รายละเอียดรายการ / สัญญา *',
                        hintText: 'เช่น ค่าเช่าที่ดินโกดัง, ค่าที่ปรึกษาจัดซื้อ',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // ยอดเงิน และ มาตราภาษีหัก ณ ที่จ่าย
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: amountCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'ยอดเงินได้ตามสัญญา (บาท) *',
                              isDense: true,
                              border: OutlineInputBorder(),
                              prefixText: '฿ ',
                            ),
                            onChanged: (_) => setDlgState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: Colors.grey.shade400),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<double>(
                                isExpanded: true,
                                value: currentWhtRate,
                                items: const [
                                  DropdownMenuItem(
                                      value: 0.05,
                                      child: Text('หัก 5% (ม.40(5) เช่า)')),
                                  DropdownMenuItem(
                                      value: 0.03,
                                      child: Text('หัก 3% (หลังตรวจประเภทเงินได้)')),
                                  DropdownMenuItem(
                                      value: 0.01,
                                      child: Text('หัก 1% (ม.40(8) ขนส่ง)')),
                                  DropdownMenuItem(
                                      value: 0.0,
                                      child: Text('0% (เมื่อคำนวณ/ตรวจสิทธิแล้ว)')),
                                ],
                                onChanged: (v) {
                                  if (v != null) {
                                    setDlgState(() => currentWhtRate = v);
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    CheckboxListTile(
                      title: const Text('ภาษียังรอคำนวณ / ตรวจสอบโดยบัญชี'),
                      value: currentWhtPending,
                      onChanged: (value) => setDlgState(() => currentWhtPending = value ?? true),
                    ),
                    // กล่องคำนวณภาษี Real-time จากคุณแอริค
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.amber.shade300),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('ภาษีหัก ณ ที่จ่าย (WHT):',
                                  style: TextStyle(
                                      fontSize: 11, color: Colors.black54)),
                              Text(
                                currentWhtPending ? 'รอคำนวณ' : '฿${_f(calcWht)}',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: Colors.amber.shade900),
                              ),
                            ],
                          ),
                          Container(
                              height: 30,
                              width: 1,
                              color: Colors.amber.shade300),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text('ยอดจ่ายจริงสุทธิ (Net Pay):',
                                  style: TextStyle(
                                      fontSize: 11, color: Colors.black54)),
                              Text(
                                currentWhtPending ? 'รอคำนวณ' : '฿${_f(calcNet)}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: Colors.green),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // บัตร ปชช. และ บัญชีธนาคาร
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: idCardCtrl,
                            decoration: const InputDecoration(
                              labelText: 'เลขบัตรประชาชน (13 หลัก)',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: bankAccCtrl,
                            decoration: InputDecoration(
                              labelText: 'เลขที่บัญชีธนาคาร',
                              hintText: bankNameCtrl.text.isNotEmpty
                                  ? bankNameCtrl.text
                                  : 'เลขบัญชี',
                              isDense: true,
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // ที่อยู่
                    TextField(
                      controller: addressCtrl,
                      decoration: const InputDecoration(
                        labelText: 'ที่อยู่ตามบัตรประชาชน',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),

                    // หมายเหตุ
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'หมายเหตุเพิ่มเติม (แสดงในใบสำคัญ)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('ยกเลิก'),
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.check, size: 16),
                label: const Text('บันทึกข้อมูล'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.indigo,
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  final name = nameCtrl.text.trim();
                  final desc = descCtrl.text.trim();
                  final amount = double.tryParse(amountCtrl.text) ?? 0.0;

                  if (name.isEmpty || desc.isEmpty || amount <= 0) {
                    AlertService.show(
                      context: context,
                      message: 'กรุณากรอกชื่อ รายละเอียด และยอดเงินให้ถูกต้อง',
                      type: 'warning',
                    );
                    return;
                  }

                  if (isEdit) {
                    setState(() {
                      existingItem.payeeName = name;
                      existingItem.payeeRole = roleCtrl.text.trim();
                      existingItem.payeeIdCard = idCardCtrl.text.trim();
                      existingItem.payeeAddress = addressCtrl.text.trim();
                      existingItem.bankName = bankNameCtrl.text.trim();
                      existingItem.bankAccountNo = bankAccCtrl.text.trim();
                      existingItem.description = desc;
                      existingItem.grossAmount = amount;
                      existingItem.whtRate = currentWhtRate;
                      existingItem.whtPending = currentWhtPending;
                      existingItem.note = noteCtrl.text.trim();
                    });
                  } else {
                    setState(() {
                      _expenseItems.add(TaxExpenseItem(
                        id: '${category.toLowerCase()}_${DateTime.now().millisecondsSinceEpoch}',
                        category: category,
                        payeeName: name,
                        payeeRole: roleCtrl.text.trim(),
                        payeeIdCard: idCardCtrl.text.trim(),
                        payeeAddress: addressCtrl.text.trim(),
                        bankName: bankNameCtrl.text.trim(),
                        bankAccountNo: bankAccCtrl.text.trim(),
                        description: desc,
                        grossAmount: amount,
                        whtRate: currentWhtRate,
                        whtPending: currentWhtPending,
                        note: noteCtrl.text.trim(),
                      ));
                    });
                  }

                  _saveExpenseItems();
                  Navigator.pop(ctx);
                  AlertService.show(
                    context: context,
                    message: 'บันทึกรายการเรียบร้อยแล้ว',
                    type: 'success',
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  void _deleteExpenseItem(TaxExpenseItem item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการลบรายการ'),
        content: Text('คุณต้องการลบรายการ "${item.description}" ของ ${item.payeeName} ใช่หรือไม่?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white),
            onPressed: () {
              setState(() => _expenseItems.removeWhere((i) => i.id == item.id));
              _saveExpenseItems();
              Navigator.pop(ctx);
            },
            child: const Text('ลบรายการ'),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 🖨️ การพิมพ์ใบสำคัญจ่าย / แผนรวมทุกหมวด
  // ══════════════════════════════════════════════════════════════════════════
  Future<void> _printSingleExpenseVoucher(TaxExpenseItem item) async {
    await _previewExpensePlan(_expenseItems.where((row) => row.payeeName == item.payeeName).toList(),
        'ข้อมูลเงินเดือน / ค่าตอบแทน / ค่าเช่า: ${item.payeeName}');
  }

  Future<void> _previewExpensePlan(List<TaxExpenseItem> items, String title) async {
    File? workbook;
    try {
      final start = DateTime(_selectedYear, _selectedMonth, 1);
      final end = DateTime(_selectedYear, _selectedMonth + 1, 0, 23, 59, 59);
      final company = await loadAccountingCompany();
      workbook = await AccountingExportService(companyProfile: company).buildExpensePlanReportPublic(start, end,
          items.map((row) => row.toJson()).toList());
      if (workbook == null) throw StateError('สร้างรายละเอียดผู้รับเงินไม่สำเร็จ');
      final bytes = await AccountingPackPdf().generate(
          [Excel.decodeBytes(await workbook.readAsBytes())], start: start, end: end);
      if (!mounted) return;
      await showAccountingPackPreview(context, bytes: bytes,
          title: title, workbook: workbook);
    } catch (e) {
      if (mounted) {
        AlertService.show(context: context, message: 'สร้างเอกสารไม่สำเร็จ: $e', type: 'error');
      }
    } finally {
      if (workbook != null) {
        try { await workbook.delete(); } catch (_) {}
      }
    }
  }
  Future<void> _printMasterFamilyPack() async {
    if (_creatingAccountingPack) return;
    setState(() => _creatingAccountingPack = true);
    try {
      final options = await showAccountingPackOptions(context);
      if (options == null || !mounted) return;
      final service = AccountingExportService(companyProfile: options.company);
      final zip = await service.exportMonthlyAccountingPack(
        DateTime(_selectedYear, _selectedMonth, 1),
        DateTime(_selectedYear, _selectedMonth + 1, 0, 23, 59, 59),
        includePreview: true,
        expensePlan: _expenseItems.map((e) => e.toJson()).toList(),
        bankStatements: options.statements,
      );
      if (zip == null) throw StateError(service.lastError ?? 'สร้างชุดเอกสารไม่ครบ');
      final bytes = await File(service.lastPreviewPath!).readAsBytes();
      if (!mounted) return;
      await showAccountingPackPreview(context, bytes: bytes,
          title: 'ชุดข้อมูลบัญชี $_selectedMonth/$_selectedYear', archive: zip);
    } catch (e) {
      if (mounted) {
        AlertService.show(context: context, message: 'สร้างชุดเอกสารไม่สำเร็จ: $e', type: 'error');
      }
    } finally {
      if (mounted) setState(() => _creatingAccountingPack = false);
    }
  }
  // ══════════════════════════════════════════════════════════════════════════
  // 📝 2. การ์ด: ใบรับรองแทนใบเสร็จรับเงิน (บช.111)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildSubstituteReceiptCard(String periodTitle) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(10),
              ),
              child:
                  const Icon(Icons.receipt_long, color: Colors.amber, size: 30),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '2. ใบรับรองแทนใบเสร็จรับเงิน (บช.111 / ร่าง)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'ใช้สำหรับรายจ่ายเบ็ดเตล็ดหน้าร้าน / ค่าแรงรายวัน / ค่าขนถ่ายของ ที่ร้านค้าหรือผู้รับจ้างไม่สามารถออกใบเสร็จรับเงินได้ ตามระเบียบราชการ',
                    style:
                        TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: const Text('➕ สร้างและพิมพ์ใบแทนใบเสร็จ (บช.111)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber.shade800,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => _showSubstituteReceiptDialog(),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 💵 2.1 การ์ด: ใบสำคัญจ่าย / ทะเบียนจ่ายค่าแรงรายสัปดาห์ (เงินสด)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildWeeklyPayrollVoucherCard() {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.indigo.shade50,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.payments_outlined,
                  color: Colors.indigo, size: 30),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '2.1 ใบสำคัญจ่าย / ทะเบียนจ่ายค่าแรงรายสัปดาห์ (เงินสด)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'ดึงรายชื่อพนักงานรายวัน 7 คนอัตโนมัติ พร้อมช่องเลขบัตรประชาชน ยอดรับสุทธิ และช่องให้ลูกน้องเซ็นรับเงินสดทุกสัปดาห์สำหรับแนบส่งบัญชี',
                    style:
                        TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('ดูตัวอย่าง'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.indigo,
                side: const BorderSide(color: Colors.indigo),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => quickPreviewWeeklyPayrollVoucher(context),
            ),
            const SizedBox(width: 10),
            ElevatedButton.icon(
              icon: const Icon(Icons.edit_document, size: 18),
              label: const Text('สร้าง / แก้ไข & พิมพ์'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.indigo,
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => showWeeklyPayrollVoucherDialog(context),
            ),
          ],
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 🚚 3. การ์ด: ตรวจสอบสลิปการจ่ายเงิน PO (PO Payment Slip Audit Hub)
  // ══════════════════════════════════════════════════════════════════════════
  Widget _buildPOSlipAuditCard(
      double totalPaidAmount, int paidWithSlip, int paidWithoutSlip) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(Icons.fact_check_outlined,
                        color: Colors.teal, size: 26),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '3. ศูนย์ตรวจสลิปจ่ายเงิน PO (PO Payment Slip Audit Hub)',
                          style: TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        Text(
                          'บิลจ่ายแล้ว ${_paidOrders.length} บิล | รวม ${_f(totalPaidAmount)} บาท',
                          style: TextStyle(
                              color: Colors.grey.shade600, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _buildSummaryCard(
                    'มีลิงก์หลักฐานการชำระ',
                    paidWithSlip.toDouble(),
                    Colors.green,
                    Icons.check_circle_outline,
                    subtitle: 'แนบสลิปโอนเงินเรียบร้อย',
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _buildSummaryCard(
                    'ขาดสลิป (ต้องติดตาม)',
                    paidWithoutSlip.toDouble(),
                    paidWithoutSlip > 0 ? Colors.orange.shade800 : Colors.grey,
                    Icons.warning_amber_rounded,
                    subtitle: paidWithoutSlip > 0
                        ? 'สรรพากรอาจตัดเป็นรายจ่ายต้องห้าม'
                        : 'เอกสารการเงินสมบูรณ์ 100%',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (_paidOrders.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('ไม่พบบิลซื้อที่มีสถานะจ่ายเงินในเดือนนี้'),
                ),
              )
            else
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _paidOrders.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final po = _paidOrders[index];
                  final docNo = po['documentNo']?.toString() ?? '-';
                  final supplier =
                      po['supplierName']?.toString() ?? 'ไม่ระบุซัพพลายเออร์';
                  final amount = double.tryParse(
                          po['totalAmount']?.toString() ?? '0') ??
                      0.0;
                  final hasSlip = (po['slipImageUrl']?.toString() ?? '')
                      .trim()
                      .isNotEmpty;
                  final slipUrl = po['slipImageUrl']?.toString() ?? '';
                  final poId = int.tryParse(po['id']?.toString() ?? '');

                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    leading: Icon(
                      hasSlip ? Icons.image : Icons.image_not_supported,
                      color: hasSlip ? Colors.green : Colors.red.shade400,
                      size: 28,
                    ),
                    title: Text('$docNo - $supplier',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold, fontSize: 14)),
                    subtitle: Text('ยอดเงิน: ${_f(amount)} บาท',
                        style: TextStyle(
                            color: Colors.grey.shade700, fontSize: 12)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (hasSlip)
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.teal.shade50,
                              foregroundColor: Colors.teal.shade800,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            icon: const Icon(Icons.remove_red_eye, size: 16),
                            label: const Text('ดูสลิป',
                                style: TextStyle(fontSize: 12)),
                            onPressed: () => _showFullSlipImage(docNo, slipUrl),
                          )
                        else
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange.shade50,
                              foregroundColor: Colors.orange.shade800,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            icon: const Icon(Icons.upload_file, size: 16),
                            label: Text(
                                poId == null ? 'รหัสบิลไม่ถูกต้อง' : 'แนบสลิป',
                                style: const TextStyle(fontSize: 12)),
                            onPressed: poId == null
                                ? null
                                : () => _attachSlipDialog(docNo, poId),
                          ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryCard(
      String title, double value, Color color, IconData icon,
      {String? subtitle}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style:
                        TextStyle(color: Colors.grey.shade700, fontSize: 12)),
                Text(
                  '${value.toInt()} รายการ',
                  style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold, color: color),
                ),
                if (subtitle != null)
                  Text(subtitle,
                      style:
                          TextStyle(color: Colors.grey.shade500, fontSize: 11)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 📝 Dialog บช.111
  // ══════════════════════════════════════════════════════════════════════════
  void _showSubstituteReceiptDialog() {
    final docNoCtrl = TextEditingController(
        text: 'บช111-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}');
    final payerCtrl = TextEditingController(text: 'นายมิติ สิริอารีย์');
    final payerPositionCtrl =
        TextEditingController(text: 'กรรมการผู้จัดการ');
    final reasonCtrl = TextEditingController(
        text: 'ผู้รับเงินเป็นบุคคลธรรมดา ไม่สามารถออกใบเสร็จรับเงินได้');

    List<Map<String, dynamic>> items = [
      {'desc': TextEditingController(), 'amount': TextEditingController()},
    ];

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          double total = 0.0;
          for (var itm in items) {
            total += double.tryParse(
                    (itm['amount'] as TextEditingController).text) ??
                0.0;
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.description, color: Colors.amber),
                SizedBox(width: 10),
                Text('สร้างใบรับรองแทนใบเสร็จรับเงิน (บช.111)'),
              ],
            ),
            content: SizedBox(
              width: 550,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: docNoCtrl,
                      decoration: const InputDecoration(
                          labelText: 'เลขที่เอกสาร',
                          isDense: true,
                          border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: payerCtrl,
                            decoration: const InputDecoration(
                                labelText: 'ชื่อผู้ขอเบิกเงิน (พนักงาน/กรรมการ)',
                                isDense: true,
                                border: OutlineInputBorder()),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: payerPositionCtrl,
                            decoration: const InputDecoration(
                                labelText: 'ตำแหน่ง',
                                isDense: true,
                                border: OutlineInputBorder()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: reasonCtrl,
                      decoration: const InputDecoration(
                          labelText: 'เหตุผลที่ไม่สามารถเรียกใบเสร็จได้',
                          isDense: true,
                          border: OutlineInputBorder()),
                    ),
                    const Divider(height: 24),
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('รายการค่าใช้จ่ายที่จ่ายจริง:',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...items.asMap().entries.map((entry) {
                      final idx = entry.key;
                      final itm = entry.value;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller:
                                    itm['desc'] as TextEditingController,
                                decoration: InputDecoration(
                                    labelText: 'รายการที่ ${idx + 1}',
                                    hintText: 'เช่น ค่าจ้างขนถ่ายปูน, ค่าอาหารช่าง',
                                    isDense: true,
                                    border: const OutlineInputBorder()),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller:
                                    itm['amount'] as TextEditingController,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                decoration: const InputDecoration(
                                    labelText: 'จำนวนเงิน (บาท)',
                                    isDense: true,
                                    border: OutlineInputBorder()),
                                onChanged: (_) => setDlgState(() {}),
                              ),
                            ),
                            if (items.length > 1)
                              IconButton(
                                icon: const Icon(Icons.remove_circle,
                                    color: Colors.red),
                                onPressed: () {
                                  setDlgState(() => items.removeAt(idx));
                                },
                              ),
                          ],
                        ),
                      );
                    }),
                    TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('เพิ่มแถวรายการ'),
                      onPressed: () {
                        setDlgState(() {
                          items.add({
                            'desc': TextEditingController(),
                            'amount': TextEditingController(),
                          });
                        });
                      },
                    ),
                    const Divider(),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        'ยอดรวมทั้งสิ้น: ${_f(total)} บาท',
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.amber),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('ยกเลิก')),
              ElevatedButton.icon(
                icon: const Icon(Icons.print),
                label: const Text('พิมพ์เอกสาร บช.111'),
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amber.shade800,
                    foregroundColor: Colors.white),
                onPressed: () {
                  final validItems = items
                      .where((i) =>
                          (i['desc'] as TextEditingController)
                              .text
                              .trim()
                              .isNotEmpty &&
                          (double.tryParse((i['amount']
                                      as TextEditingController)
                                  .text) ??
                              0.0) >
                              0)
                      .map((i) => SubstituteReceiptItem(
                            date: DateTime.now(),
                            description: (i['desc'] as TextEditingController)
                                .text
                                .trim(),
                            amount: double.parse(
                                (i['amount'] as TextEditingController).text),
                            reasonNoReceipt: reasonCtrl.text.trim().isNotEmpty
                                ? reasonCtrl.text.trim()
                                : 'ไม่มีใบเสร็จรับเงิน',
                          ))
                      .toList();

                  if (validItems.isEmpty) {
                    AlertService.show(
                        context: context,
                        message: 'กรุณากรอกรายการและจำนวนเงินที่ถูกต้อง',
                        type: 'warning');
                    return;
                  }

                  Navigator.pop(ctx);
                  _printSubstituteReceiptPdf(
                    docNo: docNoCtrl.text.trim(),
                    payerName: payerCtrl.text.trim(),
                    payerPosition: payerPositionCtrl.text.trim(),
                    reason: reasonCtrl.text.trim(),
                    items: validItems,
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _printSubstituteReceiptPdf({
    required String docNo,
    required String payerName,
    required String payerPosition,
    required String reason,
    required List<SubstituteReceiptItem> items,
  }) async {
    try {
      final pdfBytes = await SubstituteReceiptPdfGenerator().generate(
        documentNo: docNo,
        date: DateTime.now(),
        claimantName: payerName,
        claimantPosition: payerPosition,
        items: items,
        note: reason,
        approverName: 'นายมิติ สิริอารีย์ (กรรมการผู้จัดการ)',
      );

      await Printing.layoutPdf(
        name: 'ใบรับรองแทนใบเสร็จ_$docNo.pdf',
        onLayout: (_) => pdfBytes,
      );
    } catch (e) {
      if (mounted) {
        AlertService.show(
            context: context,
            message: 'พิมพ์เอกสารไม่สำเร็จ: $e',
            type: 'error');
      }
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 🖼️ สลิปการโอนเงิน PO
  // ══════════════════════════════════════════════════════════════════════════
  void _showFullSlipImage(String docNo, String slipImageUrl) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppBar(
              title: Text('สลิปการโอนเงิน บิล: $docNo'),
              automaticallyImplyLeading: false,
              actions: [
                IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx))
              ],
            ),
            Container(
              constraints: const BoxConstraints(maxHeight: 600, maxWidth: 500),
              padding: const EdgeInsets.all(16),
              child: Image.file(
                File(slipImageUrl),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const Center(
                    child: Text('ไม่สามารถโหลดภาพสลิปได้ (ไฟล์อาจถูกย้าย)')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _attachSlipDialog(String docNo, int purchaseOrderId) {
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('แนบสลิปการจ่ายเงิน: $docNo'),
        children: [
          SimpleDialogOption(
            onPressed: () async {
              final imageBytes = await Pasteboard.image;
              if (!ctx.mounted) return;
              if (imageBytes != null) {
                Navigator.pop(ctx);
                _processSlipAttachment(purchaseOrderId, docNo, Uint8List.fromList(imageBytes));
              } else {
                AlertService.show(
                    context: ctx,
                    message: 'ไม่พบภาพในคลิปบอร์ด',
                    type: 'warning');
              }
            },
            child: const Row(
              children: [
                Icon(Icons.content_paste, color: Colors.blue),
                SizedBox(width: 10),
                Text('วางจากคลิปบอร์ด (Paste/Ctrl+V)'),
              ],
            ),
          ),
          SimpleDialogOption(
            onPressed: () async {
              final result = await FilePicker.platform.pickFiles(
                type: FileType.custom,
                allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
              );
              if (!ctx.mounted) return;
              if (result != null && result.files.single.path != null) {
                Navigator.pop(ctx);
                final file = File(result.files.single.path!);
                final bytes = await file.readAsBytes();
                _processSlipAttachment(purchaseOrderId, docNo, bytes);
              }
            },
            child: const Row(
              children: [
                Icon(Icons.folder_open, color: Colors.amber),
                SizedBox(width: 10),
                Text('เลือกไฟล์จากเครื่อง...'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _processSlipAttachment(
      int poId, String docNo, Uint8List bytes) async {
    try {
      final savedPath = await SlipStorageService().processAndStoreSlip(bytes, docNo);
      await _purchaseRepo.updatePOSlip(poId, savedPath);
      _loadData();
      if (mounted) {
        AlertService.show(
            context: context,
            message: 'บันทึกสลิปเรียบร้อยแล้ว',
            type: 'success');
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
            context: context, message: 'แนบสลิปไม่สำเร็จ: $e', type: 'error');
      }
    }
  }
}
