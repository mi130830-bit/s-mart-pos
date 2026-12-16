import '../../../../models/product.dart';

class StockInItem {
  int? poItemId;
  Product product; // ✅ Mutable for delayed ID update
  double quantity;
  double receivedQuantity; // ✅ New field
  double costPrice;
  int vatType;
  double? _total;

  StockInItem({
    this.poItemId,
    required this.product,
    required this.quantity,
    required this.costPrice,
    this.vatType = 0,
    this.receivedQuantity = 0.0,
    double? total,
  }) : _total = total;

  double get total => _total ?? (quantity * costPrice);
  set total(double val) => _total = val;
}
