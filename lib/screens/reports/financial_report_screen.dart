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
import 'accounting_export_tab.dart'; // [TAX-PHASE1] ศูนย์ส่งออกบัญชี

class FinancialReportScreen extends StatefulWidget {
  final bool isEmbedded;
  final int initialTabIndex;
  const FinancialReportScreen({super.key, this.isEmbedded = false, this.initialTabIndex = 0});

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
  double _totalPurchases = 0.0; // à¸¢à¸­à¸”à¸£à¸±à¸šà¸‚à¸­à¸‡à¹€à¸‚à¹‰à¸²à¸ªà¸•à¹‡à¸­à¸ (PO Received à¸•à¸²à¸¡à¸§à¸±à¸™à¸£à¸±à¸šà¸‚à¸­à¸‡)
  double _totalPurchasesPaid = 0.0; // à¸¢à¸­à¸”à¸ˆà¹ˆà¸²à¸¢à¸„à¹ˆà¸²à¸‚à¸­à¸‡à¸ˆà¸£à¸´à¸‡ (PO Paid à¸•à¸²à¸¡à¸§à¸±à¸™à¸—à¸µà¹ˆà¸ˆà¹ˆà¸²à¸¢à¸ˆà¸£à¸´à¸‡)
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
          _loadError = 'à¹‚à¸«à¸¥à¸”à¸£à¸²à¸¢à¸‡à¸²à¸™à¹„à¸¡à¹ˆà¸ªà¸³à¹€à¸£à¹‡à¸ˆ: $e';
        });
      }
    }
  }

  // Accounting P&L (à¹€à¸à¸“à¸‘à¹Œà¸„à¸‡à¸„à¹‰à¸²à¸‡)
  double get _grossProfit => _totalSales - _totalCost;
  double get _netProfit => _grossProfit + _totalIncome - _totalExpenses;

  // Cash Flow (à¹€à¸à¸“à¸‘à¹Œà¹€à¸‡à¸´à¸™à¸ªà¸”)
  double get _totalCashInflow => _cashReceipts + _totalIncome;
  double get _totalCashOutflow => _totalPurchasesPaid + _totalExpenses;
  double get _cashProfit => _totalCashInflow - _totalCashOutflow;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      initialIndex: widget.initialTabIndex,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !widget.isEmbedded,
          title: const Row(
            children: [
              Icon(Icons.analytics_outlined, color: Colors.blueAccent),
              SizedBox(width: 8),
              Text('à¸ªà¸£à¸¸à¸›à¸šà¸±à¸à¸Šà¸µà¸à¸²à¸£à¹€à¸‡à¸´à¸™ & à¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”',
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
                DropdownMenuItem(value: 'MONTHLY', child: Text('à¸£à¸²à¸¢à¹€à¸”à¸·à¸­à¸™')),
                DropdownMenuItem(value: 'YEARLY', child: Text('à¸£à¸²à¸¢à¸›à¸µ')),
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
                text: 'à¸œà¸¥à¸›à¸£à¸°à¸à¸­à¸šà¸à¸²à¸£ (à¸‡à¸šà¸šà¸±à¸à¸Šà¸µ P&L)',
              ),
              Tab(
                icon: Icon(Icons.account_balance_wallet_outlined),
                text: 'à¸‡à¸šà¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”à¸ˆà¸£à¸´à¸‡ (Cash Flow)',
              ),
              Tab(
                icon: Icon(Icons.verified_user_outlined),
                text: 'ðŸ›¡ï¸ à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹€à¸­à¸à¸ªà¸²à¸£à¸ à¸²à¸©à¸µ (Tax Audit Hub)',
              ),
              Tab(
                icon: Icon(Icons.account_balance),
                text: 'ส่งออกบัญชี & ภาษี',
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
                  const AccountingExportTab(), // [TAX-PHASE1] ส่งออกบัญชีและภาษี
                ],
              ),
      ),
    );
  }

  // ==========================================
  // ðŸ“‘ TAB 1: à¸œà¸¥à¸›à¸£à¸°à¸à¸­à¸šà¸à¸²à¸£ (à¸‡à¸šà¸šà¸±à¸à¸Šà¸µ P&L - à¹€à¸à¸“à¸‘à¹Œà¸„à¸‡à¸„à¹‰à¸²à¸‡)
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
                'à¸—à¸¸à¸™à¸¢à¹‰à¸­à¸™à¸«à¸¥à¸±à¸‡à¸šà¸²à¸‡à¸£à¸²à¸¢à¸à¸²à¸£à¹„à¸¡à¹ˆà¸¡à¸µà¸«à¸¥à¸±à¸à¸à¸²à¸™ à¸ˆà¸¶à¸‡à¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¹à¸ªà¸”à¸‡à¸à¸³à¹„à¸£ à¸«à¹‰à¸²à¸¡à¹ƒà¸Šà¹‰à¸—à¸¸à¸™à¸›à¸±à¸ˆà¸ˆà¸¸à¸šà¸±à¸™à¹à¸—à¸™à¸šà¸´à¸¥à¹€à¸à¹ˆà¸²',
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
                        'à¹€à¸à¸“à¸‘à¹Œà¸„à¸‡à¸„à¹‰à¸²à¸‡ (Accrual Basis) à¸ªà¸³à¸«à¸£à¸±à¸šà¸¥à¸‡à¸šà¸±à¸à¸Šà¸µà¹à¸¥à¸°à¸„à¸³à¸™à¸§à¸“à¸ à¸²à¸©à¸µà¸›à¸£à¸°à¸ˆà¸³à¹€à¸”à¸·à¸­à¸™/à¸›à¸µ',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: Colors.blue.shade900),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'â€¢ à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸•à¸²à¸¡à¸§à¸±à¸™à¸­à¸­à¸à¸šà¸´à¸¥ (à¸£à¸§à¸¡à¸šà¸´à¸¥à¹€à¸‡à¸´à¸™à¸ªà¸” + à¸šà¸´à¸¥à¸‚à¸²à¸¢à¹€à¸Šà¸·à¹ˆà¸­ à¹à¸¥à¸°à¸«à¸±à¸à¹ƒà¸šà¸¥à¸”à¸«à¸™à¸µà¹‰/à¸šà¸´à¸¥à¸„à¸·à¸™)\n'
                        'â€¢ à¸•à¹‰à¸™à¸—à¸¸à¸™à¸‚à¸²à¸¢ (COGS) à¸„à¸´à¸”à¸•à¸²à¸¡à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸‚à¸²à¸¢à¸ˆà¸£à¸´à¸‡à¹ƒà¸™à¸šà¸´à¸¥ | à¸¢à¸­à¸”à¸‹à¸·à¹‰à¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¹€à¸‚à¹‰à¸²à¸ªà¸•à¹‡à¸­à¸à¹à¸ªà¸”à¸‡à¸•à¸²à¸¡à¸§à¸±à¸™à¸•à¸£à¸§à¸ˆà¸£à¸±à¸šà¸‚à¸­à¸‡à¹€à¸‚à¹‰à¸²à¸„à¸¥à¸±à¸‡ (PO Received)',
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
                  'à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸•à¸²à¸¡à¸šà¸´à¸¥ (Sales)',
                  _totalSales,
                  Colors.blue,
                  Icons.point_of_sale,
                  subtitle: 'à¸£à¸§à¸¡à¸‚à¸²à¸¢à¸ªà¸” + à¸‚à¸²à¸¢à¹€à¸Šà¸·à¹ˆà¸­ (à¸«à¸±à¸à¸„à¸·à¸™à¸šà¸´à¸¥)',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSummaryCard(
                  'à¸•à¹‰à¸™à¸—à¸¸à¸™à¸‚à¸²à¸¢ (COGS)',
                  _totalCost,
                  Colors.orange.shade800,
                  Icons.inventory_2,
                  subtitle: 'à¸•à¹‰à¸™à¸—à¸¸à¸™à¸‚à¸­à¸‡à¸ªà¸´à¸™à¸„à¹‰à¸²à¸—à¸µà¹ˆà¸‚à¸²à¸¢à¸ˆà¸£à¸´à¸‡à¹ƒà¸™à¸‡à¸§à¸”',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSummaryCard(
                  'à¸à¸³à¹„à¸£à¸‚à¸±à¹‰à¸™à¸•à¹‰à¸™ (Gross Profit)',
                  _grossProfit,
                  Colors.green,
                  Icons.trending_up,
                  subtitle: _totalSales > 0 && _grossProfit.isFinite
                      ? '${(_grossProfit / _totalSales * 100).toStringAsFixed(1)}% Gross Margin'
                      : 'à¸„à¸³à¸™à¸§à¸“ margin à¹„à¸¡à¹ˆà¹„à¸”à¹‰',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSummaryCard(
                  'à¸¢à¸­à¸”à¸‹à¸·à¹‰à¸­à¸ªà¸´à¸™à¸„à¹‰à¸²à¹€à¸‚à¹‰à¸²à¸ªà¸•à¹‡à¸­à¸',
                  _totalPurchases,
                  Colors.indigo,
                  Icons.shopping_bag_outlined,
                  subtitle: 'à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸ªà¸•à¹‡à¸­à¸à¸‡à¸§à¸”à¸™à¸µà¹‰ (à¸•à¸²à¸¡à¸§à¸±à¸™à¸£à¸±à¸šà¸‚à¸­à¸‡ PO)',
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
                  'à¸„à¹ˆà¸²à¹ƒà¸Šà¹‰à¸ˆà¹ˆà¸²à¸¢à¸£à¹‰à¸²à¸™à¸„à¹‰à¸² (Expenses)',
                  _totalExpenses,
                  Colors.red.shade700,
                  Icons.money_off,
                  subtitle: 'à¸„à¹ˆà¸²à¸™à¹‰à¸³, à¸„à¹ˆà¸²à¹„à¸Ÿ, à¸„à¹ˆà¸²à¹à¸£à¸‡, à¸„à¹ˆà¸²à¸”à¸³à¹€à¸™à¸´à¸™à¸‡à¸²à¸™',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildSummaryCard(
                  'à¸£à¸²à¸¢à¸£à¸±à¸šà¸­à¸·à¹ˆà¸™à¹† (Other Income)',
                  _totalIncome,
                  Colors.teal,
                  Icons.add_circle,
                  subtitle: 'à¸£à¸²à¸¢à¸£à¸±à¸šà¸žà¸´à¹€à¸¨à¸©à¸™à¸­à¸à¹€à¸«à¸™à¸·à¸­à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸ªà¸´à¸™à¸„à¹‰à¸²',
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
                              'à¸à¸³à¹„à¸£à¸ªà¸¸à¸—à¸˜à¸´à¸—à¸²à¸‡à¸šà¸±à¸à¸Šà¸µ (Net Profit)',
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
                        'à¸¿${_f(_netProfit)}',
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
                        '(à¸à¸³à¹„à¸£à¸‚à¸±à¹‰à¸™à¸•à¹‰à¸™ + à¸£à¸²à¸¢à¸£à¸±à¸šà¸­à¸·à¹ˆà¸™ âˆ’ à¸„à¹ˆà¸²à¹ƒà¸Šà¹‰à¸ˆà¹ˆà¸²à¸¢)',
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
                              'à¸¡à¸¹à¸¥à¸„à¹ˆà¸²à¸ªà¸•à¹‡à¸­à¸à¸ªà¸´à¸™à¸„à¹‰à¸²à¸›à¸±à¸ˆà¸ˆà¸¸à¸šà¸±à¸™',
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
                        'à¸¿${_f(_inventoryValuation)}',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.purple.shade900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '(à¸ªà¸•à¹‡à¸­à¸à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­ x à¸£à¸²à¸„à¸²à¸—à¸¸à¸™ à¸“ à¸›à¸±à¸ˆà¸ˆà¸¸à¸šà¸±à¸™)',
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
                      'à¹à¸™à¸§à¹‚à¸™à¹‰à¸¡à¸¢à¸­à¸”à¸‚à¸²à¸¢à¹€à¸—à¸µà¸¢à¸šà¸à¸³à¹„à¸£ (${_viewMode == 'MONTHLY' ? 'à¸£à¸²à¸¢à¸§à¸±à¸™' : 'à¸£à¸²à¸¢à¹€à¸”à¸·à¸­à¸™'})',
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
                        const Text('à¸¢à¸­à¸”à¸‚à¸²à¸¢', style: TextStyle(fontSize: 12)),
                        const SizedBox(width: 14),
                        Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                                color: Colors.green,
                                borderRadius: BorderRadius.circular(2))),
                        const SizedBox(width: 6),
                        const Text('à¸à¸³à¹„à¸£à¸‚à¸±à¹‰à¸™à¸•à¹‰à¸™', style: TextStyle(fontSize: 12)),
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
  // ðŸ’° TAB 2: à¸‡à¸šà¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”à¸ˆà¸£à¸´à¸‡ (Cash Flow - à¹€à¸à¸“à¸‘à¹Œà¹€à¸‡à¸´à¸™à¸ªà¸”)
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
                'âš ï¸ à¸¡à¸µà¸šà¸´à¸¥à¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸ªà¸´à¸™à¸„à¹‰à¸² (PO) à¸—à¸µà¹ˆà¸ªà¸–à¸²à¸™à¸° "à¸ˆà¹ˆà¸²à¸¢à¹à¸¥à¹‰à¸§" à¹à¸•à¹ˆà¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¸¡à¸µà¸šà¸±à¸™à¸—à¸¶à¸à¸§à¸±à¸™à¸—à¸µà¹ˆà¸ˆà¹ˆà¸²à¸¢à¸ˆà¸£à¸´à¸‡ à¸ˆà¸¶à¸‡à¸¢à¸±à¸‡à¸¢à¸·à¸™à¸¢à¸±à¸™à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™à¸ˆà¹ˆà¸²à¸¢à¹à¸¥à¸°à¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”à¹„à¸¡à¹ˆà¹„à¸”à¹‰ (à¸à¸£à¸¸à¸“à¸²à¹ƒà¸ªà¹ˆà¸§à¸±à¸™à¸—à¸µà¹ˆà¸ˆà¹ˆà¸²à¸¢à¹ƒà¸™à¸›à¸£à¸°à¸§à¸±à¸•à¸´à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸ªà¸´à¸™à¸„à¹‰à¸²)',
                Colors.orange.shade100,
                Colors.orange.shade900),
          if (_cashError != null)
            _buildAlertBanner(
                'âš ï¸ à¸¢à¸­à¸”à¸£à¸±à¸šà¹€à¸‡à¸´à¸™à¸ˆà¸£à¸´à¸‡à¸¢à¸±à¸‡à¸•à¸£à¸§à¸ˆà¹„à¸¡à¹ˆà¸„à¸£à¸š: $_cashError',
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
                        'à¹€à¸à¸“à¸‘à¹Œà¹€à¸‡à¸´à¸™à¸ªà¸” (Cash Basis) à¸ªà¸³à¸«à¸£à¸±à¸šà¸šà¸£à¸´à¸«à¸²à¸£à¸ªà¸ à¸²à¸žà¸„à¸¥à¹ˆà¸­à¸‡à¹à¸¥à¸°à¹€à¸‡à¸´à¸™à¹ƒà¸™à¸šà¸±à¸à¸Šà¸µà¸˜à¸™à¸²à¸„à¸²à¸£',
                        style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: Colors.teal.shade900),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'â€¢ à¸šà¸±à¸™à¸—à¸¶à¸à¹€à¸‰à¸žà¸²à¸°à¹€à¸‡à¸´à¸™à¸ªà¸”à¸—à¸µà¹ˆà¹„à¸«à¸¥à¹€à¸‚à¹‰à¸²à¹à¸¥à¸°à¹„à¸«à¸¥à¸­à¸­à¸à¸ˆà¸²à¸à¸£à¹‰à¸²à¸™à¸„à¹‰à¸²à¸ˆà¸£à¸´à¸‡ (à¸•à¸£à¸‡à¸à¸±à¸š Bank Statement à¸‚à¸­à¸‡à¸šà¸£à¸´à¸©à¸±à¸—)\n'
                        'â€¢ à¹€à¸‡à¸´à¸™à¸ªà¸”à¸£à¸±à¸šà¸ˆà¸£à¸´à¸‡: à¸‚à¸²à¸¢à¸ªà¸” + à¹€à¸‡à¸´à¸™à¹‚à¸­à¸™ + à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰à¸¡à¸²à¸Šà¸³à¸£à¸°à¸«à¸™à¸µà¹‰ (à¹„à¸¡à¹ˆà¸™à¸±à¸šà¸¢à¸­à¸”à¸‚à¸²à¸¢à¹€à¸Šà¸·à¹ˆà¸­à¸—à¸µà¹ˆà¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¹„à¸”à¹‰à¹€à¸‡à¸´à¸™)\n'
                        'â€¢ à¹€à¸‡à¸´à¸™à¸ªà¸”à¸ˆà¹ˆà¸²à¸¢à¸ˆà¸£à¸´à¸‡: à¹€à¸‡à¸´à¸™à¸—à¸µà¹ˆà¹‚à¸­à¸™à¸Šà¸³à¸£à¸°à¹€à¸ˆà¹‰à¸²à¸«à¸™à¸µà¹‰à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ (à¸•à¸²à¸¡à¸§à¸±à¸™à¸—à¸µà¹ˆà¸ˆà¹ˆà¸²à¸¢à¸ˆà¸£à¸´à¸‡ paidAt) + à¸„à¹ˆà¸²à¹ƒà¸Šà¹‰à¸ˆà¹ˆà¸²à¸¢à¹€à¸‡à¸´à¸™à¸ªà¸”à¸‚à¸­à¸‡à¸£à¹‰à¸²à¸™',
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
                            'à¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”à¸ªà¸¸à¸—à¸˜à¸´ (Net Cash Flow)',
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
                              _cashProfit >= 0 ? 'ðŸŸ¢ à¸ªà¸ à¸²à¸žà¸„à¸¥à¹ˆà¸­à¸‡à¹€à¸›à¹‡à¸™à¸šà¸§à¸' : 'ðŸŸ  à¹€à¸‡à¸´à¸™à¸ªà¸”à¸ˆà¹ˆà¸²à¸¢à¸­à¸­à¸à¸¡à¸²à¸à¸à¸§à¹ˆà¸²à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²',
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
                        _cashProfit.isFinite ? 'à¸¿${_f(_cashProfit)}' : 'à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¸£à¸±à¸šâ€“à¸ˆà¹ˆà¸²à¸¢à¹„à¸¡à¹ˆà¸„à¸£à¸š',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                          color: _cashProfit >= 0 ? Colors.teal.shade900 : Colors.orange.shade900,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'à¸ªà¸¹à¸•à¸£: à¸£à¸§à¸¡à¹€à¸‡à¸´à¸™à¸ªà¸”à¸£à¸±à¸šà¸ˆà¸£à¸´à¸‡ à¸¿${_f(totalInflow)} âˆ’ à¸£à¸§à¸¡à¹€à¸‡à¸´à¸™à¸ªà¸”à¸ˆà¹ˆà¸²à¸¢à¸ˆà¸£à¸´à¸‡ à¸¿${_f(totalOutflow)}',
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
              // Left Column: à¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”à¸£à¸±à¸š (Cash Inflows)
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
                                  'à¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸ˆà¸£à¸´à¸‡ (Inflow)',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.teal),
                                ),
                                Text('à¸£à¸§à¸¡: à¸¿${_f(totalInflow)}',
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
                        title: 'à¹€à¸‡à¸´à¸™à¸ªà¸”à¸£à¸±à¸šà¸ˆà¸²à¸à¸à¸²à¸£à¸‚à¸²à¸¢ & à¹€à¸à¹‡à¸šà¸«à¸™à¸µà¹‰ AR',
                        amount: _cashReceipts,
                        description:
                            'à¹€à¸‡à¸´à¸™à¸ªà¸”à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™ + à¹‚à¸­à¸™ PromptPay + à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰à¸¡à¸²à¸Šà¸³à¸£à¸°à¸«à¸™à¸µà¹‰ (à¹„à¸¡à¹ˆà¸™à¸±à¸šà¸¢à¸­à¸”à¸‚à¸²à¸¢à¹€à¸Šà¸·à¹ˆà¸­à¸—à¸µà¹ˆà¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¹„à¸”à¹‰à¹€à¸‡à¸´à¸™)',
                      ),
                      const SizedBox(height: 14),
                      _buildCashFlowDetailItem(
                        icon: Icons.add_card_outlined,
                        color: Colors.cyan.shade700,
                        title: 'à¸£à¸²à¸¢à¸£à¸±à¸šà¹€à¸‡à¸´à¸™à¸ªà¸”à¸­à¸·à¹ˆà¸™à¹†',
                        amount: _totalIncome,
                        description: 'à¹€à¸‡à¸´à¸™à¸ªà¸”à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸ˆà¸²à¸à¸£à¸²à¸¢à¸à¸²à¸£à¸­à¸·à¹ˆà¸™à¹† à¸™à¸­à¸à¹€à¸«à¸™à¸·à¸­à¸à¸²à¸£à¸‚à¸²à¸¢',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 20),

              // Right Column: à¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”à¸ˆà¹ˆà¸²à¸¢ (Cash Outflows)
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
                                  'à¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”à¸ˆà¹ˆà¸²à¸¢à¸­à¸­à¸à¸ˆà¸£à¸´à¸‡ (Outflow)',
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.red),
                                ),
                                Text('à¸£à¸§à¸¡: à¸¿${_f(totalOutflow)}',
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
                        title: 'à¸ˆà¹ˆà¸²à¸¢à¸Šà¸³à¸£à¸°à¹€à¸ˆà¹‰à¸²à¸«à¸™à¸µà¹‰à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ',
                        amount: _totalPurchasesPaid,
                        description:
                            'à¹‚à¸­à¸™à¹€à¸‡à¸´à¸™à¸ˆà¹ˆà¸²à¸¢à¸„à¹ˆà¸²à¸‚à¸­à¸‡à¸ˆà¸£à¸´à¸‡à¹ƒà¸™à¸‡à¸§à¸”à¸™à¸µà¹‰ (à¸•à¸²à¸¡ paidAt) à¹„à¸¡à¹ˆà¸ˆà¸³à¸à¸±à¸”à¸§à¹ˆà¸²à¸‡à¸§à¸”à¸šà¸´à¸¥à¸ªà¸±à¹ˆà¸‡à¸‚à¸­à¸‡à¸¡à¸²à¸ˆà¸²à¸à¹€à¸”à¸·à¸­à¸™à¹„à¸«à¸™',
                      ),
                      const SizedBox(height: 14),
                      _buildCashFlowDetailItem(
                        icon: Icons.receipt_long_outlined,
                        color: Colors.deepOrange,
                        title: 'à¸„à¹ˆà¸²à¹ƒà¸Šà¹‰à¸ˆà¹ˆà¸²à¸¢à¹€à¸‡à¸´à¸™à¸ªà¸”à¸£à¹‰à¸²à¸™à¸„à¹‰à¸²',
                        amount: _totalExpenses,
                        description: 'à¸„à¹ˆà¸²à¸™à¹‰à¸³à¸¡à¸±à¸™à¸£à¸–à¸‚à¸™à¸ªà¹ˆà¸‡, à¸„à¹ˆà¸²à¹„à¸Ÿ, à¸„à¹ˆà¸²à¹à¸£à¸‡à¸£à¸²à¸¢à¸§à¸±à¸™, à¸„à¹ˆà¸²à¸‚à¸­à¸‡à¹ƒà¸Šà¹‰à¹ƒà¸™à¸£à¹‰à¸²à¸™',
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // CFO Advisor Box (à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„)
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
                        'à¸„à¸³à¹à¸™à¸°à¸™à¸³à¸à¸²à¸£à¸šà¸£à¸´à¸«à¸²à¸£à¹€à¸‡à¸´à¸™à¸ªà¸”à¸ˆà¸²à¸ à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„ (CFO Co-Pilot):',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF1E293B)),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '1. à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸ªà¹€à¸•à¸—à¹€à¸¡à¸™à¸•à¹Œ: à¸¢à¸­à¸”à¹€à¸‡à¸´à¸™à¸ªà¸”à¸£à¸±à¸šà¸ˆà¸£à¸´à¸‡ à¸¿${_f(totalInflow)} à¹à¸¥à¸°à¸ˆà¹ˆà¸²à¸¢à¸ˆà¸£à¸´à¸‡ à¸¿${_f(totalOutflow)} à¸„à¸§à¸£à¸ªà¸­à¸”à¸„à¸¥à¹‰à¸­à¸‡à¸à¸±à¸šà¸£à¸²à¸¢à¸à¸²à¸£à¹€à¸”à¸´à¸™à¸šà¸±à¸à¸Šà¸µà¸˜à¸™à¸²à¸„à¸²à¸£ (Bank Statement) à¸‚à¸­à¸‡à¸šà¸£à¸´à¸©à¸±à¸—\n'
                        '2. à¸à¸²à¸£à¸šà¸±à¸™à¸—à¸¶à¸à¸ˆà¹ˆà¸²à¸¢à¹€à¸‡à¸´à¸™: à¹€à¸¡à¸·à¹ˆà¸­à¹‚à¸­à¸™à¹€à¸‡à¸´à¸™à¸ˆà¹ˆà¸²à¸¢à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ à¹ƒà¸«à¹‰à¸à¸”à¸›à¸¸à¹ˆà¸¡ "à¸ˆà¹ˆà¸²à¸¢à¹à¸¥à¹‰à¸§" à¹ƒà¸™à¸«à¸™à¹‰à¸²à¸›à¸£à¸°à¸§à¸±à¸•à¸´à¸£à¸±à¸šà¹€à¸‚à¹‰à¸²à¸ªà¸´à¸™à¸„à¹‰à¸² à¸žà¸£à¹‰à¸­à¸¡à¸£à¸°à¸šà¸¸à¸§à¸±à¸™à¸—à¸µà¹ˆà¹‚à¸­à¸™à¸ˆà¸£à¸´à¸‡à¸—à¸¸à¸à¸„à¸£à¸±à¹‰à¸‡ à¹€à¸žà¸·à¹ˆà¸­à¹ƒà¸«à¹‰à¸¢à¸­à¸”à¹„à¸«à¸¥à¹€à¸‚à¹‰à¸²à¸à¸£à¸°à¹à¸ªà¹€à¸‡à¸´à¸™à¸ªà¸”à¸•à¸£à¸‡à¹€à¸”à¸·à¸­à¸™\n'
                        '3. à¸—à¸³à¹„à¸¡à¸à¸³à¹„à¸£à¸—à¸²à¸‡à¸šà¸±à¸à¸Šà¸µà¸–à¸¶à¸‡à¹„à¸¡à¹ˆà¹€à¸—à¹ˆà¸²à¸à¸±à¸šà¹€à¸‡à¸´à¸™à¸ªà¸”à¸„à¸‡à¹€à¸«à¸¥à¸·à¸­? à¸£à¹‰à¸²à¸™à¸„à¹‰à¸²à¸­à¸²à¸ˆà¸¡à¸µ "à¸à¸³à¹„à¸£à¸—à¸²à¸‡à¸šà¸±à¸à¸Šà¸µ" à¸ˆà¸²à¸à¸à¸²à¸£à¸‚à¸²à¸¢à¸ªà¸´à¸™à¸„à¹‰à¸² à¹à¸•à¹ˆà¹€à¸‡à¸´à¸™à¸ªà¸”à¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¹€à¸‚à¹‰à¸²à¸à¸£à¸°à¹€à¸›à¹‹à¸²à¹€à¸žà¸£à¸²à¸°à¸¥à¸¹à¸à¸„à¹‰à¸²à¸¢à¸±à¸‡à¸„à¹‰à¸²à¸‡à¸Šà¸³à¸£à¸° (à¸¥à¸¹à¸à¸«à¸™à¸µà¹‰à¸à¸²à¸£à¸„à¹‰à¸²) à¸«à¸£à¸·à¸­à¸£à¹‰à¸²à¸™à¸™à¸³à¹€à¸‡à¸´à¸™à¸ªà¸”à¹„à¸›à¸‹à¸·à¹‰à¸­à¸ªà¸•à¹‡à¸­à¸à¸ªà¸´à¸™à¸„à¹‰à¸²à¸•à¸¸à¸™à¹„à¸§à¹‰à¸¥à¹ˆà¸§à¸‡à¸«à¸™à¹‰à¸²',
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
                'à¸¿${_f(amount)}',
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
    if (_chartData.isEmpty) return const Center(child: Text('à¹„à¸¡à¹ˆà¸¡à¸µà¸‚à¹‰à¸­à¸¡à¸¹à¸¥'));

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
    return value.isFinite ? NumberFormat('#,##0.00').format(value) : 'â€” (à¸‚à¹‰à¸­à¸¡à¸¹à¸¥à¹„à¸¡à¹ˆà¸„à¸£à¸š)';
  }

  // ==========================================
  // ðŸ›¡ï¸ TAB 3: à¸¨à¸¹à¸™à¸¢à¹Œà¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¹€à¸­à¸à¸ªà¸²à¸£à¸ à¸²à¸©à¸µ (Tax Audit Hub)
  // ==========================================
  Widget _buildTaxAuditTab() {
    final paidWithSlip = _paidOrders.where((o) => (o['slipImageUrl']?.toString() ?? '').trim().isNotEmpty).length;
    final paidWithoutSlip = _paidOrders.length - paidWithSlip;
    final totalPaidAmount = _paidOrders.fold(0.0, (s, o) => s + (double.tryParse(o['totalAmount']?.toString() ?? '0') ?? 0.0));

    final periodTitle = _viewMode == 'MONTHLY'
        ? '${DateFormat('MMMM', 'th').format(DateTime(2022, _selectedMonth))} ${_selectedYear + 543}'
        : 'à¸›à¸µ à¸ž.à¸¨. ${_selectedYear + 543}';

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

          // 4. Section: Substitute Receipt Form à¸šà¸.111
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
                      'ðŸ›¡ï¸ à¹€à¸à¸£à¸²à¸°à¸›à¹‰à¸­à¸‡à¸à¸±à¸™à¸ à¸²à¸©à¸µ 3 à¸›à¸£à¸°à¸ªà¸²à¸™ (à¸›à¸£à¸°à¸¡à¸§à¸¥à¸£à¸±à¸©à¸Žà¸²à¸à¸£ à¸¡.65 à¸•à¸£à¸µ (18))',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    SizedBox(width: 8),
                    Chip(
                      label: Text('à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„ CFO Co-Pilot', style: TextStyle(color: Colors.white, fontSize: 10)),
                      backgroundColor: Color(0xFF0284C7),
                      padding: EdgeInsets.zero,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'à¸ªà¸£à¸£à¸žà¸²à¸à¸£à¸¡à¸µà¸­à¸³à¸™à¸²à¸ˆà¸•à¸±à¸”à¸£à¸²à¸¢à¸ˆà¹ˆà¸²à¸¢à¸—à¸µà¹ˆà¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸žà¸´à¸ªà¸¹à¸ˆà¸™à¹Œà¸•à¸±à¸§à¸•à¸™à¸œà¸¹à¹‰à¸£à¸±à¸šà¹€à¸‡à¸´à¸™à¹„à¸”à¹‰à¸—à¸´à¹‰à¸‡à¸—à¸±à¸™à¸—à¸µ à¹à¸¥à¸°à¸›à¸£à¸±à¸šà¸ à¸²à¸©à¸µà¸™à¸´à¸•à¸´à¸šà¸¸à¸„à¸„à¸¥à¸¢à¹‰à¸­à¸™à¸«à¸¥à¸±à¸‡ 20% à¸žà¸£à¹‰à¸­à¸¡à¹€à¸šà¸µà¹‰à¸¢à¸›à¸£à¸±à¸š!\n'
                  'à¸£à¹‰à¸²à¸™ à¸ª.à¸šà¸£à¸´à¸à¸²à¸£ à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡ à¸ˆà¸³à¸à¸±à¸” à¹ƒà¸Šà¹‰à¸Šà¸¸à¸”à¸«à¸¥à¸±à¸à¸à¸²à¸™ 3 à¸›à¸£à¸°à¸ªà¸²à¸™à¸›à¹‰à¸­à¸‡à¸à¸±à¸™ 100%: '
                  '1) à¹ƒà¸šà¸ªà¸³à¸„à¸±à¸à¸£à¸±à¸šà¹€à¸‡à¸´à¸™ / à¹ƒà¸šà¹à¸—à¸™à¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆ à¸šà¸.111  '
                  '2) à¸ªà¸³à¹€à¸™à¸²à¸šà¸±à¸•à¸£ à¸›à¸Šà¸Š. à¹€à¸‹à¹‡à¸™à¸£à¸±à¸šà¸£à¸­à¸‡  '
                  '3) à¸ªà¸¥à¸´à¸›à¹‚à¸­à¸™à¹€à¸‡à¸´à¸™à¸˜à¸™à¸²à¸„à¸²à¸£à¸—à¸µà¹ˆà¸¡à¸µà¸Šà¸·à¹ˆà¸­à¸œà¸¹à¹‰à¸£à¸±à¸šà¸•à¸£à¸‡à¸à¸±à¸™',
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
              'ðŸ”” à¸à¸²à¸£à¹à¸ˆà¹‰à¸‡à¹€à¸•à¸·à¸­à¸™à¸à¸£à¸°à¸—à¸šà¸¢à¸­à¸”à¸ªà¸´à¹‰à¸™à¸›à¸µ: à¸—à¸¸à¸à¸ªà¸´à¹‰à¸™à¸›à¸µ à¸•à¹‰à¸­à¸‡à¸£à¸§à¸šà¸£à¸§à¸¡à¹€à¸Šà¹‡à¸„, à¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆà¸£à¸±à¸šà¹€à¸‡à¸´à¸™, à¹à¸¥à¸°à¸ªà¸¥à¸´à¸›à¹‚à¸­à¸™à¹€à¸‡à¸´à¸™à¸—à¸±à¹‰à¸‡à¸«à¸¡à¸” à¸¡à¸²à¸à¸£à¸°à¸—à¸šà¸¢à¸­à¸” (Bank Reconciliation) à¸à¸±à¸š Bank Statement à¸˜à¸™à¸²à¸„à¸²à¸£ à¹à¸¥à¸°à¸ªà¸¡à¸¸à¸”à¸šà¸±à¸à¸Šà¸µà¸£à¸²à¸¢à¸§à¸±à¸™ à¹€à¸žà¸·à¹ˆà¸­à¹€à¸•à¸£à¸µà¸¢à¸¡à¸›à¸´à¸”à¸‡à¸šà¸ªà¹ˆà¸‡à¸œà¸¹à¹‰à¸ªà¸­à¸šà¸šà¸±à¸à¸Šà¸µ (CPA)',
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
        'name': 'à¸™à¸²à¸¢à¸¨à¸´à¸£à¸´à¸¨à¸±à¸à¸”à¸´à¹Œ à¸¨à¸´à¸£à¸´à¸ªà¸–à¸´à¸•à¸¢à¹Œà¸à¸¸à¸¥',
        'role': 'à¸„à¸¸à¸“à¸žà¹ˆà¸­ (à¹€à¸ˆà¹‰à¸²à¸‚à¸­à¸‡à¸à¸£à¸£à¸¡à¸ªà¸´à¸—à¸˜à¸´à¹Œà¸—à¸µà¹ˆà¸”à¸´à¸™à¹à¸¥à¸°à¹‚à¸à¸”à¸±à¸‡)',
        'idCard': '3-8404-00123-45-6',
        'address': 'à¸•.à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡ à¸­.à¸žà¸¸à¸™à¸žà¸´à¸™ à¸ˆ.à¸ªà¸¸à¸£à¸²à¸©à¸Žà¸£à¹Œà¸˜à¸²à¸™à¸µ',
        'bankName': 'à¸˜à¸™à¸²à¸„à¸²à¸£à¸à¸ªà¸´à¸à¸£à¹„à¸—à¸¢',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'à¸„à¹ˆà¸²à¹€à¸Šà¹ˆà¸²à¸—à¸µà¹ˆà¸”à¸´à¸™à¹à¸¥à¸°à¸­à¸²à¸„à¸²à¸£à¹‚à¸à¸”à¸±à¸‡',
        'grossAmount': 25000.0,
        'whtRate': 0.05,
        'note': 'à¸ªà¸±à¸à¸à¸²à¹€à¸Šà¹ˆà¸²à¹‚à¸à¸”à¸±à¸‡à¹à¸¥à¸°à¸¥à¸²à¸™à¸à¸­à¸‡à¸§à¸±à¸ªà¸”à¸¸ à¸›à¸£à¸°à¸ˆà¸³à¹€à¸”à¸·à¸­à¸™',
      },
      {
        'id': 'father_advisor',
        'name': 'à¸™à¸²à¸¢à¸¨à¸´à¸£à¸´à¸¨à¸±à¸à¸”à¸´à¹Œ à¸¨à¸´à¸£à¸´à¸ªà¸–à¸´à¸•à¸¢à¹Œà¸à¸¸à¸¥',
        'role': 'à¸„à¸¸à¸“à¸žà¹ˆà¸­ (à¸—à¸µà¹ˆà¸›à¸£à¸¶à¸à¸©à¸²à¸­à¸²à¸§à¸¸à¹‚à¸ª à¸­à¸²à¸¢à¸¸ 65+ à¸›à¸µ)',
        'idCard': '3-8404-00123-45-6',
        'address': 'à¸•.à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡ à¸­.à¸žà¸¸à¸™à¸žà¸´à¸™ à¸ˆ.à¸ªà¸¸à¸£à¸²à¸©à¸Žà¸£à¹Œà¸˜à¸²à¸™à¸µ',
        'bankName': 'à¸˜à¸™à¸²à¸„à¸²à¸£à¸à¸ªà¸´à¸à¸£à¹„à¸—à¸¢',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'à¸„à¹ˆà¸²à¸—à¸µà¹ˆà¸›à¸£à¸¶à¸à¸©à¸²à¸à¸²à¸£à¸šà¸£à¸´à¸«à¸²à¸£à¸ˆà¸±à¸”à¸à¸²à¸£à¸—à¸±à¹ˆà¸§à¹„à¸›',
        'grossAmount': 20000.0,
        'whtRate': 0.0,
        'note': 'à¸—à¸µà¹ˆà¸›à¸£à¸¶à¸à¸©à¸²à¸à¸²à¸£à¸šà¸£à¸´à¸«à¸²à¸£à¸ˆà¸±à¸”à¸à¸²à¸£ à¸›à¸£à¸°à¸ˆà¸³à¹€à¸”à¸·à¸­à¸™ (à¸¢à¸à¹€à¸§à¹‰à¸™à¸ à¸²à¸©à¸µà¸œà¸¹à¹‰à¸ªà¸¹à¸‡à¸­à¸²à¸¢à¸¸ 65+)',
      },
      {
        'id': 'mother_advisor',
        'name': 'à¸™à¸²à¸‡à¸à¸´à¹ˆà¸‡à¸à¸²à¸à¸ˆà¸™à¹Œ à¸¨à¸´à¸£à¸´à¸ªà¸–à¸´à¸•à¸¢à¹Œà¸à¸¸à¸¥',
        'role': 'à¸„à¸¸à¸“à¹à¸¡à¹ˆ (à¸—à¸µà¹ˆà¸›à¸£à¸¶à¸à¸©à¸²à¸à¹ˆà¸²à¸¢à¸à¸²à¸£à¹€à¸‡à¸´à¸™à¹à¸¥à¸°à¸à¸²à¸£à¸„à¹‰à¸²)',
        'idCard': '3-8404-00234-56-7',
        'address': 'à¸•.à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡ à¸­.à¸žà¸¸à¸™à¸žà¸´à¸™ à¸ˆ.à¸ªà¸¸à¸£à¸²à¸©à¸Žà¸£à¹Œà¸˜à¸²à¸™à¸µ',
        'bankName': 'à¸˜à¸™à¸²à¸„à¸²à¸£à¹„à¸—à¸¢à¸žà¸²à¸“à¸´à¸Šà¸¢à¹Œ',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'à¸„à¹ˆà¸²à¸—à¸µà¹ˆà¸›à¸£à¸¶à¸à¸©à¸²à¸à¹ˆà¸²à¸¢à¸à¸²à¸£à¹€à¸‡à¸´à¸™à¹à¸¥à¸°à¸à¸²à¸£à¸„à¹‰à¸²',
        'grossAmount': 25000.0,
        'whtRate': 0.0,
        'note': 'à¸—à¸µà¹ˆà¸›à¸£à¸¶à¸à¸©à¸²à¸à¸²à¸£à¹€à¸‡à¸´à¸™à¹à¸¥à¸°à¸ˆà¸±à¸”à¸‹à¸·à¹‰à¸­ à¸›à¸£à¸°à¸ˆà¸³à¹€à¸”à¸·à¸­à¸™',
      },
      {
        'id': 'miti_fleet',
        'name': 'à¸™à¸²à¸¢à¸¡à¸´à¸•à¸´ à¸¨à¸´à¸£à¸´à¸ªà¸–à¸´à¸•à¸¢à¹Œà¸à¸¸à¸¥',
        'role': 'à¸žà¸µà¹ˆà¸•à¸´ (à¹€à¸ˆà¹‰à¸²à¸‚à¸­à¸‡à¸à¸£à¸£à¸¡à¸ªà¸´à¸—à¸˜à¸´à¹Œà¸£à¸–à¸‚à¸™à¸ªà¹ˆà¸‡)',
        'idCard': '1-8499-00345-67-8',
        'address': 'à¸•.à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡ à¸­.à¸žà¸¸à¸™à¸žà¸´à¸™ à¸ˆ.à¸ªà¸¸à¸£à¸²à¸©à¸Žà¸£à¹Œà¸˜à¸²à¸™à¸µ',
        'bankName': 'à¸˜à¸™à¸²à¸„à¸²à¸£à¸à¸£à¸¸à¸‡à¹€à¸—à¸ž',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'à¸„à¹ˆà¸²à¹€à¸Šà¹ˆà¸²à¸£à¸–à¸‚à¸™à¸ªà¹ˆà¸‡ 4 à¸„à¸±à¸™ (à¸”à¸±à¹‰à¸¡à¹ƒà¸«à¸à¹ˆ, à¹€à¸„à¸£à¸™, à¸”à¸±à¹‰à¸¡à¹€à¸¥à¹‡à¸, à¸›à¸´à¸„à¸­à¸±à¸ž)',
        'grossAmount': 29500.0,
        'whtRate': 0.05,
        'note': 'à¸„à¹ˆà¸²à¹€à¸Šà¹ˆà¸²à¸£à¸–à¸¢à¸™à¸•à¹Œà¹à¸¥à¸°à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸ˆà¸±à¸à¸£à¸‚à¸™à¸ªà¹ˆà¸‡ à¸›à¸£à¸°à¸ˆà¸³à¹€à¸”à¸·à¸­à¸™',
      },
      {
        'id': 'sister_fleet_procure',
        'name': 'à¸™.à¸ª.à¸¨à¸¨à¸´à¸ à¸² à¸¨à¸´à¸£à¸´à¸ªà¸–à¸´à¸•à¸¢à¹Œà¸à¸¸à¸¥',
        'role': 'à¸™à¹‰à¸­à¸‡à¸ªà¸²à¸§ / à¸„à¸¸à¸“à¸à¸´à¹Šà¸ (à¹€à¸Šà¹ˆà¸²à¹‚à¸Ÿà¸¥à¹Œà¸„à¸¥à¸´à¸Ÿà¸—à¹Œ & à¸ˆà¸±à¸”à¸‹à¸·à¹‰à¸­)',
        'idCard': '1-8499-00456-78-9',
        'address': 'à¸•.à¸—à¹ˆà¸²à¸‚à¹‰à¸²à¸¡ à¸­.à¸žà¸¸à¸™à¸žà¸´à¸™ à¸ˆ.à¸ªà¸¸à¸£à¸²à¸©à¸Žà¸£à¹Œà¸˜à¸²à¸™à¸µ',
        'bankName': 'à¸˜à¸™à¸²à¸„à¸²à¸£à¸à¸ªà¸´à¸à¸£à¹„à¸—à¸¢',
        'bankAccountNo': 'XXX-X-XXXXX-X',
        'type': 'à¸„à¹ˆà¸²à¹€à¸Šà¹ˆà¸²à¹‚à¸Ÿà¸¥à¹Œà¸„à¸¥à¸´à¸Ÿà¸—à¹Œ (15k WHT 5%) + à¸„à¹ˆà¸²à¸—à¸µà¹ˆà¸›à¸£à¸¶à¸à¸©à¸²à¸ˆà¸±à¸”à¸‹à¸·à¹‰à¸­ (20k WHT 3%)',
        'items': [
          PaymentVoucherItem(description: 'à¸„à¹ˆà¸²à¹€à¸Šà¹ˆà¸²à¸£à¸–à¹‚à¸Ÿà¸¥à¹Œà¸„à¸¥à¸´à¸Ÿà¸—à¹Œà¸¢à¸à¸ªà¸´à¸™à¸„à¹‰à¸²', amount: 15000.0, whtRate: 0.05),
          PaymentVoucherItem(description: 'à¸„à¹ˆà¸²à¸—à¸µà¹ˆà¸›à¸£à¸¶à¸à¸©à¸²à¹à¸¥à¸°à¸›à¸£à¸°à¸ªà¸²à¸™à¸‡à¸²à¸™à¸ˆà¸±à¸”à¸‹à¸·à¹‰à¸­', amount: 20000.0, whtRate: 0.03),
        ],
        'grossAmount': 35000.0,
        'whtRate': 0.03857,
        'note': 'à¸„à¹ˆà¸²à¹€à¸Šà¹ˆà¸²à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡à¸ˆà¸±à¸à¸£à¹à¸¥à¸°à¸šà¸£à¸´à¸à¸²à¸£à¸›à¸£à¸°à¸ªà¸²à¸™à¸‡à¸²à¸™à¸ˆà¸±à¸”à¸‹à¸·à¹‰à¸­ à¸›à¸£à¸°à¸ˆà¸³à¹€à¸”à¸·à¸­à¸™',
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
                          'à¸Šà¸¸à¸”à¹€à¸­à¸à¸ªà¸²à¸£à¸”à¸¶à¸‡à¹€à¸‡à¸´à¸™à¹€à¸‚à¹‰à¸²à¸„à¸£à¸­à¸šà¸„à¸£à¸±à¸§ 5 à¸—à¹ˆà¸²à¸™ (Family Tax Pack)',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'à¸£à¸­à¸š: $periodTitle | à¸¢à¸­à¸”à¹€à¸šà¸´à¸à¸ˆà¹ˆà¸²à¸¢à¸£à¸§à¸¡: ${_f(totalMonthly)} à¸šà¸²à¸—/à¹€à¸”à¸·à¸­à¸™ (à¸›à¸¥à¸­à¸”à¸ à¸²à¸©à¸µà¸šà¸¸à¸„à¸„à¸¥ 100%)',
                      style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.print, size: 18),
                  label: const Text('ðŸ–¨ï¸ à¸žà¸´à¸¡à¸žà¹Œà¸Šà¸¸à¸”à¹€à¸­à¸à¸ªà¸²à¸£à¸„à¸£à¸­à¸šà¸„à¸£à¸±à¸§à¸—à¸±à¹‰à¸‡à¸«à¸¡à¸” (5 à¸—à¹ˆà¸²à¸™)'),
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
                          Text('à¸¢à¸­à¸”à¹€à¸šà¸´à¸: ${_f(gross)} à¸š.', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          Text(
                            whtAmount > 0 ? 'à¸«à¸±à¸ à¸“ à¸—à¸µà¹ˆà¸ˆà¹ˆà¸²à¸¢: -${_f(whtAmount)} à¸š.' : 'à¸«à¸±à¸ à¸“ à¸—à¸µà¹ˆà¸ˆà¹ˆà¸²à¸¢: 0.00 à¸š. (à¸¢à¸à¹€à¸§à¹‰à¸™)',
                            style: TextStyle(color: whtAmount > 0 ? Colors.red.shade700 : Colors.green.shade700, fontSize: 11),
                          ),
                          Text('à¸¢à¸­à¸”à¸ˆà¹ˆà¸²à¸¢à¸ªà¸¸à¸—à¸˜à¸´: ${_f(net)} à¸š.', style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo, fontSize: 12.5)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.print_outlined, size: 16),
                      label: const Text('à¸žà¸´à¸¡à¸žà¹Œà¹ƒà¸šà¸ªà¸³à¸„à¸±à¸à¸£à¸±à¸šà¹€à¸‡à¸´à¸™', style: TextStyle(fontSize: 12)),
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
        name: 'à¹ƒà¸šà¸ªà¸³à¸„à¸±à¸à¸£à¸±à¸šà¹€à¸‡à¸´à¸™_${person['name']}.pdf',
        onLayout: (_) => pdfBytes,
      );
    } catch (e) {
      if (mounted) {
        AlertService.show(context: context, message: 'à¸žà¸´à¸¡à¸žà¹Œà¹€à¸­à¸à¸ªà¸²à¸£à¹„à¸¡à¹ˆà¸ªà¸³à¹€à¸£à¹‡à¸ˆ: $e', type: 'error');
      }
    }
  }

  Future<void> _printMasterFamilyPack(List<Map<String, dynamic>> packages) async {
    for (var p in packages) {
      await _printSingleFamilyVoucher(p);
    }
  }

  // ----------------------------------------------------
  // Substitute Receipt Form (à¹à¸šà¸š à¸šà¸.111)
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
                    'à¹ƒà¸šà¸£à¸±à¸šà¸£à¸­à¸‡à¹à¸—à¸™à¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆà¸£à¸±à¸šà¹€à¸‡à¸´à¸™ (à¹à¸šà¸š à¸šà¸.111)',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'à¹ƒà¸Šà¹‰à¸ªà¸³à¸«à¸£à¸±à¸šà¸£à¸²à¸¢à¸ˆà¹ˆà¸²à¸¢à¹€à¸šà¹‡à¸”à¹€à¸•à¸¥à¹‡à¸”à¸«à¸™à¹‰à¸²à¸£à¹‰à¸²à¸™/à¸„à¹ˆà¸²à¹à¸£à¸‡à¸£à¸²à¸¢à¸§à¸±à¸™ à¸—à¸µà¹ˆà¸£à¹‰à¸²à¸™à¸„à¹‰à¸²à¸«à¸£à¸·à¸­à¸œà¸¹à¹‰à¸£à¸±à¸šà¸ˆà¹‰à¸²à¸‡à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸­à¸­à¸à¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆà¸£à¸±à¸šà¹€à¸‡à¸´à¸™à¹„à¸”à¹‰',
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                  ),
                ],
              ),
            ),
            ElevatedButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: const Text('âž• à¸ªà¸£à¹‰à¸²à¸‡à¹à¸¥à¸°à¸žà¸´à¸¡à¸žà¹Œà¹ƒà¸šà¹à¸—à¸™à¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆ (à¸šà¸.111)'),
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
    final claimantController = TextEditingController(text: 'à¸™à¸²à¸¢à¸¡à¸´à¸•à¸´ à¸¨à¸´à¸£à¸´à¸ªà¸–à¸´à¸•à¸¢à¹Œà¸à¸¸à¸¥');
    final positionController = TextEditingController(text: 'à¸à¸£à¸£à¸¡à¸à¸²à¸£à¸œà¸¹à¹‰à¸ˆà¸±à¸”à¸à¸²à¸£');
    DateTime receiptDate = DateTime(_selectedYear, _selectedMonth, DateTime.now().day);

    List<Map<String, dynamic>> items = [
      {
        'desc': TextEditingController(text: 'à¸„à¹ˆà¸²à¸ˆà¹‰à¸²à¸‡à¸‚à¸™à¸–à¹ˆà¸²à¸¢à¸§à¸±à¸ªà¸”à¸¸à¸¥à¸‡à¸‚à¸­à¸‡à¸Šà¸±à¹ˆà¸§à¸„à¸£à¸²à¸§'),
        'amount': TextEditingController(text: '500.00'),
        'reason': TextEditingController(text: 'à¸œà¸¹à¹‰à¸£à¸±à¸šà¸ˆà¹‰à¸²à¸‡à¸—à¸±à¹ˆà¸§à¹„à¸›à¹„à¸¡à¹ˆà¸¡à¸µà¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆà¸£à¸±à¸šà¹€à¸‡à¸´à¸™'),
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
                Text('à¸ªà¸£à¹‰à¸²à¸‡à¹ƒà¸šà¸£à¸±à¸šà¸£à¸­à¸‡à¹à¸—à¸™à¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆà¸£à¸±à¸šà¹€à¸‡à¸´à¸™ (à¹à¸šà¸š à¸šà¸.111)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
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
                            decoration: const InputDecoration(labelText: 'à¸Šà¸·à¹ˆà¸­à¸œà¸¹à¹‰à¹€à¸šà¸´à¸à¸ˆà¹ˆà¸²à¸¢ / à¸œà¸¹à¹‰à¸£à¸±à¸šà¸£à¸­à¸‡', border: OutlineInputBorder()),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: positionController,
                            decoration: const InputDecoration(labelText: 'à¸•à¸³à¹à¸«à¸™à¹ˆà¸‡', border: OutlineInputBorder()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('à¸£à¸²à¸¢à¸à¸²à¸£à¸£à¸²à¸¢à¸ˆà¹ˆà¸²à¸¢à¸—à¸µà¹ˆà¹„à¸¡à¹ˆà¸¡à¸µà¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆ:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        TextButton.icon(
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('à¹€à¸žà¸´à¹ˆà¸¡à¹à¸–à¸§'),
                          onPressed: () {
                            setDlgState(() {
                              items.add({
                                'desc': TextEditingController(),
                                'amount': TextEditingController(text: '0.00'),
                                'reason': TextEditingController(text: 'à¸£à¹‰à¸²à¸™à¸„à¹‰à¸²à¹„à¸¡à¹ˆà¸¡à¸µà¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆà¸£à¸±à¸šà¹€à¸‡à¸´à¸™'),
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
                                decoration: InputDecoration(labelText: 'à¸£à¸²à¸¢à¸à¸²à¸£à¸—à¸µà¹ˆ ${i + 1}', border: const OutlineInputBorder(), isDense: true),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: item['amount'],
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(labelText: 'à¸ˆà¸³à¸™à¸§à¸™à¹€à¸‡à¸´à¸™ (à¸šà¸²à¸—)', border: OutlineInputBorder(), isDense: true),
                                onChanged: (_) => setDlgState(() {}),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: item['reason'],
                                decoration: const InputDecoration(labelText: 'à¹€à¸«à¸•à¸¸à¸œà¸¥à¸—à¸µà¹ˆà¹„à¸¡à¹ˆà¸¡à¸µà¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆ', border: OutlineInputBorder(), isDense: true),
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
                          const Text('à¸£à¸§à¸¡à¹€à¸‡à¸´à¸™à¸—à¸±à¹‰à¸‡à¸ªà¸´à¹‰à¸™:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                          Text('${_f(total)} à¸šà¸²à¸—', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.indigo)),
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
                child: const Text('à¸¢à¸à¹€à¸¥à¸´à¸'),
              ),
              ElevatedButton.icon(
                icon: const Icon(Icons.print, size: 16),
                label: const Text('à¸žà¸´à¸¡à¸žà¹Œà¹€à¸­à¸à¸ªà¸²à¸£ (A4)'),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.amber.shade800, foregroundColor: Colors.white),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final receiptItems = items.map((itm) {
                    final desc = (itm['desc'] as TextEditingController).text.trim();
                    final amt = double.tryParse((itm['amount'] as TextEditingController).text) ?? 0.0;
                    final rsn = (itm['reason'] as TextEditingController).text.trim();
                    return SubstituteReceiptItem(
                      date: receiptDate,
                      description: desc.isNotEmpty ? desc : 'à¸„à¹ˆà¸²à¹ƒà¸Šà¹‰à¸ˆà¹ˆà¸²à¸¢à¸”à¸³à¹€à¸™à¸´à¸™à¸‡à¸²à¸™',
                      amount: amt,
                      reasonNoReceipt: rsn.isNotEmpty ? rsn : 'à¸£à¹‰à¸²à¸™à¸„à¹‰à¸²à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¸­à¸­à¸à¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆà¹„à¸”à¹‰',
                    );
                  }).toList();

                  final docNo = 'à¸šà¸111-$_selectedYear${_selectedMonth.toString().padLeft(2, '0')}-${DateTime.now().millisecondsSinceEpoch % 10000}';

                  final pdfBytes = await SubstituteReceiptPdfGenerator().generate(
                    documentNo: docNo,
                    date: receiptDate,
                    claimantName: claimantController.text.trim(),
                    claimantPosition: positionController.text.trim(),
                    items: receiptItems,
                  );

                  await Printing.layoutPdf(
                    name: 'à¹ƒà¸šà¹à¸—à¸™à¹ƒà¸šà¹€à¸ªà¸£à¹‡à¸ˆ_à¸šà¸111_$docNo.pdf',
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
                  'à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸ªà¸¥à¸´à¸›à¸à¸²à¸£à¸ˆà¹ˆà¸²à¸¢à¹€à¸‡à¸´à¸™à¸„à¹ˆà¸²à¸ªà¸´à¸™à¸„à¹‰à¸² (PO Payment Slip Audit)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const Spacer(),
                Text(
                  'à¸šà¸´à¸¥à¸ˆà¹ˆà¸²à¸¢à¹à¸¥à¹‰à¸§ ${_paidOrders.length} à¸šà¸´à¸¥ | à¸£à¸§à¸¡ ${_f(totalPaidAmount)} à¸šà¸²à¸—',
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _buildSummaryCard(
                    'à¸ªà¸¥à¸´à¸›à¸„à¸£à¸šà¸–à¹‰à¸§à¸™ (à¸žà¸£à¹‰à¸­à¸¡à¸ªà¹ˆà¸‡à¸ à¸²à¸©à¸µ)',
                    paidWithSlip.toDouble(),
                    Colors.green,
                    Icons.check_circle_outline,
                    subtitle: 'à¹à¸™à¸šà¸ªà¸¥à¸´à¸›à¹‚à¸­à¸™à¹€à¸‡à¸´à¸™à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢',
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildSummaryCard(
                    'à¸‚à¸²à¸”à¸ªà¸¥à¸´à¸› (à¸•à¹‰à¸­à¸‡à¸•à¸´à¸”à¸•à¸²à¸¡)',
                    paidWithoutSlip.toDouble(),
                    paidWithoutSlip > 0 ? Colors.orange.shade800 : Colors.grey,
                    Icons.warning_amber_rounded,
                    subtitle: paidWithoutSlip > 0 ? 'âš ï¸ à¹€à¸ªà¸µà¹ˆà¸¢à¸‡à¸ªà¸£à¸£à¸žà¸²à¸à¸£à¸•à¸±à¸”à¹€à¸›à¹‡à¸™à¸£à¸²à¸¢à¸ˆà¹ˆà¸²à¸¢à¸•à¹‰à¸­à¸‡à¸«à¹‰à¸²à¸¡' : 'à¹„à¸¡à¹ˆà¸¡à¸µà¸šà¸´à¸¥à¸•à¸à¸«à¸¥à¹ˆà¸™',
                  ),
                ),
              ],
            ),
            const Divider(height: 28),
            if (_paidOrders.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24.0),
                  child: Text('à¹„à¸¡à¹ˆà¸¡à¸µà¸šà¸´à¸¥à¸ªà¸±à¹ˆà¸‡à¸‹à¸·à¹‰à¸­à¸—à¸µà¹ˆà¸šà¸±à¸™à¸—à¸¶à¸à¸ˆà¹ˆà¸²à¸¢à¹€à¸‡à¸´à¸™à¹ƒà¸™à¸£à¸­à¸šà¸—à¸µà¹ˆà¹€à¸¥à¸·à¸­à¸'),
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
                  final supplier = po['supplierName']?.toString() ?? 'à¹„à¸¡à¹ˆà¸£à¸°à¸šà¸¸à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ';
                  final amount = double.tryParse(po['totalAmount']?.toString() ?? '0') ?? 0.0;
                  final paidAt = po['paidAt'] != null ? DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(po['paidAt'].toString())) : '-';
                  final slipUrl = po['slipImageUrl']?.toString();
                  final hasSlip = slipUrl != null && slipUrl.trim().isNotEmpty;
                  final payMethod = po['paymentMethod']?.toString() ?? 'à¹‚à¸­à¸™à¹€à¸‡à¸´à¸™';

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
                              Text('à¸ˆà¹ˆà¸²à¸¢à¹€à¸¡à¸·à¹ˆà¸­: $paidAt', style: TextStyle(color: Colors.grey.shade600, fontSize: 11)),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(supplier, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                              Text('à¸Šà¹ˆà¸­à¸‡à¸—à¸²à¸‡: $payMethod', style: TextStyle(color: Colors.blueGrey.shade700, fontSize: 11)),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            '${_f(amount)} à¸š.',
                            textAlign: TextAlign.end,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.blueAccent),
                          ),
                        ),
                        const SizedBox(width: 16),
                        if (hasSlip) ...[
                          OutlinedButton.icon(
                            icon: const Icon(Icons.receipt_outlined, size: 16, color: Colors.green),
                            label: const Text('à¸”à¸¹à¸ªà¸¥à¸´à¸›', style: TextStyle(color: Colors.green, fontSize: 12)),
                            onPressed: () => _showSlipPreviewDialog(slipUrl, docNo),
                          ),
                          const SizedBox(width: 8),
                        ],
                        ElevatedButton.icon(
                          icon: Icon(hasSlip ? Icons.edit_outlined : Icons.attach_file, size: 16),
                          label: Text(hasSlip ? 'à¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™' : 'à¹à¸™à¸šà¸ªà¸¥à¸´à¸›', style: const TextStyle(fontSize: 12)),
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
            Text('à¸ªà¸¥à¸´à¸›à¹‚à¸­à¸™à¹€à¸‡à¸´à¸™: $docNo', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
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
                Image.network(slipUrl, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Text('à¹„à¸¡à¹ˆà¸ªà¸²à¸¡à¸²à¸£à¸–à¹‚à¸«à¸¥à¸”à¸£à¸¹à¸›à¸ à¸²à¸žà¹„à¸”à¹‰'))
              else
                Text('à¸žà¸²à¸˜à¹„à¸Ÿà¸¥à¹Œà¸ªà¸¥à¸´à¸›: $slipUrl', style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('à¸›à¸´à¸”')),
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
                Text('à¹à¸™à¸šà¸ªà¸¥à¸´à¸›à¹‚à¸­à¸™à¹€à¸‡à¸´à¸™: $docNo', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('à¸‹à¸±à¸žà¸žà¸¥à¸²à¸¢à¹€à¸­à¸­à¸£à¹Œ: ${po['supplierName']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  Text('à¸¢à¸­à¸”à¸Šà¸³à¸£à¸°: ${_f(double.tryParse(po['totalAmount']?.toString() ?? '0') ?? 0.0)} à¸šà¸²à¸—'),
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
                    Text('à¹„à¸Ÿà¸¥à¹Œà¸—à¸µà¹ˆà¹€à¸¥à¸·à¸­à¸: $pickedName', style: const TextStyle(fontSize: 12, color: Colors.teal)),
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
                          const Text('à¸à¸”à¸›à¸¸à¹ˆà¸¡à¸”à¹‰à¸²à¸™à¸¥à¹ˆà¸²à¸‡ à¸«à¸£à¸·à¸­à¸à¸” Ctrl+V à¹€à¸žà¸·à¹ˆà¸­à¸§à¸²à¸‡à¸£à¸¹à¸›à¸ªà¸¥à¸´à¸›', style: TextStyle(color: Colors.black54, fontSize: 12)),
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
                          label: const Text('à¸§à¸²à¸‡à¸£à¸¹à¸› [Ctrl+V]', style: TextStyle(fontSize: 12)),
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
                          label: const Text('à¹€à¸¥à¸·à¸­à¸à¹„à¸Ÿà¸¥à¹Œà¸ªà¸¥à¸´à¸›', style: TextStyle(fontSize: 12)),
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
              TextButton(onPressed: () => Navigator.pop(ctx, null), child: const Text('à¸¢à¸à¹€à¸¥à¸´à¸')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.teal, foregroundColor: Colors.white),
                onPressed: pickedBytes != null ? () => Navigator.pop(ctx, pickedBytes) : null,
                child: const Text('à¸­à¸±à¸›à¹‚à¸«à¸¥à¸”à¹à¸¥à¸°à¸šà¸±à¸™à¸—à¸¶à¸'),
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
        AlertService.show(context: context, message: 'âœ… à¹à¸™à¸šà¸ªà¸¥à¸´à¸›à¹€à¸£à¸µà¸¢à¸šà¸£à¹‰à¸­à¸¢', type: 'success');
        _loadData();
      }
    }
  }

}
