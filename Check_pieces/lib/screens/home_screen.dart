import 'package:flutter/material.dart';
import '../models/product.dart';
import '../models/price_record.dart';
import '../services/database_helper.dart';
import '../services/price_calculator.dart';
import '../theme/app_theme.dart';
import 'add_price_screen.dart';
import 'price_history_screen.dart';
import 'cart_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentTabIndex = 0;

  // Search & Product State
  List<Product> _allProducts = [];
  Product? _selectedProduct;
  List<PriceRecord> _productRecords = [];
  PriceRecommendation? _recommendation;
  bool _isLoading = true;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final products = await DatabaseHelper.instance.getAllProducts();
    setState(() {
      _allProducts = products;
      _isLoading = false;
    });

    // ถ้ามีสินค้าเริ่มต้นและยังไม่ได้เลือก ให้เลือกตัวแรกไว้เป็นตัวอย่าง
    if (_allProducts.isNotEmpty && _selectedProduct == null) {
      _selectProduct(_allProducts.first);
    }
  }

  Future<void> _selectProduct(Product product) async {
    final records = await DatabaseHelper.instance.getPriceRecordsForProduct(product.id);
    final rec = PriceCalculator.analyzeProductDeals(records);

    setState(() {
      _selectedProduct = product;
      _searchController.text = product.name;
      _productRecords = records;
      _recommendation = rec;
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedProduct = null;
      _searchController.clear();
      _productRecords = [];
      _recommendation = null;
    });
  }

  Future<void> _openAddPriceScreen({Product? product}) async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddPriceScreen(initialProduct: product),
      ),
    );

    if (result == true) {
      await _loadInitialData();
      if (_selectedProduct != null) {
        _selectProduct(_selectedProduct!);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentTabIndex,
        children: [
          _buildSearchFirstView(),
          const CartScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentTabIndex,
        onDestinationSelected: (index) {
          setState(() => _currentTabIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.search_rounded),
            selectedIcon: Icon(Icons.search_rounded, color: AppTheme.primaryColor),
            label: 'ค้นหา/เช็คราคา',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            selectedIcon: Icon(Icons.shopping_basket, color: AppTheme.primaryColor),
            label: 'ตะกร้าช่วยคำนวณ',
          ),
        ],
      ),
      floatingActionButton: _currentTabIndex == 0
          ? FloatingActionButton.extended(
              onPressed: () => _openAddPriceScreen(),
              backgroundColor: AppTheme.primaryColor,
              icon: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
              label: const Text('จดราคา', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
            )
          : null,
    );
  }

  Widget _buildSearchFirstView() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return SafeArea(
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const SizedBox(height: 10),
              // หัวเรื่องแอปมินิมอล
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryColor.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.savings_rounded, color: AppTheme.primaryColor, size: 24),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'ช่วยกันเช็คราคา',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.black87),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'ค้นหารายการ แล้วดูว่าซื้อที่ไหนคุ้มสุด',
                style: TextStyle(fontSize: 13, color: Colors.black45),
              ),
              const SizedBox(height: 24),

              // ช่องค้นหาแบบ Dropdown Autocomplete
              Autocomplete<Product>(
                displayStringForOption: (Product p) => p.name,
                optionsBuilder: (TextEditingValue textEditingValue) {
                  if (textEditingValue.text.isEmpty) {
                    return _allProducts;
                  }
                  return _allProducts.where((Product p) {
                    return p.name.toLowerCase().contains(textEditingValue.text.toLowerCase()) ||
                           (p.barcode != null && p.barcode!.contains(textEditingValue.text));
                  });
                },
                onSelected: (Product p) {
                  _selectProduct(p);
                  FocusScope.of(context).unfocus();
                },
                fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
                  // เชื่อม controller ให้แสดงผลชื่อสินค้าที่ถูกเลือก
                  if (_selectedProduct != null && controller.text.isEmpty) {
                    controller.text = _selectedProduct!.name;
                  }
                  return TextField(
                    controller: controller,
                    focusNode: focusNode,
                    decoration: InputDecoration(
                      hintText: 'แตะเพื่อเลือกสินค้า หรือพิมพ์ค้นหา...',
                      prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.primaryColor, size: 24),
                      suffixIcon: controller.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.cancel, color: Colors.black38, size: 20),
                              onPressed: () {
                                controller.clear();
                                _clearSelection();
                              },
                            )
                          : const Icon(Icons.arrow_drop_down, color: Colors.black38),
                    ),
                  );
                },
                optionsViewBuilder: (context, onSelected, options) {
                  return Align(
                    alignment: Alignment.topLeft,
                    child: Material(
                      elevation: 4.0,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        width: MediaQuery.of(context).size.width - 40,
                        constraints: const BoxConstraints(maxHeight: 250),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          shrinkWrap: true,
                          itemCount: options.length,
                          separatorBuilder: (context, index) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final product = options.elementAt(index);
                            final unitText = product.unitType ?? '';
                            return ListTile(
                              leading: const Icon(Icons.shopping_bag_outlined, color: AppTheme.primaryColor),
                              title: Text(product.name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                              subtitle: product.unitSize != null
                                  ? Text('${product.unitSize!.toStringAsFixed(0)} $unitText', style: const TextStyle(fontSize: 12))
                                  : null,
                              onTap: () => onSelected(product),
                            );
                          },
                        ),
                      ),
                    ),
                  );
                },
              ),

              const SizedBox(height: 28),

              // การ์ดคำแนะนำ (แสดงเด่นชัดเมื่อเลือกสินค้า)
              if (_selectedProduct != null && _recommendation != null) ...[
                _buildRecommendationCard(),
              ] else ...[
                // หน้าว่างๆ คลีนๆ เมื่อยังไม่ได้เลือกสินค้า
                _buildEmptyState(),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecommendationCard() {
    final best = _recommendation!.bestSingleDeal;

    return Column(
      children: [
        Card(
          elevation: 2.0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.green.shade300, width: 1.5),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // หัวการ์ด
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.green.shade100,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.workspace_premium, color: Colors.green, size: 16),
                          SizedBox(width: 4),
                          Text('คุ้มที่สุด', style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12)),
                        ],
                      ),
                    ),
                    if (best != null)
                      Text(
                        best.timeAgoText,
                        style: const TextStyle(color: Colors.black45, fontSize: 12),
                      ),
                  ],
                ),
                const SizedBox(height: 14),

                // สรุปชื่อร้านและราคา
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        _selectedProduct!.name,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (_productRecords.isNotEmpty)
                      Text(
                        '(${_productRecords.length} ห้าง)',
                        style: const TextStyle(fontSize: 12, color: Colors.black45),
                      ),
                  ],
                ),
                const SizedBox(height: 8),

                if (best != null) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      const Text('แนะนำซื้อที่ ', style: TextStyle(fontSize: 16, color: Colors.black54)),
                      Text(
                        best.storeName,
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppTheme.primaryColor),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        best.effectivePricePerUnit.toStringAsFixed(0),
                        style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: AppTheme.primaryColor),
                      ),
                      const Text(' ฿', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppTheme.primaryColor)),
                      Text(' / ${_selectedProduct!.defaultUnit}', style: const TextStyle(fontSize: 14, color: Colors.black54)),
                    ],
                  ),
                ] else ...[
                  const Text('ยังไม่มีข้อมูลราคา', style: TextStyle(fontSize: 16, color: Colors.black54)),
                ],

                const Divider(height: 24),

                // คำแนะนำเพิ่มเติม / โปรโมชั่น
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.tips_and_updates_outlined, color: Colors.amber, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _recommendation!.recommendationSummary,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.black87),
                          ),
                          if (_recommendation!.promoNote != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              _recommendation!.promoNote!,
                              style: TextStyle(fontSize: 13, color: Colors.green.shade900),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // ปุ่มแอคชั่น
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          side: const BorderSide(color: AppTheme.primaryColor),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => PriceHistoryScreen(product: _selectedProduct!),
                            ),
                          ).then((_) => _selectProduct(_selectedProduct!));
                        },
                        icon: const Icon(Icons.list_alt_rounded, color: AppTheme.primaryColor),
                        label: const Text('ดูเปรียบเทียบทุกห้าง', style: TextStyle(color: AppTheme.primaryColor, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () async {
                          await DatabaseHelper.instance.addToCart(_selectedProduct!);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('เพิ่ม "${_selectedProduct!.name}" ลงในตะกร้าแล้ว'),
                                backgroundColor: AppTheme.primaryColor,
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.add_shopping_cart, size: 20),
                        label: const Text('ใส่ตะกร้า', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Container(
      margin: const EdgeInsets.only(top: 40),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.black.withValues(alpha: 0.04)),
      ),
      child: Column(
        children: [
          Icon(Icons.search_rounded, size: 64, color: AppTheme.primaryColor.withValues(alpha: 0.4)),
          const SizedBox(height: 16),
          const Text(
            'แตะช่องค้นหาด้านบน',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
          ),
          const SizedBox(height: 6),
          const Text(
            'เลือกสินค้าจากรายการ หรือกดปุ่ม "+ จดราคา" มุมล่างขวา เพื่อเพิ่มสินค้าและราคาใหม่',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Colors.black54),
          ),
        ],
      ),
    );
  }
}
