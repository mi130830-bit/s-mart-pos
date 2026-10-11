import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../models/product.dart';

class SmartUpsellBar extends StatefulWidget {
  final List<Product> suggestions;
  final ValueChanged<Product> onAddProduct;

  const SmartUpsellBar({
    super.key,
    required this.suggestions,
    required this.onAddProduct,
  });

  @override
  State<SmartUpsellBar> createState() => _SmartUpsellBarState();
}

class _SmartUpsellBarState extends State<SmartUpsellBar> {
  final Set<int> _recentlyAddedIds = {};

  void _handleAdd(Product product) {
    setState(() {
      _recentlyAddedIds.add(product.id);
    });

    widget.onAddProduct(product);

    // หลังจาก 2 วินาที นำ ID ออกจาก temporary set
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          _recentlyAddedIds.remove(product.id);
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.suggestions.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
        border: Border(
          top: BorderSide(
            color: isDark ? Colors.grey.shade800 : Colors.grey.shade300,
            width: 1,
          ),
          bottom: BorderSide(
            color: isDark ? Colors.grey.shade800 : Colors.grey.shade200,
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.amber.shade100,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.auto_awesome, color: Colors.amber.shade900, size: 14),
                const SizedBox(width: 4),
                Text(
                  'แนะนำคู่กัน:',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.amber.shade900,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: widget.suggestions.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final product = widget.suggestions[index];
                final isAdded = _recentlyAddedIds.contains(product.id);

                return AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  child: ActionChip(
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    avatar: Icon(
                      isAdded ? Icons.check_circle_rounded : Icons.add_circle_outline,
                      color: isAdded ? Colors.white : Colors.blue.shade700,
                      size: 15,
                    ),
                    label: Text(
                      isAdded
                          ? 'เพิ่มแล้ว'
                          : '${product.name} ฿${NumberFormat('#,##0').format(product.retailPrice)}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isAdded ? Colors.white : (isDark ? Colors.white : const Color(0xFF1E293B)),
                      ),
                    ),
                    backgroundColor: isAdded
                        ? const Color(0xFF10B981) // Emerald Green
                        : (isDark ? const Color(0xFF334155) : Colors.white),
                    side: BorderSide(
                      color: isAdded
                          ? const Color(0xFF10B981)
                          : (isDark ? Colors.grey.shade700 : Colors.blue.shade200),
                      width: 1,
                    ),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    onPressed: isAdded ? null : () => _handleAdd(product),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
