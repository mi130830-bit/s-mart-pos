import 'package:decimal/decimal.dart';
import 'product_price_tier.dart';
import '../services/company_beginning_inventory_data.dart';

class Product {
  final int id;
  final String? barcode;
  final String name;
  final String? alias;
  final int productType; // 0=ทั่วไป, 1=ชั่งน้ำหนัก
  final int? categoryId;
  final int? unitId;
  final int? supplierId;
  final double costPrice;
  final double averageCostPrice;
  final double retailPrice;
  final double? wholesalePrice;
  final double? memberRetailPrice;
  final double? memberWholesalePrice;
  final int vatType; // 0=No VAT, 1=VAT Included, 2=VAT Excluded
  final bool allowPriceEdit;
  final double stockQuantity;
  final bool trackStock;
  final double? reorderPoint;
  final double? overstockPoint;
  final int? purchaseLimit;
  final String? shelfLocation;
  final String? warehousePattern;
  final String? notes;
  final int points;
  final String? imageUrl;
  final DateTime? expiryDate;
  final List<dynamic>? components;
  final List<ProductPriceTier>? priceTiers;
  final bool isActive;
  final bool isWarehouseItem; 
  final bool hasComponents; // ✅ Feature: Linked products indicator (as parent)
  final bool isChildComponent; // ✅ Feature: Linked as child component indicator
  final bool hasPriceTiers; // ✅ Feature: Tier prices indicator
  final bool hasExtraUnits; // ✅ Feature: Extra units indicator
  final String ownerType; // 'COMPANY' or 'PERSONAL_OLD'
  final double companyStockQty; // จำนวนคงเหลือทางบัญชีบริษัท (ห้ามติดลบ)
  final String? companyLotSource; // แหล่งที่มาตามสัญญา 7 ไฟล์ หรือ PO บริษัท

  bool get isCompanyProduct => ownerType == 'COMPANY';
  bool get isPersonalOldProduct => ownerType != 'COMPANY';

  /// จำนวนคงเหลือที่เป็นของฝั่งบุคคลธรรมดา (หักส่วนที่โอน/รับเข้าเป็นของบริษัทออกแล้ว)
  double get personalStockQty =>
      (stockQuantity - companyStockQty) > 0 ? (stockQuantity - companyStockQty) : 0.0;

  bool get isComposite => components != null && components!.isNotEmpty || hasComponents;
  String get unit => 'ชิ้น';

  // ✅ Decimal Helpers for Precise Calculation
  Decimal get costPriceDecimal => Decimal.parse(costPrice.toString());
  Decimal get averageCostPriceDecimal =>
      Decimal.parse((averageCostPrice > 0 ? averageCostPrice : costPrice).toString());
  Decimal get retailPriceDecimal => Decimal.parse(retailPrice.toString());
  Decimal get wholesalePriceDecimal =>
      Decimal.parse((wholesalePrice ?? 0.0).toString());
  Decimal get memberRetailPriceDecimal =>
      Decimal.parse((memberRetailPrice ?? 0.0).toString());
  Decimal get memberWholesalePriceDecimal =>
      Decimal.parse((memberWholesalePrice ?? 0.0).toString());

  Product({
    required this.id,
    this.barcode,
    required this.name,
    this.alias,
    required this.productType,
    this.categoryId,
    this.unitId,
    this.supplierId,
    required this.costPrice,
    this.averageCostPrice = 0.0,
    required this.retailPrice,
    this.wholesalePrice,
    this.memberRetailPrice,
    this.memberWholesalePrice,
    this.vatType = 0,
    this.allowPriceEdit = false,
    required this.stockQuantity,
    this.trackStock = true,
    this.reorderPoint,
    this.overstockPoint,
    this.purchaseLimit,
    this.shelfLocation,
    this.warehousePattern,
    this.notes,
    required this.points,
    this.imageUrl,
    this.expiryDate,
    this.components,
    this.priceTiers,
    this.isActive = true,
    this.isWarehouseItem = false,
    this.hasComponents = false,
    this.isChildComponent = false,
    this.hasPriceTiers = false,
    this.hasExtraUnits = false,
    this.ownerType = 'PERSONAL_OLD',
    this.companyStockQty = 0.0,
    this.companyLotSource,
  });

  factory Product.fromJson(Map<String, dynamic> json) {
    double parseDouble(dynamic value) {
      if (value == null) return 0.0;
      if (value is num) return value.toDouble();
      if (value is String) {
        String cleaned = value.trim().replaceAll(RegExp(r'[^\d.-]'), '');
        return double.tryParse(cleaned) ?? 0.0;
      }
      return 0.0;
    }

    int parseInt(dynamic value) {
      if (value == null) return 0;
      if (value is int) return value;
      if (value is double) return value.toInt();
      if (value is String) return int.tryParse(value) ?? 0;
      return 0;
    }

    bool parseBool(dynamic value) {
      if (value == null) return false;
      if (value is bool) return value;
      if (value is int) return value == 1;
      return value.toString() == '1';
    }

    // Helper สำหรับแปลงวันที่
    DateTime? parseDate(dynamic value) {
      if (value == null) return null;
      if (value is DateTime) return value;
      if (value is String) return DateTime.tryParse(value);
      return null;
    }

    return Product(
      id: parseInt(json['id']),
      barcode: json['barcode']?.toString(),
      name: json['name']?.toString() ?? '',
      alias: json['alias']?.toString(),
      productType: parseInt(json['productType']),
      categoryId:
          json['categoryId'] != null ? parseInt(json['categoryId']) : null,
      unitId: json['unitId'] != null ? parseInt(json['unitId']) : null,
      supplierId:
          json['supplierId'] != null ? parseInt(json['supplierId']) : null,

      costPrice: parseDouble(json['costPrice']),
      averageCostPrice: parseDouble(json['averageCostPrice'] ?? json['costPrice']),
      retailPrice: parseDouble(json['retailPrice']),
      wholesalePrice: parseDouble(json['wholesalePrice']),
      memberRetailPrice: parseDouble(json['memberRetailPrice']),
      memberWholesalePrice: parseDouble(json['memberWholesalePrice']),

      vatType: parseInt(json['vatType']),

      allowPriceEdit: parseBool(json['allowPriceEdit']),
      stockQuantity: parseDouble(json['stockQuantity']),
      trackStock: parseBool(json['trackStock']),
      reorderPoint: parseDouble(json['reorderPoint']),
      overstockPoint: parseDouble(json['overstockPoint']),

      purchaseLimit: json['purchaseLimit'] != null
          ? parseInt(json['purchaseLimit'])
          : null,
      shelfLocation: json['shelfLocation']?.toString(),
      warehousePattern: json['warehousePattern']?.toString(),
      notes: json['notes']?.toString(),
      points: parseInt(json['points']),
      imageUrl: json['imageUrl']?.toString(),
      expiryDate: parseDate(json['expiryDate']),
      components: json['components'],
      isActive: parseBool(json['isActive'] ?? true),
      isWarehouseItem: parseBool(json['isWarehouseItem']), 
      hasComponents: parseBool(json['hasComponents']),
      isChildComponent: parseBool(json['isChildComponent']),
      hasPriceTiers: parseBool(json['hasPriceTiers']),
      hasExtraUnits: parseBool(json['hasExtraUnits']),
      ownerType: _resolveOwnerType(
        parseInt(json['id']),
        json['name']?.toString() ?? '',
        json['owner_type']?.toString() ?? json['ownerType']?.toString(),
      ),
      companyStockQty: json['company_stock_qty'] != null || json['companyStockQty'] != null
          ? parseDouble(json['company_stock_qty'] ?? json['companyStockQty'])
          : (CompanyBeginningInventoryData.items[parseInt(json['id'])]?.qty ?? 0.0),
      companyLotSource: (json['company_lot_source'] ?? json['companyLotSource'])?.toString() ??
          CompanyBeginningInventoryData.items[parseInt(json['id'])]?.lot,
    );
  }

  static String _resolveOwnerType(int id, String name, String? rawOwner) {
    final trimmedName = name.trim();
    for (final virtualName in CompanyBeginningInventoryData.forcePersonalNames) {
      if (trimmedName == virtualName) return 'PERSONAL_OLD';
    }
    if (rawOwner != null && (rawOwner == 'COMPANY' || rawOwner == 'PERSONAL_OLD')) {
      return rawOwner;
    }
    if (CompanyBeginningInventoryData.items.containsKey(id)) {
      return 'COMPANY';
    }
    return 'PERSONAL_OLD';
  }

  Product copyWith({
    int? id,
    String? barcode,
    String? name,
    String? alias,
    int? productType,
    int? categoryId,
    int? unitId,
    int? supplierId,
    double? costPrice,
    double? averageCostPrice,
    double? retailPrice,
    double? wholesalePrice,
    double? memberRetailPrice,
    double? memberWholesalePrice,
    int? vatType,
    bool? allowPriceEdit,
    double? stockQuantity,
    bool? trackStock,
    double? reorderPoint,
    double? overstockPoint,
    int? purchaseLimit,
    String? shelfLocation,
    String? warehousePattern,
    String? notes,
    int? points,
    String? imageUrl,
    DateTime? expiryDate,
    List<dynamic>? components,
    List<ProductPriceTier>? priceTiers,
    bool? isActive,
    bool? isWarehouseItem,
    bool? hasComponents,
    bool? isChildComponent,
    bool? hasPriceTiers,
    bool? hasExtraUnits,
    String? ownerType,
    double? companyStockQty,
    String? companyLotSource,
  }) {
    return Product(
      id: id ?? this.id,
      barcode: barcode ?? this.barcode,
      name: name ?? this.name,
      alias: alias ?? this.alias,
      productType: productType ?? this.productType,
      categoryId: categoryId ?? this.categoryId,
      unitId: unitId ?? this.unitId,
      supplierId: supplierId ?? this.supplierId,
      costPrice: costPrice ?? this.costPrice,
      averageCostPrice: averageCostPrice ?? this.averageCostPrice,
      retailPrice: retailPrice ?? this.retailPrice,
      wholesalePrice: wholesalePrice ?? this.wholesalePrice,
      memberRetailPrice: memberRetailPrice ?? this.memberRetailPrice,
      memberWholesalePrice: memberWholesalePrice ?? this.memberWholesalePrice,
      vatType: vatType ?? this.vatType,
      allowPriceEdit: allowPriceEdit ?? this.allowPriceEdit,
      stockQuantity: stockQuantity ?? this.stockQuantity,
      trackStock: trackStock ?? this.trackStock,
      reorderPoint: reorderPoint ?? this.reorderPoint,
      overstockPoint: overstockPoint ?? this.overstockPoint,
      purchaseLimit: purchaseLimit ?? this.purchaseLimit,
      shelfLocation: shelfLocation ?? this.shelfLocation,
      warehousePattern: warehousePattern ?? this.warehousePattern,
      notes: notes ?? this.notes,
      points: points ?? this.points,
      imageUrl: imageUrl ?? this.imageUrl,
      expiryDate: expiryDate ?? this.expiryDate,
      components: components ?? this.components,
      priceTiers: priceTiers ?? this.priceTiers,
      isActive: isActive ?? this.isActive,
      isWarehouseItem: isWarehouseItem ?? this.isWarehouseItem,
      hasComponents: hasComponents ?? this.hasComponents,
      isChildComponent: isChildComponent ?? this.isChildComponent,
      hasPriceTiers: hasPriceTiers ?? this.hasPriceTiers,
      hasExtraUnits: hasExtraUnits ?? this.hasExtraUnits,
      ownerType: ownerType ?? this.ownerType,
      companyStockQty: companyStockQty ?? this.companyStockQty,
      companyLotSource: companyLotSource ?? this.companyLotSource,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'barcode': barcode,
      'name': name,
      'alias': alias,
      'productType': productType,
      'categoryId': categoryId,
      'unitId': unitId,
      'supplierId': supplierId,
      'costPrice': costPrice,
      'averageCostPrice': averageCostPrice,
      'retailPrice': retailPrice,
      'wholesalePrice': wholesalePrice,
      'memberRetailPrice': memberRetailPrice,
      'memberWholesalePrice': memberWholesalePrice,
      'vatType': vatType,
      'allowPriceEdit': allowPriceEdit ? 1 : 0,
      'stockQuantity': stockQuantity,
      'trackStock': trackStock ? 1 : 0,
      'reorderPoint': reorderPoint,
      'overstockPoint': overstockPoint,
      'purchaseLimit': purchaseLimit,
      'shelfLocation': shelfLocation,
      'warehousePattern': warehousePattern,
      'notes': notes,
      'points': points,
      'imageUrl': imageUrl,
      'expiryDate': expiryDate?.toIso8601String(),
      'components': components,
      'isActive': isActive ? 1 : 0,
      'isWarehouseItem': isWarehouseItem ? 1 : 0,
      'hasComponents': hasComponents ? 1 : 0,
      'isChildComponent': isChildComponent ? 1 : 0,
      'hasPriceTiers': hasPriceTiers ? 1 : 0,
      'hasExtraUnits': hasExtraUnits ? 1 : 0,
      'owner_type': ownerType,
      'company_stock_qty': companyStockQty,
      'company_lot_source': companyLotSource,
    };
  }
}
