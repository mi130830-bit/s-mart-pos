import 'dart:typed_data';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:printing/printing.dart';
import '../../services/pdf/payment_voucher_pdf.dart';
import '../../services/pdf/substitute_receipt_pdf.dart';
import '../../services/slip_storage_service.dart';
import '../../services/alert_service.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:fl_chart/fl_chart.dart';
import '../../repositories/sales_repository.dart';
import '../../repositories/expense_repository.dart';
import '../../repositories/purchase_repository.dart';
import '../../repositories/product_repository.dart';

class FinancialReportScreen extends StatefulWidget {
  final bool isEmbedded;
  const FinancialReportScreen({super.key, this.isEmbedded = false});

  @override
  State<FinancialReportScreen> createState() => _FinancialReportScreenState();
}

class _FinancialReportScreenState extends State<FinancialReportScreen> {
  final SalesRepository _salesRepo = SalesRepository();
  final ExpenseRepository _expenseRepo = ExpenseRepository();
  final PurchaseRepository _purchaseRepo = PurchaseRepository();
  final ProductRepository _productRepo = ProductRepository();

  bool _isLoading = false;
  int _loadGeneration = 0;

  // Filters
  int _selectedYear = DateTime.now().year;
  int _selectedMonth = DateTime.now().month;
  String _viewMode = 'MONTHLY'; // 'MONTHLY', 'YEARLY'

  // Data
  List<Map<String, dynamic>> _paidOrders = [];
  double _cashReceipts = 0.0;
  String? _cashError;
  String? _loadError;
  double _totalSales = 0.0;
  double _totalCost = 0.0;
  double _totalExpenses = 0.0;
  double _totalIncome = 0.0;
  double _totalPurchases = 0.0; // ยอดรับของเข้าสต็อก (PO Received ตามวันรับของ)
  double _totalPurchasesPaid = 0.0; // ยอดจ่ายค่าของจริง (PO Paid ตามวันที่จ่ายจริง)
  double _inventoryValuation = 0.0;

  // Charts Data
  List<Map<String, dynamic>> _chartData = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      DateTime start, end;

      if (_viewMode == 'MONTHLY') {
        start = DateTime(_selectedYear, _selectedMonth, 1);
        end = DateTime(_selectedYear, _selectedMonth + 1, 0, 23, 59, 59);
      } else {
        start = DateTime(_selectedYear, 1, 1);
        end = DateTime(_selectedYear, 12, 31, 23, 59, 59);
      }

      // 1. Fetch Sales Stats
      final salesStats = await _salesRepo.getSalesStatsByDateRange(
          start, end, _viewMode == 'MONTHLY' ? 'DAILY' : 'MONTHLY');

      double sales = 0.0;
      double cost = 0.0;
      for (var s in salesStats) {
        sales += double.tryParse(s['totalSales'].toString()) ?? 0.0;
        cost += double.tryParse(s['totalCost'].toString()) ?? 0.0;
      }

      double cashReceipts = double.nan;
      String? cashError;
      try {
        cashReceipts = await _salesRepo.getCashReceiptsByDateRange(start, end);
      } catch (e) {
        cashError = '$e';
      }

      // 2. Fetch Expenses & Income
      final expenses =
          await _expenseRepo.getTotalExpensesByDateRange(start, end);
      final income = await _expenseRepo.getTotalIncomeByDateRange(start, end);

      // 3. Fetch Purchases (Stock In Received & Paid)
      final purchases =
          await _purchaseRepo.getTotalPurchasesByDateRange(start, end);
      final paidOrders = await _purchaseRepo.getPaidPOsByDateRange(start, end);
      final purchasesPaid =
          await _purchaseRepo.getTotalPurchasesPaidByDateRange(start, end);

      // 4. Fetch Inventory Valuation
      final inventoryValuation = await _productRepo.getInventoryValuation();

      if (mounted && generation == _loadGeneration) {
        setState(() {
          _cashReceipts = cashReceipts;
          _cashError = cashError;
          _totalSales = sales;
          _totalCost = cost;
          _totalExpenses = expenses;
          _totalIncome = income;
          _totalPurchases = purchases;
          _totalPurchasesPaid = purchasesPaid;
          _paidOrders = paidOrders;
          _inventoryValuation = inventoryValuation;
          _chartData = salesStats;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _isLoading = false;
          _loadError = 'โหลดรายงานไม่สำเร็จ: $e';
        });
      }
    }
  }

  // Accounting P&L (เกณฑ์คงค้าง)
  double get _grossProfit => _totalSales - _totalCost;
  double get _netProfit => _grossProfit + _totalIncome - _totalExpenses;

  // Cash Flow (เกณฑ์เงินสด)
  double get _totalCashInflow => _cashReceipts + _totalIncome;
  double get _totalCashOutflow => _totalPurchasesPaid + _totalExpenses;
  double get _cashProfit => _totalCashInflow - _totalCashOutflow;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.isEmbedded,
          title: const Row(
            children: [
              Icon(Icons.analytics_outlined, color: Colors.blueAccent),
              SizedBox(width: 8),
              Text('สรุปบัญชีการเงิน & กระแสเงินสด',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            ],
          ),
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          elevation: 1,
          actions: [
            // View Mode Selector
            DropdownButton<String>(
              value: _viewMode,
              underline: Container(),
              items: const [
                DropdownMenuItem(value: 'MONTHLY', child: Text('รายเดือน')),
                DropdownMenuItem(value: 'YEARLY', child: Text('รายปี')),
              ],
              onChanged: (v) {
                if (v != null) {
                  setState(() => _viewMode = v);
                  _loadData();
                }
              },
            ),
            const SizedBox(width: 16),
            // Filter Selector
            if (_viewMode == 'MONTHLY') ...[
              DropdownButton<int>(
                value: _selectedMonth,
                underline: Container(),
                items: List.generate(12, (index) => index + 1)
                    .map((m) => DropdownMenuItem(
                        value: m,
                        child:
                            Text(DateFormat('MMMM').format(DateTime(2022, m)))))
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    setState(() => _selectedMonth = v);
                    _loadData();
                  }
                },
              ),
              const SizedBox(width: 8),
            ],
            DropdownButton<int>(
              value: _selectedYear,
              underline: Container(),
              items: List.generate(5, (index) => DateTime.now().year - index)
                  .map((y) => DropdownMenuItem(value: y, child: Text('$y')))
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
          bottom: const TabBar(
            labelColor: Colors.blueAccent,
            unselectedLabelColor: Colors.black54,
            indicatorColor: Colors.blueAccent,
            indicatorWeight: 3,
            labelStyle: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            tabs: [
              Tab(
                icon: Icon(Icons.assessment_outlined),
                text: 'ผลประกอบการ (งบบัญชี P&L)',
              ),
              Tab(
                icon: Icon(Icons.account_balance_wallet_outlined),
                text: 'งบกระแสเงินสดจริง (Cash Flow)',
              ),
              Tab(
                icon: Icon(Icons.verified_user_outlined),
                text: '🛡️ ตรวจสอบเอกสารภาษี (Tax Audit Hub)',
              ),
            ],
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _buildAccountingPLTab(),
                  _buildCashFlowTab(),
                  _buildTaxAuditTab(),
                ],
              ),
      ),
    );
  }

  // ==========================================
  // 📑 TAB 1: ผลประกอบการ (งบบัญชี P&L - เกณฑ์คงค้าง)
  // ==========================================
  Widget _buildAccountingPLTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loadError != null)
            _buildAlertBanner(_loadError!, Colors.red.shade100, Colors.red.shade800),
          if (!_totalCost.isFinite)
            _buildAlertBanner(
                'ทุนย้อนหลังบางรายการไม่มีหลักฐาน จึงยังไม่แสดงกำไร ห้ามใช้ทุนปัจจุบันแทนบิลเก่า',
                Colors.orange.shade100,
                Colors.orange.shade900),

          // P&L Accrual Notice Banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.blue.shade50.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.blue.shade200),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, color: Colors.blue.shade700, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'เกณฑ์คงค้าง (Accrual Basis) สำหรับลงบัญชีและคำนวณภาษีประจำเดือน/ปี',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: Colors.blue.shade900),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '• ยอดขายตามวันออกบิล (รวมบิลเงินสด + บิลขายเชื่อ และหักใบลดหนี้/บิลคืน)\n'
                        '• ต้นทุนขาย (COGS) คิดตามสินค้าที่ขายจริงในบิล | ยอดซื้อสินค้าเข้าสต็อกแสดงตามวันตรวจรับของเข้าคลัง (PO Received)',
                        style: TextStyle(fontSize: 12, color: Colors.blue.shade800),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Row 1: Core Revenue & COGS Cards
          Row(
            children: [
              Expanded(
                child: _buildSummaryCard(
                  'ยอดขายตามบิล (Sales)',
                  _totalSales,
                  Colors.blue,
                  Icons.point_of_sale,
                  subtitle: 'รวมขายสด + ขายเชื่อ (หักคืนบิล)',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSummaryCard(
                  'ต้นทุนขาย (COGS)',
                  _totalCost,
                  Colors.orange.shade800,
                  Icons.inventory_2,
                  subtitle: 'ต้นทุนของสินค้าที่ขายจริงในงวด',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSummaryCard(
                  'กำไรขั้นต้น (Gross Profit)',
                  _grossProfit,
                  Colors.green,
                  Icons.trending_up,
                  subtitle: _totalSales > 0 && _grossProfit.isFinite
                      ? '${(_grossProfit / _totalSales * 100).toStringAsFixed(1)}% Gross Margin'
                      : 'คำนวณ margin ไม่ได้',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSummaryCard(
                  'ยอดซื้อสินค้าเข้าสต็อก',
                  _totalPurchases,
                  Colors.indigo,
                  Icons.shopping_bag_outlined,
                  subtitle: 'รับเข้าสต็อกงวดนี้ (ตามวันรับของ PO)',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Row 2: Expenses, Other Income, Net Profit & Inventory Valuation
          Row(
            children: [
              Expanded(
                child: _buildSummaryCard(
                  'ค่าใช้จ่ายร้านค้า (Expenses)',
                  _totalExpenses,
                  Colors.red.shade700,
                  Icons.money_off,
                  subtitle: 'ค่าน้ำ, ค่าไฟ, ค่าแรง, ค่าดำเนินงาน',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSummaryCard(
                  'รายรับอื่นๆ (Other Income)',
                  _totalIncome,
                  Colors.teal,
                  Icons.add_circle,
                  subtitle: 'รายรับพิเศษนอกเหนือยอดขายสินค้า',
                ),
              ),
              const SizedBox(width: 16),
              // Net Profit Card
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: _netProfit >= 0 ? Colors.teal.shade50 : Colors.red.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _netProfit >= 0 ? Colors.teal.shade300 : Colors.red.shade300,
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                          color: _netProfit >= 0
                              ? Colors.teal.shade100.withValues(alpha: 0.5)
                              : Colors.red.shade100.withValues(alpha: 0.5),
                          blurRadius: 6),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.account_balance_wallet,
                              color: _netProfit >= 0
                                  ? Colors.teal.shade800
                                  : Colors.red.shade800,
                              size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'กำไรสุทธิทางบัญชี (Net Profit)',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: _netProfit >= 0
                                      ? Colors.teal.shade900
                                      : Colors.red.shade900),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '฿${_f(_netProfit)}',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: _netProfit >= 0
                              ? Colors.teal.shade900
                              : Colors.red.shade900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '(กำไรขั้นต้น + รายรับอื่น − ค่าใช้จ่าย)',
                        style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              // Inventory Valuation Card
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.purple.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.purple.shade200),
                    boxShadow: [
                      BoxShadow(
                          color: Colors.purple.shade100.withValues(alpha: 0.3),
                          blurRadius: 4),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.warehouse_outlined,
                              color: Colors.purple.shade700, size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'มูลค่าสต็อกสินค้าปัจจุบัน',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                  color: Colors.purple.shade900),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '฿${_f(_inventoryValuation)}',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.purple.shade900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '(สต็อกคงเหลือ x ราคาทุน ณ ปัจจุบัน)',
                        style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 28),

          // P&L Trend Chart
          Container(
            height: 380,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.grey.shade200),
              boxShadow: [
                BoxShadow(
                    color: Colors.grey.shade200.withValues(alpha: 0.8),
                    blurRadius: 8)
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'แนวโน้มยอดขายเทียบกำไร (${_viewMode == 'MONTHLY' ? 'รายวัน' : 'รายเดือน'})',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                                color: Colors.blue,
                                borderRadius: BorderRadius.circular(2))),
                        const SizedBox(width: 6),
                        const Text('ยอดขาย', style: TextStyle(fontSize: 12)),
                        const SizedBox(width: 14),
                        Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                                color: Colors.green,
                                borderRadius: BorderRadius.circular(2))),
                        const SizedBox(width: 6),
                        const Text('กำไรขั้นต้น', style: TextStyle(fontSize: 12)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Expanded(child: _buildChart()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 💰 TAB 2: งบกระแสเงินสดจริง (Cash Flow - เกณฑ์เงินสด)
  // ==========================================
  Widget _buildCashFlowTab() {
    final hasUndatedPO = !_totalPurchasesPaid.isFinite;
    final totalInflow = _totalCashInflow;
    final totalOutflow = _totalCashOutflow;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loadError != null)
            _buildAlertBanner(_loadError!, Colors.red.shade100, Colors.red.shade800),
          if (hasUndatedPO)
            _buildAlertBanner(
                '⚠️ มีบิลสั่งซื้อสินค้า (PO) ที่สถานะ "จ่ายแล้ว" แต่ยังไม่มีบันทึกวันที่จ่ายจริง จึงยังยืนยันยอดเงินจ่ายและกระแสเงินสดไม่ได้ (กรุณาใส่วันที่จ่ายในประวัติรับเข้าสินค้า)',
                Colors.orange.shade100,
                Colors.orange.shade900),
          if (_cashError != null)
            _buildAlertBanner(
                '⚠️ ยอดรับเงินจริงยังตรวจไม่ครบ: $_cashError',
                Colors.orange.shade100,
                Colors.orange.shade900),

          // Cash Flow Basis Notice Banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.teal.shade50.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.teal.shade200),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.account_balance, color: Colors.teal.shade700, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'เกณฑ์เงินสด (Cash Basis) สำหรับบริหารสภาพคล่องและเงินในบัญชีธนาคาร',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: Colors.teal.shade900),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '• บันทึกเฉพาะเงินสดที่ไหลเข้าและไหลออกจากร้านค้าจริง (ตรงกับ Bank Statement ของบริษัท)\n'
                        '• เงินสดรับจริง: ขายสด + เงินโอน + ลูกหนี้มาชำระหนี้ (ไม่นับยอดขายเชื่อที่ยังไม่ได้เงิน)\n'
                        '• เงินสดจ่ายจริง: เงินที่โอนชำระเจ้าหนี้ซัพพลายเออร์ (ตามวันที่จ่ายจริง paidAt) + ค่าใช้จ่ายเงินสดของร้าน',
                        style: TextStyle(fontSize: 12, color: Colors.teal.shade800),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Hero Card: Net Cash Flow
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: _cashProfit >= 0
                    ? [Colors.teal.shade50, Colors.teal.shade100.withValues(alpha: 0.4)]
                    : [Colors.orange.shade50, Colors.red.shade50],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _cashProfit >= 0 ? Colors.teal.shade300 : Colors.orange.shade300,
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: _cashProfit >= 0
                      ? Colors.teal.shade100.withValues(alpha: 0.5)
                      : Colors.orange.shade100.withValues(alpha: 0.5),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: _cashProfit >= 0 ? Colors.teal.shade100 : Colors.orange.shade100,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _cashProfit >= 0 ? Icons.check_circle_outline : Icons.warning_amber_rounded,
                    color: _cashProfit >= 0 ? Colors.teal.shade800 : Colors.orange.shade900,
                    size: 36,
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            'กระแสเงินสดสุทธิ (Net Cash Flow)',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey.shade800,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: _cashProfit >= 0 ? Colors.teal.shade700 : Colors.orange.shade800,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              _cashProfit >= 0 ? '🟢 สภาพคล่องเป็นบวก' : '🟠 เงินสดจ่ายออกมากกว่ารับเข้า',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _cashProfit.isFinite ? '฿${_f(_cashProfit)}' : 'ข้อมูลรับ–จ่ายไม่ครบ',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                          color: _cashProfit >= 0 ? Colors.teal.shade900 : Colors.orange.shade900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'สูตร: รวมเงินสดรับจริง ฿${_f(totalInflow)} − รวมเงินสดจ่ายจริง ฿${_f(totalOutflow)}',
                        style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // Cash Breakdown: Inflows vs Outflows
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Left Column: กระแสเงินสดรับ (Cash Inflows)
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.teal.shade200),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.teal.shade50.withValues(alpha: 0.5),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.teal.shade50,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.arrow_downward, color: Colors.teal, size: 20),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'กระแสเงินสดรับเข้าจริง (Inflow)',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.teal),
                                ),
                                Text('รวม: ฿${_f(totalInflow)}',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.teal)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      _buildCashFlowDetailItem(
                        icon: Icons.payments_outlined,
                        color: Colors.teal,
                        title: 'เงินสดรับจากการขาย & เก็บหนี้ AR',
                        amount: _cashReceipts,
                        description:
                            'เงินสดหน้าร้าน + โอน PromptPay + ลูกหนี้มาชำระหนี้ (ไม่นับยอดขายเชื่อที่ยังไม่ได้เงิน)',
                      ),
                      const SizedBox(height: 14),
                      _buildCashFlowDetailItem(
                        icon: Icons.add_card_outlined,
                        color: Colors.cyan.shade700,
                        title: 'รายรับเงินสดอื่นๆ',
                        amount: _totalIncome,
                        description: 'เงินสดรับเข้าจากรายการอื่นๆ นอกเหนือการขาย',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 20),

              // Right Column: กระแสเงินสดจ่าย (Cash Outflows)
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.red.shade200),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.red.shade50.withValues(alpha: 0.5),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.arrow_upward, color: Colors.red, size: 20),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'กระแสเงินสดจ่ายออกจริง (Outflow)',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.red),
                                ),
                                Text('รวม: ฿${_f(totalOutflow)}',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.red)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      _buildCashFlowDetailItem(
                        icon: Icons.local_shipping_outlined,
                        color: Colors.red.shade700,
                        title: 'จ่ายชำระเจ้าหนี้ซัพพลายเออร์',
                        amount: _totalPurchasesPaid,
                        description:
                            'โอนเงินจ่ายค่าของจริงในงวดนี้ (ตาม paidAt) ไม่จำกัดว่างวดบิลสั่งของมาจากเดือนไหน',
                      ),
                      const SizedBox(height: 14),
                      _buildCashFlowDetailItem(
                        icon: Icons.receipt_long_outlined,
                        color: Colors.deepOrange,
                        title: 'ค่าใช้จ่ายเงินสดร้านค้า',
                        amount: _totalExpenses,
                        description: 'ค่าน้ำมันรถขนส่ง, ค่าไฟ, ค่าแรงรายวัน, ค่าของใช้ในร้าน',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // CFO Advisor Box (คุณแอริค)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.indigo.shade50,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.lightbulb_outline, color: Colors.indigo, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'คำแนะนำการบริหารเงินสดจาก คุณแอริค (CFO Co-Pilot):',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF1E293B)),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '1. ตรวจสอบสเตทเมนต์: ยอดเงินสดรับจริง ฿${_f(totalInflow)} และจ่ายจริง ฿${_f(totalOutflow)} ควรสอดคล้องกับรายการเดินบัญชีธนาคาร (Bank Statement) ของบริษัท\n'
                        '2. การบันทึกจ่ายเงิน: เมื่อโอนเงินจ่ายซัพพลายเออร์ ให้กดปุ่ม "จ่ายแล้ว" ในหน้าประวัติรับเข้าสินค้า พร้อมระบุวันที่โอนจริงทุกครั้ง เพื่อให้ยอดไหลเข้ากระแสเงินสดตรงเดือน\n'
                        '3. ทำไมกำไรทางบัญชีถึงไม่เท่ากับเงินสดคงเหลือ? ร้านค้าอาจมี "กำไรทางบัญชี" จากการขายสินค้า แต่เงินสดยังไม่เข้ากระเป๋าเพราะลูกค้ายังค้างชำระ (ลูกหนี้การค้า) หรือร้านนำเงินสดไปซื้อสต็อกสินค้าตุนไว้ล่วงหน้า',
                        style: const TextStyle(fontSize: 12, height: 1.5, color: Color(0xFF475569)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCashFlowDetailItem({
    required IconData icon,
    required Color color,
    required String title,
    required double amount,
    required String description,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '฿${_f(amount)}',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: color),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            description,
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
          ),
        ],
      ),
    );
  }

  Widget _buildAlertBanner(String message, Color bgColor, Color textColor) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: textColor, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 12, color: textColor, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard(
      String title, double value, Color color, IconData icon,
      {String? subtitle}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [BoxShadow(color: Colors.grey.shade100, blurRadius: 4)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(title,
                      style:
                          TextStyle(color: Colors.grey.shade600, fontSize: 13),
                      overflow: TextOverflow.ellipsis)),
            ],
          ),
          const SizedBox(height: 8),
          Text(_f(value),
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.bold, color: color)),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle,
                style: TextStyle(fontSize: 11, color: Colors.grey.shade500)),
          ]
        ],
      ),
    );
  }

  Widget _buildChart() {
    if (_chartData.isEmpty) return const Center(child: Text('ไม่มีข้อมูล'));

    return BarChart(
      BarChartData(
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => Colors.blueGrey,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              return BarTooltipItem(
                _f(rod.toY),
                const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: _viewMode == 'MONTHLY' && _chartData.length > 10
                  ? (_chartData.length / 5).toDouble()
                  : 1,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= _chartData.length) {
                  return const SizedBox();
                }
                final label = _chartData[index]['label'];
                if (_viewMode == 'MONTHLY') {
                  return Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: Text(label.split('-').last,
                          style: const TextStyle(fontSize: 10)));
                } else {
                  return Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: Text(label.split('-')[1],
                          style: const TextStyle(fontSize: 10)));
                }
              },
            ),
          ),
          leftTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        borderData: FlBorderData(show: false),
        barGroups: _chartData.asMap().entries.map((e) {
          final sales =
              double.tryParse(e.value['totalSales'].toString()) ?? 0.0;
          final cost =
              double.tryParse(e.value['totalCost'].toString()) ?? 0.0;
          final profit = sales - cost;
          return BarChartGroupData(
            x: e.key,
            barRods: [
              BarChartRodData(
                  toY: sales,
                  color: Colors.blue,
                  width: 10,
                  borderRadius: BorderRadius.circular(4)),
              if (profit.isFinite)
                BarChartRodData(
                    toY: profit,
                    color: Colors.green,
                    width: 10,
                    borderRadius: BorderRadius.circular(4)),
            ],
          );
        }).toList(),
      ),
    );
  }

  String _f(double value) {
    return value.isFinite ? NumberFormat('#,##0.00').format(value) : '— (ข้อมูลไม่ครบ)';
  }

  // ==========================================
  // 🛡️ TAB 3: ศูนย์ตรวจสอบเอกสารภาษี (Tax Audit Hub)
  // ==========================================
  Widget _buildTaxAuditTab() {
    final paidWithSlip = _paidOrders.where((o) => (o['slipImageUrl']?.toString() ?? '').trim().isNotEmpty).length;
    final paidWithoutSlip = _paidOrders.length - paidWithSlip;
    final totalPaidAmount = _paidOrders.fold(0.0, (s, o) => s + (double.tryParse(o['totalAmount']?.toString() ?? '0') ?? 0.0));

    final periodTitle = _viewMode == 'MONTHLY'
        ? '${DateFormat('MMMM', 'th').format(DateTime(2022, _selectedMonth))} ${_selectedYear + 543}'
        : 'ปี พ.ศ. ${_selectedYear + 543}';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Eric's Tax Audit Shield Banner
          _buildEricTaxShieldBanner(),
          const SizedBox(height: 20),

          // 2. Year-End Bank Reconciliation Alert
          _buildYearEndReconcileBanner(),
          const SizedBox(height: 24),

          // 3. Section: Family Tax Optimization Pack (5 Members)
          _buildFamilyTaxSection(periodTitle),
          const SizedBox(height: 28),

          // 4. Section: Substitute Receipt Form บก.111
          _buildSubstituteReceiptSection(periodTitle),
          const SizedBox(height: 28),

          // 5. Section: PO Payment Slip Audit Hub
          _buildPOSlipAuditSection(totalPaidAmount, paidWithSlip, paidWithoutSlip),
        ],
      ),
    );
  }

  Widget _buildEricTaxShieldBanner() {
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
            child: const Icon(Icons.shield_outlined, color: Color(0xFF38BDF8), size: 30),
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
                      label: Text('คุณแอริค CFO Co-Pilot', style: TextStyle(color: Colors.white, fontSize: 10)),
                      backgroundColor: Color(0xFF0284C7),
                      padding: EdgeInsets.zero,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'สรรพากรมีอำนาจตัดรายจ่ายที่ไม่สามารถพิสูจน์ตัวตนผู้รับเงินได้ทิ้งทันที และปรับภาษีนิติบุคคลย้อนหลัง 20% พร้อมเบี้ยปรับ!\n'
                  'ร้าน ส.บริการ ท่าข้าม จำกัด ใช้ชุดหลักฐาน 3 ประสานป้องกัน 100%: '
                  '1) ใบสำคัญรับเงิน / ใบแทนใบเสร็จ บก.111  '
                  '2) สำเนาบัตร ปชช. เซ็นรับรอง  '
                  '3) สลิปโอนเงินธนาคารที่มีชื่อผู้รับตรงกัน',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildYearEndReconcileBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: const Row(
        children: [
          Icon(Icons.notifications_active_outlined, color: Color(0xFFD97706), size: 24),
          SizedBox(width: 14),
          Expanded(
            child: Text(
              '🔔 การแจ้งเตือนกระทบยอดสิ้นปี: ทุกสิ้นปี ต้องรวบรวมเช็ค, ใบเสร็จรับเงิน, และสลิปโอนเงินทั้งหมด มากระทบยอด (Bank Reconciliation) กับ Bank Statement ธนาคาร และสมุดบัญชีรายวัน เพื่อเตรียมปิดงบส่งผู้สอบบัญชี (CPA)',
              style: TextStyle(color: Color(0xFF92400E), fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------
  // Family Tax Optimization Section
  // ----------------------------------------------------
  List<Map<String, dynamic>> _getFamilyTaxPackages() {
    return [
      {
        'id': 'father_rent',
        'name': 'นายศิริศักดิ์ ศิริสถิตย์กุล',
        'role': 'คุณพ่อ (เจ้าของกรรมสิทธิ์ที่ดินและโกดัง)',
        'idCard': '3-8404-00123-45-6',
        'address': 'ต.ท่าข้าม อ.พุนพิน จ.สุราษฎร์ธานี',
        'bankName': 'ธนาคารกสิกรไทย',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'ค่าเช่าที่ดินและอาคารโกดัง',
        'grossAmount': 25000.0,
        'whtRate': 0.05,
        'note': 'สัญญาเช่าโกดังและลานกองวัสดุ ประจำเดือน',
      },
      {
        'id': 'father_advisor',
        'name': 'นายศิริศักดิ์ ศิริสถิตย์กุล',
        'role': 'คุณพ่อ (ที่ปรึกษาอาวุโส อายุ 65+ ปี)',
        'idCard': '3-8404-00123-45-6',
        'address': 'ต.ท่าข้าม อ.พุนพิน จ.สุราษฎร์ธานี',
        'bankName': 'ธนาคารกสิกรไทย',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'ค่าที่ปรึกษาการบริหารจัดการทั่วไป',
        'grossAmount': 20000.0,
        'whtRate': 0.0,
        'note': 'ที่ปรึกษาการบริหารจัดการ ประจำเดือน (ยกเว้นภาษีผู้สูงอายุ 65+)',
      },
      {
        'id': 'mother_advisor',
        'name': 'นางกิ่งกาญจน์ ศิริสถิตย์กุล',
        'role': 'คุณแม่ (ที่ปรึกษาฝ่ายการเงินและการค้า)',
        'idCard': '3-8404-00234-56-7',
        'address': 'ต.ท่าข้าม อ.พุนพิน จ.สุราษฎร์ธานี',
        'bankName': 'ธนาคารไทยพาณิชย์',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'ค่าที่ปรึกษาฝ่ายการเงินและการค้า',
        'grossAmount': 25000.0,
        'whtRate': 0.0,
        'note': 'ที่ปรึกษาการเงินและจัดซื้อ ประจำเดือน',
      },
      {
        'id': 'miti_fleet',
        'name': 'นายมิติ ศิริสถิตย์กุล',
        'role': 'พี่ติ (เจ้าของกรรมสิทธิ์รถขนส่ง)',
        'idCard': '1-8499-00345-67-8',
        'address': 'ต.ท่าข้าม อ.พุนพิน จ.สุราษฎร์ธานี',
        'bankName': 'ธนาคารกรุงเทพ',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'ค่าเช่ารถขนส่ง 4 คัน (ดั้มใหญ่, เครน, ดั้มเล็ก, ปิคอัพ)',
        'grossAmount': 29500.0,
        'whtRate': 0.05,
        'note': 'ค่าเช่ารถยนต์และเครื่องจักรขนส่ง ประจำเดือน',
      },
      {
        'id': 'sister_fleet_procure',
        'name': 'น.ส.ศศิภา ศิริสถิตย์กุล',
        'role': 'น้องสาว / คุณกิ๊ก (เช่าโฟล์คลิฟท์ & จัดซื้อ)',
        'idCard': '1-8499-00456-78-9',
        'address': 'ต.ท่าข้าม อ.พุนพิน จ.สุราษฎร์ธานี',
        'bankName': 'ธนาคารกสิกรไทย',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'ค่าเช่าโฟล์คลิฟท์ (15k WHT 5%) + ค่าที่ปรึกษาจัดซื้อ (20k WHT 3%)',
        'items': [
          PaymentVoucherItem(description: 'ค่าเช่ารถโฟล์คลิฟท์ยกสินค้า', amount: 15000.0, whtRate: 0.05),
          PaymentVoucherItem(description: 'ค่าที่ปรึกษาและประสานงานจัดซื้อ', amount: 20000.0, whtRate: 0.03),
        ],
        'grossAmount': 35000.0,
        'whtRate': 0.03857,
        'note': 'ค่าเช่าเครื่องจักรและบริการประสานงานจัดซื้อ ประจำเดือน',
      },
    ];
  }

  Widget _buildFamilyTaxSection(String periodTitle) {
    final packages = _getFamilyTaxPackages();
    final totalMonthly = packages.fold(0.0, (s, p) => s + (p['grossAmount'] as double));

    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.family_restroom, color: Colors.indigo, size: 24),
                        SizedBox(width: 8),
                        Text(
                          'ชุดเอกสารดึงเงินเข้าครอบครัว 5 ท่าน (Family Tax Pack)',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'รอบ: $periodTitle | ยอดเบิกจ่ายรวม: ${_f(totalMonthly)} บาท/เดือน (ปลอดภาษีบุคคล 100%)',
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.print, size: 18),
                  label: const Text('🖨️ พิมพ์ชุดเอกสารครอบครัวทั้งหมด (5 ท่าน)'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.indigo,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: () => _printMasterFamilyPack(packages),
                ),
              ],
            ),
            const Divider(height: 24),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: packages.length,
              separatorBuilder: (_, __) => const Divider(height: 16),
              itemBuilder: (context, idx) {
                final p = packages[idx];
                final gross = p['grossAmount'] as double;
                final whtRate = p['whtRate'] as double;
                final whtAmount = p.containsKey('items')
                    ? (p['items'] as List<PaymentVoucherItem>).fold(0.0, (s, itm) => s + itm.whtAmount)
                    : (gross * whtRate);
                final net = gross - whtAmount;

                return Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: Colors.indigo.shade50,
                      child: Text('${idx + 1}', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo)),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p['name'], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          Text(p['role'], style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
                          Text(p['type'], style: TextStyle(color: Colors.blueGrey.shade600, fontSize: 11)),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('ยอดเบิก: ${_f(gross)} บ.', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          Text(
                            whtAmount > 0 ? 'หัก ณ ที่จ่าย: -${_f(whtAmount)} บ.' : 'หัก ณ ที่จ่าย: 0.00 บ. (ยกเว้น)',
                            style: TextStyle(color: whtAmount > 0 ? Colors.red.shade700 : Colors.green.shade700, fontSize: 11),
                          ),
                          Text('ยอดจ่ายสุทธิ: ${_f(net)} บ.', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo, fontSize: 12.5)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.print_outlined, size: 16),
                      label: const Text('พิมพ์ใบสำคัญรับเงิน', style: TextStyle(fontSize: 12)),
                      onPressed: () => _printSingleFamilyVoucher(p),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _printSingleFamilyVoucher(Map<String, dynamic> person) async {
    final now = DateTime(_selectedYear, _selectedMonth, 28);
    final voucherNo = 'PV-$_selectedYear${_selectedMonth.toString().padLeft(2, '0')}-${person['id']}';
    
    List<PaymentVoucherItem> items;
    if (person.containsKey('items')) {
      items = person['items'] as List<PaymentVoucherItem>;
    } else {
      items = [
        PaymentVoucherItem(
          description: person['type'],
          amount: person['grossAmount'] as double,
          whtRate: person['whtRate'] as double,
          note: person['note'],
        )
      ];
    }

    try {
      final pdfBytes = await PaymentVoucherPdfGenerator().generate(
        voucherNo: voucherNo,
        date: now,
        payeeName: person['name'],
        payeeIdCard: person['idCard'],
        payeeAddress: person['address'],
        bankName: person['bankName'],
        bankAccountNo: person['bankAccountNo'],
        items: items,
        note: person['note'],
      );

      await Printing.layoutPdf(
        name: 'ใบสำคัญรับเงิน_${person['name']}.pdf',
        onLayout: (_) => pdfBytes,
      );
    } catch (e) {
      if (mounted) {
        AlertService.show(context: context, message: 'พิมพ์เอกสารไม่สำเร็จ: $e', type: 'error');
      }
    }
  }

  Future<void> _printMasterFamilyPack(List<Map<String, dynamic>> packages) async {
    for (var p in packages) {
      await _printSingleFamilyVoucher(p);
    }
  }

  // ----------------------------------------------------
  // Substitute Receipt Form (แบบ บก.111)
  // ----------------------------------------------------
  Widget _buildSubstituteReceiptSection(String periodTitle) {
    return Card(
      elevation: 1,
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
              child: const Icon(Icons.receipt_long, color: Colors.amber, size: 28),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ใบรับรองแทนใบเสร็จรับเงิน (แบบ บก.111)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'ใช้สำหรับรายจ่ายเบ็ดเตล็ดหน้าร้าน/ค่าแรงรายวัน ที่ร้านค้าหรือผู้รับจ้างไม่สามารถออกใบเสร็จรับเงินได้',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                  ),
                ],
              ),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: const Text('➕ สร้างและพิมพ์ใบแทนใบเสร็จ (บก.111)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber.shade800,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => _showSubstituteReceiptDialog(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSubstituteReceiptDialog() async {
    final claimantController = TextEditingController(text: 'นายมิติ ศิริสถิตย์กุล');
    final positionController = TextEditingController(text: 'กรรมการผู้จัดการ');
    DateTime receiptDate = DateTime(_selectedYear, _selectedMonth, DateTime.now().day);

    List<Map<String, dynamic>> items = [
      {
        'desc': TextEditingController(text: 'ค่าจ้างขนถ่ายวัสดุลงของชั่วคราว'),
        'amount': TextEditingController(text: '500.00'),
        'reason': TextEditingController(text: 'ผู้รับจ้างทั่วไปไม่มีใบเสร็จรับเงิน'),
      }
    ];

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          double total = 0.0;
          for (var itm in items) {
            total += double.tryParse((itm['amount'] as TextEditingController).text) ?? 0.0;
          }

          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.receipt_long, color: Colors.amber),
                SizedBox(width: 8),
                Text('สร้างใบรับรองแทนใบเสร็จรับเงิน (แบบ บก.111)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: 680,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: claimantController,
                            decoration: const InputDecoration(labelText: 'ชื่อผู้เบิกจ่าย / ผู้รับรอง', border: OutlineInputBorder()),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: positionController,
                            decoration: const InputDecoration(labelText: 'ตำแหน่ง', border: OutlineInputBorder()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('รายการรายจ่ายที่ไม่มีใบเสร็จ:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        TextButton.icon(
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('เพิ่มแถว'),
                          onPressed: () {
                            setDlgState(() {
                              items.add({
                                'desc': TextEditingController(),
                                'amount': TextEditingController(text: '0.00'),
                                'reason': TextEditingController(text: 'ร้านค้าไม่มีใบเสร็จรับเงิน'),
                              });
                            });
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...items.asMap().entries.map((entry) {
                      final i = entry.key;
                      final item = entry.value;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: item['desc'],
                                decoration: InputDecoration(labelText: 'รายการที่ ${i + 1}', border: const OutlineInputBorder(), isDense: true),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: item['amount'],
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'จำนวนเงิน (บาท)', border: OutlineInputBorder(), isDense: true),
                                onChanged: (_) => setDlgState(() {}),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: item['reason'],
                                decoration: const InputDecoration(labelText: 'เหตุผลที่ไม่มีใบเสร็จ', border: OutlineInputBorder(), isDense: true),
                              ),
                            ),
                            if (items.length > 1)
                              IconButton(
                                icon: const Icon(Icons.delete_outline, color: Colors.red),
                                onPressed: () {
                                  setDlgState(() => items.removeAt(i));
                                },
                              ),
                          ],
                        ),
                      );
                    }),
                    const Divider(height: 24),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('รวมเงินทั้งสิ้น:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          Text('${_f(total)} บาท', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.indigo)),
                        ],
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
                icon: const Icon(Icons.print, size: 16),
                label: const Text('พิมพ์เอกสาร (A4)'),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.amber.shade800, foregroundColor: Colors.white),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final receiptItems = items.map((itm) {
                    final desc = (itm['desc'] as TextEditingController).text.trim();
                    final amt = double.tryParse((itm['amount'] as TextEditingController).text) ?? 0.0;
                    final rsn = (itm['reason'] as TextEditingController).text.trim();
                    return SubstituteReceiptItem(
                      date: receiptDate,
                      description: desc.isNotEmpty ? desc : 'ค่าใช้จ่ายดำเนินงาน',
                      amount: amt,
                      reasonNoReceipt: rsn.isNotEmpty ? rsn : 'ร้านค้าไม่สามารถออกใบเสร็จได้',
                    );
                  }).toList();

                  final docNo = 'บก111-$_selectedYear${_selectedMonth.toString().padLeft(2, '0')}-${DateTime.now().millisecondsSinceEpoch % 10000}';

                  final pdfBytes = await SubstituteReceiptPdfGenerator().generate(
                    documentNo: docNo,
                    date: receiptDate,
                    claimantName: claimantController.text.trim(),
                    claimantPosition: positionController.text.trim(),
                    items: receiptItems,
                  );

                  await Printing.layoutPdf(
                    name: 'ใบแทนใบเสร็จ_บก111_$docNo.pdf',
                    onLayout: (_) => pdfBytes,
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  // ----------------------------------------------------
  // PO Payment Slip Audit Hub
  // ----------------------------------------------------
  Widget _buildPOSlipAuditSection(double totalPaidAmount, int paidWithSlip, int paidWithoutSlip) {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.receipt, color: Colors.teal, size: 24),
                const SizedBox(width: 8),
                const Text(
                  'ตรวจสอบสลิปการจ่ายเงินค่าสินค้า (PO Payment Slip Audit)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const Spacer(),
                Text(
                  'บิลจ่ายแล้ว ${_paidOrders.length} บิล | รวม ${_f(totalPaidAmount)} บาท',
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _buildSummaryCard(
                    'สลิปครบถ้วน (พร้อมส่งภาษี)',
                    paidWithSlip.toDouble(),
                    Colors.green,
                    Icons.check_circle_outline,
                    subtitle: 'แนบสลิปโอนเงินเรียบร้อย',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildSummaryCard(
                    'ขาดสลิป (ต้องติดตาม)',
                    paidWithoutSlip.toDouble(),
                    paidWithoutSlip > 0 ? Colors.orange.shade800 : Colors.grey,
                    Icons.warning_amber_rounded,
                    subtitle: paidWithoutSlip > 0 ? '⚠️ เสี่ยงสรรพากรตัดเป็นรายจ่ายต้องห้าม' : 'ไม่มีบิลตกหล่น',
                  ),
                ),
              ],
            ),
            const Divider(height: 28),
            if (_paidOrders.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24.0),
                  child: Text('ไม่มีบิลสั่งซื้อที่บันทึกจ่ายเงินในรอบที่เลือก'),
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
                  final supplier = po['supplierName']?.toString() ?? 'ไม่ระบุซัพพลายเออร์';
                  final amount = double.tryParse(po['totalAmount']?.toString() ?? '0') ?? 0.0;
                  final paidAt = po['paidAt'] != null ? DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(po['paidAt'].toString())) : '-';
                  final slipUrl = po['slipImageUrl']?.toString();
                  final hasSlip = slipUrl != null && slipUrl.trim().isNotEmpty;
                  final payMethod = po['paymentMethod']?.toString() ?? 'โอนเงิน';

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: hasSlip ? Colors.green.shade50 : Colors.orange.shade50,
                          child: Icon(
                            hasSlip ? Icons.check : Icons.priority_high,
                            size: 16,
                            color: hasSlip ? Colors.green : Colors.orange.shade800,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(docNo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              Text('จ่ายเมื่อ: $paidAt', style: TextStyle(color: Colors.grey.shade600, fontSize: 11)),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(supplier, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              Text('ช่องทาง: $payMethod', style: TextStyle(color: Colors.blueGrey.shade700, fontSize: 11)),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            '${_f(amount)} บ.',
                            textAlign: TextAlign.end,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.blueAccent),
                          ),
                        ),
                        const SizedBox(width: 16),
                        if (hasSlip) ...[
                          OutlinedButton.icon(
                            icon: const Icon(Icons.receipt_outlined, size: 16, color: Colors.green),
                            label: const Text('ดูสลิป', style: TextStyle(color: Colors.green, fontSize: 12)),
                            onPressed: () => _showSlipPreviewDialog(slipUrl, docNo),
                          ),
                          const SizedBox(width: 8),
                        ],
                        ElevatedButton.icon(
                          icon: Icon(hasSlip ? Icons.edit_outlined : Icons.attach_file, size: 16),
                          label: Text(hasSlip ? 'เปลี่ยน' : 'แนบสลิป', style: const TextStyle(fontSize: 12)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: hasSlip ? Colors.grey.shade200 : Colors.teal,
                            foregroundColor: hasSlip ? Colors.black87 : Colors.white,
                            elevation: hasSlip ? 0 : 1,
                          ),
                          onPressed: () => _showAttachSlipDialog(po),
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

  void _showSlipPreviewDialog(String slipUrl, String docNo) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.receipt, color: Colors.teal),
            const SizedBox(width: 8),
            Text('สลิปโอนเงิน: $docNo', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ),
        content: SizedBox(
          width: 450,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (File(slipUrl).existsSync())
                Image.file(File(slipUrl), fit: BoxFit.contain)
              else if (slipUrl.startsWith('http'))
                Image.network(slipUrl, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Text('ไม่สามารถโหลดรูปภาพได้'))
              else
                Text('พาธไฟล์สลิป: $slipUrl', style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('ปิด')),
        ],
      ),
    );
  }

  Future<void> _showAttachSlipDialog(Map<String, dynamic> po) async {
    final poId = int.tryParse(po['id'].toString()) ?? 0;
    final docNo = po['documentNo']?.toString() ?? 'PO';
    Uint8List? pickedBytes;
    String? pickedName;

    final result = await showDialog<Uint8List>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.attach_file, color: Colors.teal),
                const SizedBox(width: 8),
                Text('แนบสลิปโอนเงิน: $docNo', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ซัพพลายเออร์: ${po['supplierName']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('ยอดชำระ: ${_f(double.tryParse(po['totalAmount']?.toString() ?? '0') ?? 0.0)} บาท'),
                  const Divider(height: 20),
                  if (pickedBytes != null) ...[
                    Container(
                      height: 160,
                      width: double.infinity,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.shade300),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.memory(pickedBytes!, fit: BoxFit.contain),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('ไฟล์ที่เลือก: $pickedName', style: const TextStyle(fontSize: 12, color: Colors.teal)),
                    const SizedBox(height: 12),
                  ] else ...[
                    Container(
                      height: 120,
                      width: double.infinity,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade50,
                        border: Border.all(color: Colors.grey.shade300, style: BorderStyle.solid),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.cloud_upload_outlined, size: 36, color: Colors.grey.shade400),
                          const SizedBox(height: 6),
                          const Text('กดปุ่มด้านล่าง หรือกด Ctrl+V เพื่อวางรูปสลิป', style: TextStyle(color: Colors.black54, fontSize: 12)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.paste, size: 16, color: Colors.teal),
                          label: const Text('วางรูป [Ctrl+V]', style: TextStyle(fontSize: 12)),
                          onPressed: () async {
                            final bytes = await Pasteboard.image;
                            if (bytes != null && bytes.isNotEmpty) {
                              setDialogState(() {
                                pickedBytes = bytes;
                                pickedName = 'clipboard_slip_${DateTime.now().millisecondsSinceEpoch}.jpg';
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.file_upload_outlined, size: 16),
                          label: const Text('เลือกไฟล์สลิป', style: TextStyle(fontSize: 12)),
                          onPressed: () async {
                            final picked = await FilePicker.platform.pickFiles(
                              type: FileType.custom,
                              allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
                            );
                            if (picked != null && picked.files.isNotEmpty) {
                              final path = picked.files.first.path;
                              if (path != null) {
                                final bytes = await File(path).readAsBytes();
                                setDialogState(() {
                                  pickedBytes = bytes;
                                  pickedName = picked.files.first.name;
                                });
                              }
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('ยกเลิก')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
                onPressed: pickedBytes != null ? () => Navigator.pop(ctx, pickedBytes) : null,
                child: const Text('อัปโหลดและบันทึก'),
              ),
            ],
          );
        },
      ),
    );

    if (result != null) {
      final savedUrl = await SlipStorageService().processAndStoreSlip(result, docNo);
      await _purchaseRepo.updatePOSlip(poId, savedUrl);
      if (mounted) {
        AlertService.show(context: context, message: '✅ แนบสลิปเรียบร้อย', type: 'success');
        _loadData();
      }
    }
  }

}
