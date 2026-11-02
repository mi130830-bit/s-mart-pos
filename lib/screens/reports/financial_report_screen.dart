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
      length: 2,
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
            ],
          ),
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : TabBarView(
                children: [
                  _buildAccountingPLTab(),
                  _buildCashFlowTab(),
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
}
