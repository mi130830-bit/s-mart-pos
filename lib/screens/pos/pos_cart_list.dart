import 'package:flutter/material.dart';
import 'package:decimal/decimal.dart'; // ✅ Added Decimal import
import '../../models/order_item.dart';
import '../../models/product.dart';
import '../../repositories/product/product_relation_repository.dart';
import 'widgets/cart_item_tile.dart';
import 'widgets/pos_cart_constants.dart';
import 'widgets/smart_upsell_bar.dart';

class PosCartList extends StatefulWidget {
  final List<OrderItem> items;
  final Function(int) onEdit;
  final Function(int) onDelete;
  final Function(int index, Decimal newQty) onUpdateQuantity;
  final Function(int index, Decimal newPrice) onUpdatePrice;
  final Function(int index, Decimal newDiscount)? onUpdateDiscount; // ✅ Added
  final Function(int index)? onReturnTap; // ✅ รองรับการเปิด Dialog รับคืนสินค้า (F6)
  final Function(Product)? onAddProduct; // ✅ รองรับคลิกสินค้าแนะนำ Smart Upsell
  final int? customerId; // ✅ รองรับการเช็คราคาเดิมของลูกค้า

  const PosCartList({
    super.key,
    required this.items,
    required this.onEdit,
    required this.onDelete,
    required this.onUpdateQuantity,
    required this.onUpdatePrice,
    this.onUpdateDiscount, // ✅ Added
    this.onReturnTap,
    this.onAddProduct,
    this.customerId,
  });


  @override
  State<PosCartList> createState() => _PosCartListState();
}

class _PosCartListState extends State<PosCartList> {
  final ScrollController _scrollController = ScrollController();
  List<Product> _suggestions = [];

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
  }

  Future<void> _loadSuggestions() async {
    if (!mounted) return;
    if (widget.items.isEmpty) {
      if (_suggestions.isNotEmpty) {
        setState(() => _suggestions = []);
      }
      return;
    }

    final cartProductIds = widget.items.map((i) => i.productId).toList();
    final excludeIds = widget.items.map((i) => i.productId).toSet();

    try {
      final list = await ProductRelationRepository().getSuggestionsForCart(
        cartProductIds: cartProductIds,
        excludeProductIds: excludeIds,
        limit: 6,
      );
      if (mounted) {
        setState(() => _suggestions = list);
      }
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant PosCartList oldWidget) {
    super.didUpdateWidget(oldWidget);
    // If cart items changed, update suggestions
    if (widget.items.length != oldWidget.items.length ||
        !_listEquals(widget.items, oldWidget.items)) {
      _loadSuggestions();
    }

    // If a new item is added, scroll to the bottom.
    if (widget.items.length > oldWidget.items.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  bool _listEquals(List<OrderItem> a, List<OrderItem> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i].productId != b[i].productId) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        // Header
        Container(
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark 
                ? Colors.grey[800] 
                : Colors.grey[200],
            borderRadius: BorderRadius.circular(8),
          ),
          margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          child: const Row(children: [
            SizedBox(
                width: PosCartConstants.colSequence,
                child: Text('ลำดับ',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold))),
            Expanded(
                flex: PosCartConstants.flexCode,
                child: Text(' รหัสสินค้า',
                    style: TextStyle(fontWeight: FontWeight.bold))),
            Expanded(
                flex: PosCartConstants.flexItem,
                child: Text(' รายการสินค้า',
                    style: TextStyle(fontWeight: FontWeight.bold))),
            Expanded(
                flex: PosCartConstants.flexQty,
                child: Text('จำนวน',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold))),
            Expanded(
                flex: PosCartConstants.flexPrice,
                child: Text('ราคา',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontWeight: FontWeight.bold))),
            Expanded(
                flex: PosCartConstants.flexDiscount,
                child: Text('ส่วนลด',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontWeight: FontWeight.bold))),
            Expanded(
                flex: PosCartConstants.flexTotal,
                child: Text('รวม',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontWeight: FontWeight.bold))),
            SizedBox(width: PosCartConstants.colAction)
          ]),
        ),

        // List Items
        Expanded(
          child: widget.items.isEmpty
              ? const Center(
                  child: Text('ตะกร้าว่างเปล่า',
                      style: TextStyle(color: Colors.grey, fontSize: 18)))
              : ListView.separated(
                  controller: _scrollController, // Attach controller
                  itemCount: widget.items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (ctx, i) {
                    return CartItemTile(
                      key: ValueKey(widget.items[i].uiKey), // Unique Key by uiKey (UUID)
                      index: i,
                      item: widget.items[i],
                      onEdit: widget.onEdit,
                      onDelete: widget.onDelete,
                      onUpdateQuantity: widget.onUpdateQuantity,
                      onUpdatePrice: widget.onUpdatePrice,
                      onUpdateDiscount: widget.onUpdateDiscount,
                      onReturnTap: widget.onReturnTap,
                      customerId: widget.customerId,
                    );

                  },
                ),
        ),
        if (_suggestions.isNotEmpty && widget.onAddProduct != null)
          SmartUpsellBar(
            suggestions: _suggestions,
            onAddProduct: widget.onAddProduct!,
          ),
      ],
    );
  }
}
