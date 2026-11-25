part of '../product_repository.dart';

extension ProductRepositoryQueries on ProductRepository {
  Future<List<Product>> getAllProducts({bool forceRefresh = false}) async {
    if (!_dbService.isConnected()) {
      try {
        await _dbService.connect();
      } catch (_) {}
    }

    if (_dbService.isConnected()) {
      try {
        final rows =
            await _dbService.query('SELECT * FROM product WHERE isActive = 1');
        final products = rows.map((r) => Product.fromJson(r)).toList();

        final existingDocs = await _isar.productCollections.where().findAll();
        final existingMap = {for (var doc in existingDocs) doc.remoteId: doc};

        final toPut = <ProductCollection>[];
        for (var product in products) {
          final p = existingMap[product.id] ?? ProductCollection();

          p.remoteId = product.id;
          p.barcode = product.barcode ?? '';
          p.name = product.name;
          p.alias = product.alias;
          p.price = product.retailPrice;
          p.costPrice = product.costPrice;
          p.stock = product.stockQuantity.toInt();
          p.imagePath = product.imageUrl;
          p.categoryId = product.categoryId?.toString();
          p.lastUpdated = DateTime.now();

          toPut.add(p);
        }

        // Fetch barcodes for offline mode
        final bcRows = await _dbService.query('SELECT * FROM product_barcode');
        final bcToPut = bcRows.map((r) {
           return ProductBarcodeCollection()
             ..barcode = r['barcode']?.toString() ?? ''
             ..productId = int.tryParse(r['productId']?.toString() ?? '0') ?? 0
             ..unitName = r['unitName']?.toString() ?? ''
             ..price = double.tryParse(r['price']?.toString() ?? '0') ?? 0.0
             ..quantity = double.tryParse(r['quantity']?.toString() ?? '1') ?? 1.0;
        }).toList();

        await _isar.writeTxn(() async {
          await _isar.productCollections.putAll(toPut);
          await _isar.productBarcodeCollections.clear();
          await _isar.productBarcodeCollections.putAll(bcToPut);
        });

        return products;
      } catch (e) {
        debugPrint('⚠️ [getAllProducts] MySQL failed, falling back to Isar: $e');
      }
    }

    try {
      final collection = await _isar.productCollections.where().findAll();
      if (collection.isNotEmpty) {
        debugPrint(
            '📦 [getAllProducts] Using Isar cache (${collection.length} products) — offline mode');
        return collection.map(_mapToProduct).toList();
      }
    } catch (e) {
      debugPrint('⚠️ [getAllProducts] Isar fallback failed: $e');
    }

    return [];
  }

  Future<List<Product>> getAllProductsLight() async {
    return getAllProducts();
  }

  Future<Product?> getProductById(int id, {bool forceRefresh = false}) async {
    try {
      if (!_dbService.isConnected()) {
        try {
          await _dbService.connect();
        } catch (_) {}
      }

      if (_dbService.isConnected()) {
        final rows = await _dbService
            .query('SELECT * FROM product WHERE id = :id', {'id': id});
        if (rows.isNotEmpty) {
          final p = Product.fromJson(rows.first);
          
          final enhanced = await _applyProductEnhancements([p]);
          final finalProduct = enhanced.isNotEmpty ? enhanced.first : p;

          await _saveToIsar(finalProduct);
          return finalProduct;
        }
      }

      if (!forceRefresh) {
        final p = await _isar.productCollections
            .filter()
            .remoteIdEqualTo(id)
            .findFirst();
        if (p != null) return _mapToProduct(p);
      }

      try {
        final response = await ApiService().get('/products/id/$id');
        final p = Product.fromJson(response);
        await _saveToIsar(p);
        return p;
      } catch (_) {}

      return null;
    } catch (e) {
      debugPrint('⚠️ ProductById Error: $e');
      return null;
    }
  }

  Future<List<Product>> getProductsByIds(List<int> ids) async {
    if (ids.isEmpty) return [];
    try {
      List<Product> results = [];
      List<int> remainingIds = List.from(ids);

      if (!_dbService.isConnected()) {
        try {
          await _dbService.connect();
        } catch (_) {}
      }

      if (_dbService.isConnected()) {
        try {
          final idsStr = remainingIds.join(',');
          final rows = await _dbService
              .query('SELECT * FROM product WHERE id IN ($idsStr)');
          final fromMySql = rows.map((r) => Product.fromJson(r)).toList();
          
          final enhanced = await _applyProductEnhancements(fromMySql);
          
          for (var p in enhanced) {
            results.add(p);
            remainingIds.remove(p.id);
            await _saveToIsar(p);
          }
        } catch (e) {
          debugPrint('MySQL Batch Fetch Error: $e');
        }
      }

      if (remainingIds.isNotEmpty) {
        final fromIsar = await _isar.productCollections
            .filter()
            .anyOf(remainingIds, (q, int id) => q.remoteIdEqualTo(id))
            .findAll();
        results.addAll(fromIsar.map(_mapToProduct));
      }

      return results;
    } catch (e) {
      debugPrint('Error batch fetching: $e');
      return [];
    }
  }

  Future<List<Product>> getProductsByBarcodes(List<String> barcodes) async {
    if (barcodes.isEmpty) return [];
    try {
      List<Product> results = [];
      List<String> remainingBarcodes = List.from(barcodes);

      if (!_dbService.isConnected()) {
        try {
          await _dbService.connect();
        } catch (_) {}
      }

      if (_dbService.isConnected()) {
        final cleanCodes = remainingBarcodes
            .map((c) => c.trim())
            .where((c) => c.isNotEmpty)
            .toSet()
            .toList();
        if (cleanCodes.isNotEmpty) {
          final params = <String, dynamic>{};
          final placeholders = <String>[];
          for (var i = 0; i < cleanCodes.length; i++) {
            final key = 'bc$i';
            placeholders.add(':$key');
            params[key] = cleanCodes[i];
          }
          final rows = await _dbService.query(
            'SELECT * FROM product WHERE barcode IN (${placeholders.join(',')})',
            params,
          );
          final fromMySql = rows.map((r) => Product.fromJson(r)).toList();

          final enhanced = await _applyProductEnhancements(fromMySql);

          for (var p in enhanced) {
            results.add(p);
            remainingBarcodes.remove(p.barcode);
            await _saveToIsar(p);
          }
        }
      }

      if (remainingBarcodes.isNotEmpty) {
        final fromIsar = await _isar.productCollections
            .filter()
            .anyOf(remainingBarcodes, (q, String bc) => q.barcodeEqualTo(bc))
            .findAll();
        results.addAll(fromIsar.map(_mapToProduct));
      }

      return results;
    } catch (e) {
      debugPrint('Error batch fetching barcodes: $e');
      return [];
    }
  }

  Future<Product?> getProductByExactBarcode(String barcode) async {
    final code = barcode.trim();
    if (code.isEmpty) return null;
    try {
      if (!_dbService.isConnected()) {
        try {
          await _dbService.connect();
        } catch (_) {}
      }

      if (_dbService.isConnected()) {
        final rows = await _dbService.query(
          'SELECT * FROM product WHERE barcode = :barcode AND isActive = 1 LIMIT 1',
          {'barcode': code},
        );
        if (rows.isNotEmpty) {
          final p = Product.fromJson(rows.first);
          final enhanced = await _applyProductEnhancements([p]);
          final finalProduct = enhanced.isNotEmpty ? enhanced.first : p;
          await _saveToIsar(finalProduct);
          return finalProduct;
        }
      }

      // Offline Isar fallback
      final fromIsar = await _isar.productCollections
          .filter()
          .barcodeEqualTo(code)
          .findFirst();
      if (fromIsar != null) {
        return _mapToProduct(fromIsar);
      }
    } catch (e) {
      debugPrint('Error finding product by exact barcode: $e');
    }
    return null;
  }

  Future<List<Product>> getProductsPaginated(int page, int pageSize,
      {String? searchTerm,
      int? productTypeId,
      ProductSortOption sortOption = ProductSortOption.recent,
      bool includeInactive = false}) async {
    try {
      if (!_dbService.isConnected()) await _dbService.connect();

      String sql = includeInactive
          ? 'SELECT * FROM product WHERE 1=1'
          : 'SELECT * FROM product WHERE isActive = 1';
      Map<String, dynamic> params = {};

      final offset = (page - 1) * pageSize;

      if (searchTerm != null && searchTerm.isNotEmpty) {
        final filtered = await _getFuzzyFilteredProducts(
            searchTerm, productTypeId,
            includeInactive: includeInactive);
        final end = (offset + pageSize > filtered.length) ? filtered.length : offset + pageSize;
        if (offset >= filtered.length) return [];
        List<Product> products = filtered.sublist(offset, end);
        if (products.isNotEmpty) {
          products = await _applyProductEnhancements(products);
        }
        return products;
      }

      if (productTypeId != null && productTypeId > 0) {
        sql += ' AND productType = :typeId';
        params['typeId'] = productTypeId;
      }

      if (sortOption == ProductSortOption.nameAsc) {
        sql += ' ORDER BY LENGTH(name) ASC, name ASC LIMIT :limit OFFSET :offset';
      } else if (sortOption == ProductSortOption.stockAsc) {
        sql +=
            ' ORDER BY stockQuantity ASC, name ASC LIMIT :limit OFFSET :offset';
      } else if (sortOption == ProductSortOption.stockDesc) {
        sql +=
            ' ORDER BY stockQuantity DESC, name ASC LIMIT :limit OFFSET :offset';
      } else {
        sql += ' ORDER BY id DESC LIMIT :limit OFFSET :offset';
      }

      params['limit'] = pageSize;
      params['offset'] = (page - 1) * pageSize;

      final rows = await _dbService.query(sql, params);

      List<Product> products =
          rows.map((row) => Product.fromJson(row)).toList();

      if (products.isNotEmpty) {
        final productIds = products.map((p) => p.id).toList();

        if (productIds.isNotEmpty) {
          products = await _applyProductEnhancements(products);
        }
      }

      if (products.isNotEmpty || (page == 1 && products.isEmpty)) {
        return products;
      }
    } catch (e) {
      debugPrint('⚠️ Online Fetch Failed: $e. Falling back to Cache...');
    }

    try {
      QueryBuilder<ProductCollection, ProductCollection, QAfterFilterCondition>
          query;

      if (searchTerm != null && searchTerm.isNotEmpty) {
        query = _isar.productCollections
            .filter()
            .nameContains(searchTerm, caseSensitive: false)
            .or()
            .barcodeContains(searchTerm, caseSensitive: false)
            .or()
            .aliasContains(searchTerm, caseSensitive: false);
      } else {
        query = _isar.productCollections.filter().idGreaterThan(0);
      }

      QueryBuilder<ProductCollection, ProductCollection, QAfterSortBy>
          sortedQuery;

      if (sortOption == ProductSortOption.nameAsc) {
        sortedQuery = query.sortByName();
      } else if (sortOption == ProductSortOption.stockAsc) {
        sortedQuery = query.sortByStock().thenByName();
      } else if (sortOption == ProductSortOption.stockDesc) {
        sortedQuery = query.sortByStockDesc().thenByName();
      } else {
        sortedQuery = query.sortByRemoteIdDesc();
      }

      return await sortedQuery
          .offset((page - 1) * pageSize)
          .limit(pageSize)
          .findAll()
          .then((list) => list.map(_mapToProduct).toList());
    } catch (e) {
      debugPrint('⚠️ Isar Read Error: $e');
      return [];
    }
  }

  Future<List<Product>> getProductsPaginatedLight(int page, int pageSize,
      {String? searchTerm,
      ProductSortOption sortOption = ProductSortOption.recent}) async {
    return getProductsPaginated(page, pageSize,
        searchTerm: searchTerm,
        productTypeId: null,
        sortOption: sortOption);
  }

  Future<int> getProductCount(
      {String? searchTerm,
      int? productTypeId,
      bool includeInactive = false}) async {
    try {
      if (!_dbService.isConnected()) await _dbService.connect();

      String sql = includeInactive
          ? 'SELECT COUNT(*) as count FROM product WHERE 1=1'
          : 'SELECT COUNT(*) as count FROM product WHERE isActive = 1';
      Map<String, dynamic> params = {};

      if (searchTerm != null && searchTerm.isNotEmpty) {
        final filtered = await _getFuzzyFilteredProducts(
            searchTerm, productTypeId,
            includeInactive: includeInactive);
        return filtered.length;
      }

      if (productTypeId != null && productTypeId > 0) {
        sql += ' AND productType = :typeId';
        params['typeId'] = productTypeId;
      }

      final rows = await _dbService.query(sql, params);
      if (rows.isNotEmpty) {
        return int.tryParse(rows.first['count'].toString()) ?? 0;
      }
    } catch (e) {
      debugPrint('⚠️ MySQL Count Failed: $e. Falling back to Isar...');
    }

    return await _isar.productCollections.count();
  }

  Future<List<Product>> _getFuzzyFilteredProducts(
      String searchTerm, int? productTypeId,
      {bool includeInactive = false}) async {
    List<Product> all = [];
    try {
      if (!_dbService.isConnected()) await _dbService.connect();
      String sql = includeInactive
          ? 'SELECT * FROM product WHERE 1=1'
          : 'SELECT * FROM product WHERE isActive = 1';
      Map<String, dynamic> params = {};
      if (productTypeId != null && productTypeId > 0) {
        sql += ' AND productType = :typeId';
        params['typeId'] = productTypeId;
      }
      final rows = await _dbService.query(sql, params);
      all = rows.map((row) => Product.fromJson(row)).toList();
    } catch (e) {
      final query = _isar.productCollections.filter().idGreaterThan(0);
      final list = await query.findAll();
      all = list.map(_mapToProduct).toList();
      if (productTypeId != null && productTypeId > 0) {
        all = all.where((p) => p.productType == productTypeId).toList();
      }
    }

    final term = searchTerm.toLowerCase();
    List<Map<String, dynamic>> scored = [];
    
    for (var p in all) {
      String name = p.name.toLowerCase();
      String barcode = p.barcode?.toLowerCase() ?? '';
      String alias = p.alias?.toLowerCase() ?? '';
      String notes = p.notes?.toLowerCase() ?? '';
      
      if (name.contains(term) || barcode.contains(term) || alias.contains(term) || notes.contains(term)) {
        double baseScore = 1.0;
        
        // Exact barcode match gets highest priority
        if (barcode == term) {
          baseScore += 100.0;
        } else if (barcode.startsWith(term)) {
          baseScore += 5.0;
        }

        // Exact name match gets high priority
        if (name == term) {
          baseScore += 50.0;
        } else if (name.startsWith(term)) {
          // Exact prefix match gets a boost (e.g. starts with "ทินเนอร์")
          baseScore += 1.0;
        }
        
        // Items with positive stock in hand get higher priority
        if (p.stockQuantity > 0) {
          baseScore += 0.5;
        }
        
        // Smart Thinner Grouping: If user searched for general "ทินเนอร์"
        // (without explicitly typing "ยูริ" or "ยูรี" or "44" or "1199")
        // Prioritize general thinners (ขวด, กล., ปี๊บ) over specialty urethane/epoxy/wood stain
        if (term.contains('ทินเนอร์') &&
            !term.contains('ยูริ') &&
            !term.contains('ยูรี') &&
            !term.contains('44') &&
            !term.contains('1199') &&
            !term.contains('5588')) {
          final isSpecialty = name.contains('ยูริ') ||
              name.contains('ยูรี') ||
              name.contains('m-44') ||
              name.contains('1199') ||
              name.contains('u404') ||
              name.contains('5588');
          if (isSpecialty) {
            baseScore -= 0.6; // Push specialty thinners cleanly below general thinners
          }
        }
        
        scored.add({'product': p, 'score': baseScore});
        continue;
      }
      
      double scoreName = name.similarityTo(term);
      double scoreBarcode = barcode.isNotEmpty ? barcode.similarityTo(term) : 0.0;
      double scoreAlias = alias.isNotEmpty ? alias.similarityTo(term) : 0.0;
      
      double maxScore = scoreName > scoreBarcode ? scoreName : scoreBarcode;
      maxScore = maxScore > scoreAlias ? maxScore : scoreAlias;
      
      if (maxScore > 0.3) {
        if (p.stockQuantity > 0) maxScore += 0.1;
        scored.add({'product': p, 'score': maxScore});
      }
    }
    
    scored.sort((a, b) => (b['score'] as double).compareTo(a['score'] as double));
    return scored.map((e) => e['product'] as Product).toList();
  }

  Future<List<Product>> getRecentProducts(int limit) async {
    try {
      if (!_dbService.isConnected()) await _dbService.connect();
      if (_dbService.isConnected()) {
        final rows = await _dbService.query(
          'SELECT * FROM product WHERE isActive = 1 ORDER BY id DESC LIMIT :limit',
          {'limit': limit},
        );
        if (rows.isNotEmpty) {
          List<Product> products = rows.map((row) => Product.fromJson(row)).toList();
          return await _applyProductEnhancements(products);
        }
      }
    } catch (e) {
      debugPrint('⚠️ Online getRecentProducts failed: $e. Falling back to Isar...');
    }

    try {
      final sorted = await _isar.productCollections
          .where()
          .sortByRemoteIdDesc()
          .limit(limit)
          .findAll();
      return sorted.map(_mapToProduct).toList();
    } catch (e) {
      return [];
    }
  }

  Product _mapToProduct(ProductCollection p) {
    return Product(
      id: p.remoteId ?? p.id,
      barcode: p.barcode,
      name: p.name,
      retailPrice: p.price,
      costPrice: p.costPrice ?? 0,
      stockQuantity: p.stock.toDouble(),
      imageUrl: p.imagePath,
      categoryId: int.tryParse(p.categoryId ?? '0'),
      productType: 0,
      trackStock: true,
      allowPriceEdit: false,
      points: 0,
      isActive: true,
      isWarehouseItem: false,
    );
  }

  Future<List<Product>> _applyProductEnhancements(List<Product> products) async {
    if (products.isEmpty) return products;
    if (!_dbService.isConnected()) return products;

    try {
      final productIds = products.map((p) => p.id).toList();
      final idsStr = productIds.join(',');

      final compSql = '''
         SELECT pc.parent_product_id, pc.quantity, p.stockQuantity as child_stock
         FROM product_components pc
         JOIN product p ON pc.child_product_id = p.id
         WHERE pc.parent_product_id IN ($idsStr)
       ''';

      final comps = await _dbService.query(compSql);

      Map<int, List<Map<String, dynamic>>> parentComps = {};
      for (var c in comps) {
        int pid = int.tryParse(c['parent_product_id'].toString()) ?? 0;
        if (!parentComps.containsKey(pid)) parentComps[pid] = [];
        parentComps[pid]!.add(c);
      }

      List<Product> fixedProducts = [];
      for (var p in products) {
        if (parentComps.containsKey(p.id)) {
          final myComps = parentComps[p.id]!;
          double maxCraftable = double.infinity;

          for (var c in myComps) {
            double req = double.tryParse(c['quantity'].toString()) ?? 0;
            double stock = double.tryParse(c['child_stock'].toString()) ?? 0;

            if (req > 0) {
              double canMake = stock / req;
              if (canMake < maxCraftable) maxCraftable = canMake;
            }
          }

          if (maxCraftable == double.infinity) maxCraftable = 0;
          fixedProducts.add(p.copyWith(
            stockQuantity: maxCraftable,
            hasComponents: true,
          ));
        } else {
          fixedProducts.add(p);
        }
      }
      products = fixedProducts;

      final tiersSql = 'SELECT DISTINCT product_id as productId FROM product_price_tiers WHERE product_id IN ($idsStr)';
      final tiersRows = await _dbService.query(tiersSql);
      final Set<int> tierProductIds = tiersRows.map((r) => int.tryParse(r['productId'].toString()) ?? 0).toSet();

      final bcSql = 'SELECT DISTINCT productId FROM product_barcode WHERE productId IN ($idsStr)';
      final bcRows = await _dbService.query(bcSql);
      final Set<int> bcProductIds = bcRows.map((r) => int.tryParse(r['productId'].toString()) ?? 0).toSet();

      final childLinkSql = 'SELECT DISTINCT child_product_id FROM product_components WHERE child_product_id IN ($idsStr)';
      final childLinkRows = await _dbService.query(childLinkSql);
      final Set<int> childLinkProductIds = childLinkRows.map((r) => int.tryParse(r['child_product_id'].toString()) ?? 0).toSet();

      if (tierProductIds.isNotEmpty || bcProductIds.isNotEmpty || childLinkProductIds.isNotEmpty) {
        products = products.map((p) {
          return p.copyWith(
            hasPriceTiers: tierProductIds.contains(p.id),
            hasExtraUnits: bcProductIds.contains(p.id),
            isChildComponent: childLinkProductIds.contains(p.id),
          );
        }).toList();
      }
    } catch (e) {
      debugPrint('Error applying product enhancements: $e');
    }

    return products;
  }
}
