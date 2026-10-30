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
  double _totalPurchases = 0.0; // ยอดรับของเข้าสต็อก (PO Received)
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
    setState(() { _isLoading = true; _loadError = null; });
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
      } catch (e) { cashError = '$e'; }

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
      if (mounted && generation == _loadGeneration) setState(() { _isLoading = false; _loadError = 'โหลดรายงานไม่สำเร็จ: $e'; });
    }
  }

  // Calculation Helpers
  double get _grossProfit => _totalSales - _totalCost;
  // กำไรสุทธิ = กำไรขั้นต้น + รายรับอื่น - ค่าใช้จ่ายร้านค้า
  double get _netProfit => _grossProfit + _totalIncome - _totalExpenses;
  // กระแสเงินสด = (เงินสดรับจริงจากการขาย + รายรับอื่น) - ยอดจ่ายค่าของจริง - ค่าใช้จ่ายร้านค้า
  double get _cashProfit =>
      (_cashReceipts + _totalIncome) - _totalPurchasesPaid - _totalExpenses;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.isEmbedded,
        title: const Text('สรุปบัญชีการเงิน (Financial Report)'),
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
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  if (_loadError != null) Text(_loadError!, style: const TextStyle(color: Colors.red)),
                  if (!_totalPurchasesPaid.isFinite) const Text('มี PO จ่ายแล้วแต่ไม่มีวันที่จ่าย จึงยังยืนยันรายจ่ายรวมและกระแสเงินสดไม่ได้', style: TextStyle(color: Colors.orange)),
                  if (_cashError != null) Text('ยอดรับเงินจริงยังตรวจไม่ครบ: $_cashError', style: const TextStyle(color: Colors.orange)),
                  if (!_totalCost.isFinite) const Text('ทุนย้อนหลังบางรายการไม่มีหลักฐาน จึงยังไม่แสดงกำไร ห้ามใช้ทุนปัจจุบันแทนบิลเก่า', style: TextStyle(color: Colors.orange)),
                  const Text('ยอดขายตามวันออกบิล รวมขายเชื่อและหักบิลคืน • รับชำระหนี้นับเฉพาะเงินรับ ไม่ใช่ยอดขายใหม่\nยอดตามบิลรวมภาษี (ถ้ามี); รายการคืนแบบเก่าที่แก้บิลเดิมอาจกระทบยอดย้อนหลัง'),
                  // Summary Cards Row
                  Row(
                    children: [
                      Expanded(
                          child: _buildSummaryCard('ยอดขาย (Sales)',
                              _totalSales, Colors.blue, Icons.monetization_on)),
                      const SizedBox(width: 16),
                      Expanded(
                          child: _buildSummaryCard('ส่วนต่างยอดบิล−ทุน',
                              _grossProfit, Colors.green, Icons.trending_up,
                              subtitle:
                                  _totalSales > 0 && _grossProfit.isFinite ? '${(_grossProfit / _totalSales * 100).toStringAsFixed(1)}% margin' : 'คำนวณ margin ไม่ได้')),
                      const SizedBox(width: 16),
                      Expanded(
                          child: _buildSummaryCard(
                              'รายจ่ายรวม',
                              _totalExpenses + _totalPurchasesPaid,
                              Colors.red,
                              Icons.money_off,
                              subtitle:
                                  'จ่ายของ: ${_f(_totalPurchasesPaid)} (PO ตามวันสร้าง: ${_f(_totalPurchases)}) / ร้าน: ${_f(_totalExpenses)}')),
                      const SizedBox(width: 16),
                      Expanded(
                          child: _buildSummaryCard('รายรับอื่นๆ', _totalIncome,
                              Colors.teal, Icons.add_circle)),
                    ],
                  ),
                  const SizedBox(height: 24),
                  // Profit & Cash Flow Highlights
                  Row(
                    children: [
                      // Net Profit
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: _netProfit >= 0 ? Colors.teal.shade50 : Colors.red.shade50,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: _netProfit >= 0 ? Colors.teal.shade200 : Colors.red.shade200),
                          ),
                          child: Column(
                            children: [
                              Text('ส่วนต่างหลังค่าใช้จ่าย (ยอดบิลรวมภาษี)', style: TextStyle(fontSize: 16, color: Colors.grey.shade700)),
                              const SizedBox(height: 8),
                              Text('฿${_f(_netProfit)}', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: _netProfit >= 0 ? Colors.teal.shade800 : Colors.red.shade800)),
                              const SizedBox(height: 8),
                              Text('(ยอดบิล − ทุน + รายรับอื่น − ค่าใช้จ่าย; ยังไม่แยก VAT)', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      // Cash Flow (Sales - Purchases Paid - Expenses)
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: _cashProfit >= 0 ? Colors.blue.shade50 : Colors.orange.shade50,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: _cashProfit >= 0 ? Colors.blue.shade200 : Colors.orange.shade200),
                          ),
                          child: Column(
                            children: [
                              Text('กระแสเงินสด (Cash Flow)', style: TextStyle(fontSize: 16, color: Colors.grey.shade700)),
                              const SizedBox(height: 8),
                              Text(_cashProfit.isFinite ? '฿${_f(_cashProfit)}' : 'ข้อมูลรับ–จ่ายไม่ครบ', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: _cashProfit >= 0 ? Colors.blue.shade800 : Colors.orange.shade800)),
                              const SizedBox(height: 8),
                              Text('(รับสุทธิจากขาย/ชำระหนี้ + รายรับอื่น − จ่ายค่าของ − ค่าใช้จ่าย)', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      // Inventory Valuation
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: Colors.purple.shade50,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.purple.shade200),
                          ),
                          child: Column(
                            children: [
                              Text('มูลค่าสต็อกปัจจุบัน (ไม่ใช่ยอดสิ้นงวด)', style: TextStyle(fontSize: 16, color: Colors.grey.shade700)),
                              const SizedBox(height: 8),
                              Text('฿${_f(_inventoryValuation)}', style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.purple.shade800)),
                              const SizedBox(height: 8),
                              Text('(สต็อกคงเหลือ x ราคาทุน)', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  // Chart Section
                  Container(
                    height: 400,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(color: Colors.grey.shade200, blurRadius: 10)
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                                'กราฟแสดงแนวโน้ม (${_viewMode == 'MONTHLY' ? 'รายวัน' : 'รายเดือน'})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 16)),
                            const Spacer(),
                            Row(
                              children: [
                                Container(width: 12, height: 12, decoration: BoxDecoration(color: Colors.blue, borderRadius: BorderRadius.circular(2))),
                                const SizedBox(width: 4),
                                const Text('ยอดขาย', style: TextStyle(fontSize: 12)),
                                const SizedBox(width: 12),
                                Container(width: 12, height: 12, decoration: BoxDecoration(color: Colors.green, borderRadius: BorderRadius.circular(2))),
                                const SizedBox(width: 4),
                                const Text('กำไร', style: TextStyle(fontSize: 12)),
                              ],
                            )
                          ],
                        ),
                        const SizedBox(height: 24),
                        Expanded(child: _buildChart()),
                      ],
                    ),
                  )
                ],
              ),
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
              // ✅ Fix: Adjust interval for daily view to prevent overcrowding
              interval: _viewMode == 'MONTHLY' && _chartData.length > 10
                  ? (_chartData.length / 5).toDouble()
                  : 1,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index < 0 || index >= _chartData.length) {
                  return const SizedBox();
                }
                final label = _chartData[index]['label'];
                // Format label based on view mode
                if (_viewMode == 'MONTHLY') {
                  // yyyy-MM-dd -> dd
                  return Padding(
                      padding: const EdgeInsets.only(top: 8.0),
                      child: Text(label.split('-').last,
                          style: const TextStyle(fontSize: 10)));
                } else {
                  // yyyy-MM -> MM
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
              if (profit.isFinite) BarChartRodData(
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
