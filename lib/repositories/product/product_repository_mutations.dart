part of '../product_repository.dart';

extension ProductRepositoryMutations on ProductRepository {
  Future<int> saveProduct(Product product) async {
    if (!_dbService.isConnected()) {
      await _dbService.connect();
    }

    try {
      int savedId = 0;
      String barcode = (product.barcode ?? '').trim();
      if (barcode.isEmpty) {
        barcode = await generateUniqueBarcode();
        product = product.copyWith(barcode: barcode);
      }
      final conflict = await findBarcodeConflict(
        barcode,
        excludingProductId: product.id > 0 ? product.id : null,
      );
      if (conflict != null) {
        throw StateError(
          'บาร์โค้ด $barcode ถูกใช้โดยสินค้า ${conflict['name']}',
        );
      }
      if (product.id <= 0) {
        const sql = '''
          INSERT INTO product (
            barcode, name, alias, productType, categoryId, unitId, supplierId,
            costPrice, averageCostPrice, retailPrice, wholesalePrice, memberRetailPrice, memberWholesalePrice,
            vatType, allowPriceEdit, stockQuantity, trackStock,
            reorderPoint, overstockPoint, purchaseLimit, shelfLocation, warehousePattern,
            notes, points, imageUrl, expiryDate, isActive, isWarehouseItem
          ) VALUES (
            :barcode, :name, :alias, :type, :catId, :unitId, :supId,
            :cost, :avgCost, :retail, :wholesale, :memRetail, :memWholesale,
            :vat, :allowEdit, :stock, :track,
            :reorder, :overstock, :limit, :shelf, :pattern,
            :notes, :points, :img, :expiry, :active, :warehouse
          )
        ''';
        final params = _buildParams(product);
        params.remove('id');

        final result = await _dbService.execute(sql, params);
        savedId = result.lastInsertID.toInt();
      } else {
        return await _updateProduct(product);
      }

      final savedProduct = product.copyWith(id: savedId);
      await _saveToIsar(savedProduct);

      return savedId;
    } catch (e) {
      debugPrint('Error saving product: $e');
      return 0;
    }
  }

  Future<int> _updateProduct(Product product) async {
    try {
      double? oldStock;
      // Audit log: track costPrice, retailPrice, and stockQuantity changes
      try {
        final oldRows = await _dbService.query(
          'SELECT costPrice, retailPrice, wholesalePrice, stockQuantity FROM product WHERE id = :id LIMIT 1',
          {'id': product.id},
        );
        if (oldRows.isNotEmpty) {
          oldStock = double.tryParse(oldRows.first['stockQuantity']?.toString() ?? '');
          final oldCost = double.tryParse(oldRows.first['costPrice']?.toString() ?? '0') ?? 0.0;
          final oldRetail = double.tryParse(oldRows.first['retailPrice']?.toString() ?? '0') ?? 0.0;
          final oldWholesale = double.tryParse(oldRows.first['wholesalePrice']?.toString() ?? '0');
          final newCost = product.costPrice;
          final newRetail = product.retailPrice;
          final newWholesale = product.wholesalePrice;

          if ((newCost - oldCost).abs() > 0.001 || (newRetail - oldRetail).abs() > 0.001) {
            await _dbService.execute(
              '''
              INSERT INTO product_price_history (
                productId, oldCostPrice, newCostPrice, oldRetailPrice, newRetailPrice,
                oldWholesalePrice, newWholesalePrice, changeType, note
              ) VALUES (
                :pId, :oldCost, :newCost, :oldRetail, :newRetail,
                :oldWholesale, :newWholesale, 'MANUAL_EDIT', :note
              )
              ''',
              {
                'pId': product.id,
                'oldCost': oldCost,
                'newCost': newCost,
                'oldRetail': oldRetail,
                'newRetail': newRetail,
                'oldWholesale': oldWholesale,
                'newWholesale': newWholesale,
                'note': 'ปรับราคาหน้าร้าน (POS Desktop)',
              },
            );
          }
        }
      } catch (e) {
        debugPrint('Non-fatal error logging price history: $e');
      }

      const sql = '''
        UPDATE product SET 
          barcode = :barcode, name = :name, alias = :alias, productType = :type,
          categoryId = :catId, unitId = :unitId, supplierId = :supId,
          costPrice = :cost, averageCostPrice = :avgCost, retailPrice = :retail, wholesalePrice = :wholesale,
          memberRetailPrice = :memRetail, memberWholesalePrice = :memWholesale,
          vatType = :vat, allowPriceEdit = :allowEdit, stockQuantity = :stock,
          trackStock = :track, reorderPoint = :reorder, overstockPoint = :overstock,
          purchaseLimit = :limit, shelfLocation = :shelf, warehousePattern = :pattern,
          notes = :notes, points = :points, imageUrl = :img, expiryDate = :expiry, isActive = :active, isWarehouseItem = :warehouse
        WHERE id = :id
      ''';
      await _dbService.execute(sql, _buildParams(product));

      String stockAuditSuffix = '';
      if (oldStock != null && (product.stockQuantity - oldStock).abs() > 0.0001) {
        final diff = product.stockQuantity - oldStock;
        final oldLabel = oldStock == oldStock.truncateToDouble()
            ? oldStock.toInt().toString()
            : oldStock.toString();
        final newLabel = product.stockQuantity == product.stockQuantity.truncateToDouble()
            ? product.stockQuantity.toInt().toString()
            : product.stockQuantity.toString();
        stockAuditSuffix = ' (สต๊อก: $oldLabel -> $newLabel)';
        try {
          await _dbService.execute(
            '''
            INSERT INTO stockledger (
              productId, transactionType, quantityChange, note, branchId, owner_type
            ) VALUES (
              :pId, 'MANUAL_EDIT', :diff, :note, :branchId, :ownerType
            )
            ''',
            {
              'pId': product.id,
              'diff': diff,
              'note': 'แก้ไขสต๊อกหน้าสินค้า ($oldLabel -> $newLabel)',
              'branchId': 1,
              'ownerType': product.ownerType,
            },
          );
        } catch (e) {
          debugPrint('Non-fatal error logging stockledger on product edit: $e');
        }
      }

      await _activityRepo.log(
        action: 'UPDATE_PRODUCT',
        details: 'แก้ไขสินค้า: ${product.name} (ID: ${product.id})$stockAuditSuffix',
      );

      await _saveToIsar(product);

      return product.id;
    } catch (e) {
      debugPrint('Error updating product: $e');
      rethrow;
    }
  }

  Future<int> addProduct(Product product) async {
    return await saveProduct(product);
  }

  Map<String, dynamic> _buildParams(Product product) {
    return {
      'id': product.id,
      'barcode': (product.barcode != null && product.barcode!.isNotEmpty)
          ? ((product.barcode!.length > 50)
              ? product.barcode!.substring(0, 50)
              : product.barcode)
          : null,
      'name': product.name.length > 200
          ? product.name.substring(0, 200)
          : product.name,
      'alias': (product.alias ?? '').limit(100),
      'type': product.productType,
      'catId': (product.categoryId ?? 0) == 0 ? null : product.categoryId,
      'unitId': (product.unitId ?? 0) == 0 ? null : product.unitId,
      'supId': (product.supplierId ?? 0) == 0 ? null : product.supplierId,
      'cost': product.costPrice,
      'avgCost': product.averageCostPrice > 0 ? product.averageCostPrice : product.costPrice,
      'retail': product.retailPrice,
      'wholesale': product.wholesalePrice,
      'memRetail': product.memberRetailPrice,
      'memWholesale': product.memberWholesalePrice,
      'vat': product.vatType,
      'allowEdit': product.allowPriceEdit ? 1 : 0,
      'stock': product.stockQuantity,
      'track': product.trackStock ? 1 : 0,
      'reorder': product.reorderPoint,
      'overstock': product.overstockPoint,
      'limit': product.purchaseLimit,
      'shelf': product.shelfLocation,
      'pattern': product.warehousePattern,
      'notes': (product.notes != null && product.notes!.trim().isNotEmpty)
          ? product.notes!.trim()
          : null,
      'points': product.points,
      'img': product.imageUrl,
      'expiry': product.expiryDate?.toIso8601String(),
      'active': product.isActive ? 1 : 0,
      'warehouse': product.isWarehouseItem ? 1 : 0,
    };
  }

  Future<void> _saveToIsar(Product product) async {
    try {
      await _isar.writeTxn(() async {
        final existing = await _isar.productCollections
            .filter()
            .remoteIdEqualTo(product.id)
            .findFirst();
        final p = existing ?? ProductCollection();

        p.remoteId = product.id;
        p.barcode = product.barcode ?? '';
        p.name = product.name;
        p.price = product.retailPrice;
        p.costPrice = product.costPrice;
        p.stock = product.stockQuantity.toInt();
        p.imagePath = product.imageUrl;
        p.categoryId = product.categoryId?.toString();
        p.lastUpdated = DateTime.now();

        await _isar.productCollections.put(p);
      });
    } catch (e) {
      debugPrint('⚠️ Failed to update Isar cache: $e');
    }
  }
}
