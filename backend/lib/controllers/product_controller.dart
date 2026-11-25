import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import '../env_config.dart';
import '../middlewares/role_middleware.dart';
import '../services/product_search_service.dart';
import 'dart:io';

class ProductController {
  Router get router {
    final router = Router();
    final salesAndPriceGuard = requireRoles({
      'admin',
      'owner',
      'manager',
      'cashier',
    });
    router.get('/', _getProducts);
    router.get('/categories', _getCategories);
    router.get('/search', _searchProducts);
    router.get('/id/<id>', _getProductById);
    router.post('/<id>/image', _updateProductImage);
    router.get('/<id>/photos', _getProductPhotoLogs);
    router.get(
      '/<id>/sales-history',
      (Request request, String id) =>
          salesAndPriceGuard((r) => _getProductSalesHistory(r, id))(request),
    );
    router.put(
      '/<id>/price',
      (Request request, String id) =>
          salesAndPriceGuard((r) => _updateProductPrice(r, id))(request),
    );
    router.get('/<barcode>', _getProductByBarcode);
    router.put(
      '/<id>',
      (Request request, String id) =>
          salesAndPriceGuard((r) => _updateProduct(r, id))(request),
    );
    return router;
  }

  String _getCategoryEmoji(String name) {
    if (name.contains('สีผสม') || name.contains('สี')) return '🎨';
    if (name.contains('หิน') || name.contains('ทราย')) return '🪨';
    if (name.contains('เหล็ก')) return '🏗️';
    if (name.contains('ท่อ') || name.contains('PVC') || name.contains('pvc')) return '🚿';
    if (name.contains('สายไฟ') || name.contains('หลอดไฟ') || name.contains('ไฟฟ้า')) return '💡';
    if (name.contains('ช่าง') || name.contains('เครื่องมือ')) return '🔧';
    if (name.contains('ตัด') || name.contains('เจีย')) return '⚙️';
    if (name.contains('ฝ้า') || name.contains('ผนัง') || name.contains('ปูน')) return '🧱';
    if (name.contains('ประตู') || name.contains('หน้าต่าง')) return '🚪';
    if (name.contains('ตะปู') || name.contains('สกรู') || name.contains('น็อต')) return '🔩';
    if (name.contains('ข้อต่อ') || name.contains('ก๊อก')) return '🚰';
    if (name.contains('กาว') || name.contains('ซิลิโคน')) return '🧴';
    if (name.contains('เกษตร') || name.contains('สวน')) return '🌾';
    if (name.contains('สุขภัณฑ์') || name.contains('ห้องน้ำ')) return '🚽';
    if (name.contains('ปั๊ม')) return '⚡';
    if (name.contains('ทาสี') || name.contains('แปรง')) return '🖌️';
    if (name.contains('เสา') || name.contains('คอนกรีต')) return '🏛️';
    if (name.contains('สังกะสี') || name.contains('รางน้ำ') || name.contains('เมทัลชีท')) return '🏠';
    return '📦';
  }

  /// GET /api/v1/products/categories
  /// Authoritative POS product types (22 clean categories) for internal tools such as Shop Admin.
  /// Optional param: warehouse_only=1 to only count warehouse items.
  Future<Response> _getCategories(Request request) async {
    try {
      final warehouseOnly = request.url.queryParameters['warehouse_only'] == '1';
      final String warehouseCondition = warehouseOnly ? 'AND p.isWarehouseItem = 1' : '';

      final conn = await DbConfig().connection;
      final result = await conn.execute('''
        SELECT pt.id, pt.name, COUNT(p.id) AS productCount
        FROM product_type pt
        INNER JOIN product p ON (p.productType = pt.id OR p.categoryId = pt.id) AND p.isActive = 1 $warehouseCondition
        GROUP BY pt.id, pt.name
        HAVING COUNT(p.id) > 0
        ORDER BY pt.name ASC
      ''');
      final categories = result.rows.map((row) {
        final data = row.assoc();
        final name = data['name'] ?? 'ไม่ระบุหมวด';
        return {
          'id': data['id'],
          'name': name,
          'emoji': _getCategoryEmoji(name),
          'productCount': int.tryParse(data['productCount'] ?? '0') ?? 0,
        };
      }).toList();
      return Response.ok(
        jsonEncode({'data': categories}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to fetch POS categories: $e'}),
      );
    }
  }

  /// POST /api/v1/products/:id/image
  /// Stores an optional product photo and keeps only its public URL in MySQL.
  Future<Response> _updateProductImage(Request request, String id) async {
    try {
      final productId = int.tryParse(id);
      if (productId == null || productId <= 0) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Invalid product id'}),
        );
      }

      final payload = jsonDecode(await request.readAsString());
      final encoded = payload is Map ? payload['image']?.toString() ?? '' : '';
      if (encoded.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'No image data'}),
        );
      }

      final bytes = base64Decode(encoded);
      if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Image is empty or too large'}),
        );
      }

      final conn = await DbConfig().connection;
      final product = await conn.execute(
        'SELECT id FROM product WHERE id = :id LIMIT 1',
        {'id': productId},
      );
      if (product.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Product not found'}));
      }

      final directory = Directory('${EnvConfig().writableDir}/products');
      if (!directory.existsSync()) directory.createSync(recursive: true);
      final fileName =
          'product_${productId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final file = File('${directory.path}/$fileName');
      await file.writeAsBytes(bytes);
      final relativeUrl = '/public/products/$fileName';

      await conn.execute('UPDATE product SET imageUrl = :url WHERE id = :id', {
        'url': relativeUrl,
        'id': productId,
      });

      final source = payload['source']?.toString().trim();
      final capturedBy = payload['capturedBy']?.toString().trim();
      final note = payload['note']?.toString().trim();

      await _ensurePhotoLogsTable(conn);
      await conn.execute(
        '''INSERT INTO product_photo_logs (product_id, image_url, source, captured_by, note)
           VALUES (:productId, :url, :source, :capturedBy, :note)''',
        {
          'productId': productId,
          'url': relativeUrl,
          'source': (source != null && source.isNotEmpty) ? source : 'GENERAL',
          'capturedBy':
              (capturedBy != null && capturedBy.isNotEmpty) ? capturedBy : null,
          'note': (note != null && note.isNotEmpty) ? note : null,
        },
      );

      return Response.ok(
        jsonEncode({'success': true, 'url': relativeUrl}),
        headers: {'content-type': 'application/json'},
      );
    } on FormatException {
      return Response.badRequest(
        body: jsonEncode({'error': 'Invalid image data'}),
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Image upload failed: $e'}),
      );
    }
  }

  bool _photoLogsTableEnsured = false;

  Future<void> _ensurePhotoLogsTable(dynamic conn) async {
    if (_photoLogsTableEnsured) return;
    await conn.execute('''
      CREATE TABLE IF NOT EXISTS product_photo_logs (
        id INT AUTO_INCREMENT PRIMARY KEY,
        product_id INT NOT NULL,
        image_url VARCHAR(500) NOT NULL,
        source VARCHAR(50) NOT NULL DEFAULT 'GENERAL',
        captured_by VARCHAR(100) NULL,
        note VARCHAR(255) NULL,
        created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
        INDEX idx_product_created (product_id, created_at)
      ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4
    ''');
    _photoLogsTableEnsured = true;
  }

  /// GET /api/v1/products/:id/photos
  Future<Response> _getProductPhotoLogs(Request request, String id) async {
    try {
      final productId = int.tryParse(id);
      if (productId == null || productId <= 0) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Invalid product id'}),
        );
      }

      final conn = await DbConfig().connection;
      await _ensurePhotoLogsTable(conn);
      final result = await conn.execute(
        '''SELECT id, product_id, image_url, source, captured_by, note, created_at
           FROM product_photo_logs
           WHERE product_id = :id
           ORDER BY created_at DESC, id DESC
           LIMIT 50''',
        {'id': productId},
      );

      final photos = result.rows
          .map((row) {
            final map = row.assoc();
            return {
              'id': int.tryParse(map['id']?.toString() ?? '0') ?? 0,
              'productId': int.tryParse(map['product_id']?.toString() ?? '0') ?? 0,
              'imageUrl': map['image_url']?.toString() ?? '',
              'source': map['source']?.toString() ?? 'GENERAL',
              'capturedBy': map['captured_by']?.toString(),
              'note': map['note']?.toString(),
              'createdAt': map['created_at']?.toString() ?? '',
            };
          })
          .toList();

      return Response.ok(
        jsonEncode({'success': true, 'photos': photos}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to load product photos: $e'}),
      );
    }
  }

  // Helper to standardise Product JSON for Frontend (camelCase)
  Map<String, dynamic> _mapProduct(
    Map<String, dynamic> data, {
    List<Map<String, dynamic>>? extraBarcodes,
    String? matchedBarcode,
  }) {
    return {
      'id': data['id'],
      'barcode': data['barcode'],
      'name': data['name'],
      'description': data['description'],
      'productType': data['productType'] ?? data['product_type'] ?? 0,
      'categoryId': data['productType'] ?? data['categoryId'] ?? data['category_id'] ?? 0,
      // Handle Price variations (snake_case vs camelCase vs raw price)
      'price':
          double.tryParse(
            data['retailPrice']?.toString() ??
                data['retail_price']?.toString() ??
                data['price']?.toString() ??
                '0',
          ) ??
          0.0,
      'retailPrice':
          double.tryParse(
            data['retailPrice']?.toString() ??
                data['retail_price']?.toString() ??
                data['price']?.toString() ??
                '0',
          ) ??
          0.0,
      'wholesalePrice':
          double.tryParse(
            data['wholesalePrice']?.toString() ??
                data['wholesale_price']?.toString() ??
                '0',
          ) ??
          0.0,
      // Handle Image: Frontend uses 'imageUrl'
      'imageUrl':
          data['imageUrl'] ??
          data['image_url'] ??
          data['image'] ??
          '', // Default to empty string instead of null
      // Handle Stock (MySQL quirks: lowercase keys depending on driver/query)
      'stockQuantity':
          double.tryParse(
                data['stockQuantity']?.toString() ??
                    data['stock_quantity']?.toString() ??
                    data['stockquantity']?.toString() ??
                    data['qty']?.toString() ??
                    '0',
              ) ??
              0.0,
      'category_id': data['productType'] ?? data['categoryId'] ?? data['category_id'],
      // ✅ Warehouse flag: สินค้าส่ง (ต้องเบิกจากหลังร้าน/โกดัง)
      'isWarehouseItem': (data['isWarehouseItem']?.toString() == '1' ||
          data['isWarehouseItem'] == true),
      'extraBarcodes': extraBarcodes ?? const <Map<String, dynamic>>[],
      if (matchedBarcode != null && matchedBarcode.isNotEmpty)
        'matchedBarcode': matchedBarcode,
    };
  }

  Future<Map<int, List<Map<String, dynamic>>>> _loadExtraBarcodesMap(
    dynamic conn, {
    List<int>? productIds,
  }) async {
    if (productIds != null && productIds.isEmpty) return {};

    final String sql = productIds == null
        ? 'SELECT productId, barcode, unitName, price, quantity FROM product_barcode ORDER BY id ASC'
        : 'SELECT productId, barcode, unitName, price, quantity FROM product_barcode WHERE productId IN (${productIds.join(',')}) ORDER BY id ASC';

    final res = await conn.execute(sql);
    final map = <int, List<Map<String, dynamic>>>{};
    for (final row in res.rows) {
      final a = row.assoc();
      final pid = int.tryParse(a['productId']?.toString() ?? '0') ?? 0;
      final bc = a['barcode']?.toString().trim() ?? '';
      if (pid <= 0 || bc.isEmpty) continue;
      map.putIfAbsent(pid, () => <Map<String, dynamic>>[]).add({
        'barcode': bc,
        'unitName': a['unitName']?.toString() ?? '',
        'price': double.tryParse(a['price']?.toString() ?? '0') ?? 0.0,
        'quantity': double.tryParse(a['quantity']?.toString() ?? '1') ?? 1.0,
      });
    }
    return map;
  }

  // GET /api/v1/products?page=1&limit=50&category_id=x
  Future<Response> _getProducts(Request request) async {
    try {
      final params = request.url.queryParameters;
      final int page = int.tryParse(params['page'] ?? '1') ?? 1;
      final int limit = int.tryParse(params['limit'] ?? '50') ?? 50;
      final int offset = (page - 1) * limit;
      final String? categoryId = params['category_id'];
      final String? keyword = params['q']?.trim();
      final bool warehouseOnly = params['warehouse_only'] == '1';

      // Log for Manual Verification
      stdout.writeln(
        '📦 API: Fetching products (Page: $page, Limit: $limit, WarehouseOnly: $warehouseOnly)...',
      );

      final conn = await DbConfig().connection;

      // Build Query
      String sql = 'SELECT * FROM product p';
      Map<String, dynamic> queryParams = {'limit': limit, 'offset': offset};
      final whereClauses = <String>[];

      if (categoryId != null && categoryId.isNotEmpty && categoryId != 'all') {
        whereClauses.add('(p.productType = :catId OR p.categoryId = :catId)');
        queryParams['catId'] = categoryId;
      }
      if (keyword != null && keyword.isNotEmpty) {
        whereClauses.add(
          '(p.name LIKE :keyword OR p.barcode LIKE :keyword OR p.alias LIKE :keyword OR EXISTS (SELECT 1 FROM product_barcode pb WHERE pb.productId = p.id AND pb.barcode LIKE :keyword))',
        );
        queryParams['keyword'] = '%$keyword%';
      }
      if (warehouseOnly) {
        whereClauses.add('p.isWarehouseItem = 1');
      }
      whereClauses.add('p.isActive = 1');
      if (whereClauses.isNotEmpty) {
        sql += ' WHERE ${whereClauses.join(' AND ')}';
      }

      sql += ' ORDER BY p.name LIMIT :limit OFFSET :offset';

      final result = await conn.execute(sql, queryParams);
      final rawRows = result.rows.map((row) => row.assoc()).toList();
      final ids = rawRows
          .map((r) => int.tryParse(r['id']?.toString() ?? '0') ?? 0)
          .where((id) => id > 0)
          .toList();
      final extraMap = await _loadExtraBarcodesMap(conn, productIds: ids);

      final List<Map<String, dynamic>> products = rawRows.map((row) {
        final pid = int.tryParse(row['id']?.toString() ?? '0') ?? 0;
        return _mapProduct(row, extraBarcodes: extraMap[pid]);
      }).toList();

      return Response.ok(
        jsonEncode(products),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to fetch products: $e'}),
      );
    }
  }

  // GET /api/v1/products/search?q=keyword
  Future<Response> _searchProducts(Request request) async {
    try {
      final q = request.url.queryParameters['q']?.trim() ?? '';
      final bool warehouseOnly = request.url.queryParameters['warehouse_only'] == '1';
      final String warehouseCondition = warehouseOnly ? 'AND isWarehouseItem = 1' : '';

      stdout.writeln('🔍 API: Searching products with keyword: "$q" (WarehouseOnly: $warehouseOnly)');

      if (q.isEmpty) {
        return Response.ok(
          '[]',
          headers: {'content-type': 'application/json'},
        );
      }

      final conn = await DbConfig().connection;
      final fixedBarcode = ProductSearchService.fixThaiBarcodeIfNumeric(q);
      final tokens = q
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty)
          .take(5)
          .toList();

      final Map<String, dynamic> sqlParams = {};
      final List<String> tokenClauses = [];
      for (int i = 0; i < tokens.length; i++) {
        final paramKey = 't$i';
        sqlParams[paramKey] = '%${tokens[i]}%';
        tokenClauses.add('''(
          LOWER(COALESCE(name, '')) LIKE :$paramKey
          OR LOWER(COALESCE(alias, '')) LIKE :$paramKey
          OR LOWER(COALESCE(barcode, '')) LIKE :$paramKey
          OR EXISTS (
            SELECT 1 FROM product_barcode pb
            WHERE pb.productId = product.id
              AND LOWER(pb.barcode) LIKE :$paramKey
          )
        )''');
      }

      String candidateWhere = tokenClauses.isNotEmpty
          ? tokenClauses.join(' AND ')
          : '1=1';
      if (fixedBarcode != null) {
        sqlParams['fixedBc'] = '%${fixedBarcode.toLowerCase()}%';
        candidateWhere = '''(
          ($candidateWhere)
          OR LOWER(COALESCE(barcode, '')) LIKE :fixedBc
          OR EXISTS (
            SELECT 1 FROM product_barcode pb
            WHERE pb.productId = product.id
              AND LOWER(pb.barcode) LIKE :fixedBc
          )
        )''';
      }

      var prodResult = await conn.execute('''
        SELECT id, barcode, name, alias, productType, categoryId,
               retailPrice, wholesalePrice, imageUrl, stockQuantity, isWarehouseItem
        FROM product
        WHERE isActive = 1 $warehouseCondition
          AND ($candidateWhere)
        LIMIT 300
      ''', sqlParams);

      List<Map<String, dynamic>> candidateProducts =
          prodResult.rows.map((r) => r.assoc()).toList();
      Map<int, List<Map<String, dynamic>>> extraMap;

      if (candidateProducts.isNotEmpty) {
        final candidateIds = candidateProducts
            .map((r) => int.tryParse(r['id']?.toString() ?? '0') ?? 0)
            .where((id) => id > 0)
            .toList();
        extraMap = await _loadExtraBarcodesMap(conn, productIds: candidateIds);
      } else {
        // Fallback to full active catalog scan only when SQL LIKE yields 0 candidates
        // so typo-tolerant Dice similarity fuzzy search still works.
        prodResult = await conn.execute('''
          SELECT id, barcode, name, alias, productType, categoryId,
                 retailPrice, wholesalePrice, imageUrl, stockQuantity, isWarehouseItem
          FROM product
          WHERE isActive = 1 $warehouseCondition
        ''');
        candidateProducts = prodResult.rows.map((r) => r.assoc()).toList();
        extraMap = await _loadExtraBarcodesMap(conn);
      }

      final ranked = ProductSearchService.searchAndRank(
        products: candidateProducts,
        extraBarcodesByProductId: extraMap,
        rawQuery: q,
        limit: 50,
      );

      final List<Map<String, dynamic>> products = ranked.map((entry) {
        return _mapProduct(
          entry['row'] as Map<String, dynamic>,
          extraBarcodes: entry['extras'] as List<Map<String, dynamic>>,
          matchedBarcode: entry['matchedBarcode'] as String?,
        );
      }).toList();

      return Response.ok(
        jsonEncode(products),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Search failed: $e'}),
      );
    }
  }

  // GET /api/v1/products/:barcode
  Future<Response> _getProductByBarcode(Request request, String barcode) async {
    try {
      final decodedBarcode = Uri.decodeComponent(barcode).trim();
      final fixedBarcode =
          ProductSearchService.fixThaiBarcodeIfNumeric(decodedBarcode) ??
          decodedBarcode;
      stdout.writeln('🔎 API: Fetching product by Barcode: $decodedBarcode');

      final conn = await DbConfig().connection;
      var result = await conn.execute(
        'SELECT * FROM product WHERE (barcode = :b OR barcode = :bf) ORDER BY isActive DESC LIMIT 1',
        {'b': decodedBarcode, 'bf': fixedBarcode},
      );

      String? matchedExtra;
      if (result.rows.isEmpty) {
        result = await conn.execute(
          '''
          SELECT p.*, pb.barcode AS matchedExtraBarcode
          FROM product_barcode pb
          JOIN product p ON p.id = pb.productId
          WHERE (pb.barcode = :b OR pb.barcode = :bf) AND p.isActive = 1
          ORDER BY pb.id ASC
          LIMIT 1
          ''',
          {'b': decodedBarcode, 'bf': fixedBarcode},
        );
        if (result.rows.isNotEmpty) {
          matchedExtra = result.rows.first.assoc()['matchedExtraBarcode']?.toString();
        }
      }

      if (result.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Product not found'}));
      }

      final row = result.rows.first.assoc();
      final pid = int.tryParse(row['id']?.toString() ?? '0') ?? 0;
      final extraMap = pid > 0
          ? await _loadExtraBarcodesMap(conn, productIds: [pid])
          : <int, List<Map<String, dynamic>>>{};

      final product = _mapProduct(
        row,
        extraBarcodes: extraMap[pid],
        matchedBarcode: matchedExtra,
      );

      return Response.ok(
        jsonEncode(product),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Fetch by barcode failed: $e'}),
      );
    }
  }

  // GET /api/v1/products/id/:id
  Future<Response> _getProductById(Request request, String idStr) async {
    try {
      stdout.writeln('🆔 API: Fetching product by ID: $idStr'); // Log
      final id = int.tryParse(idStr);
      if (id == null) {
        return Response.badRequest(body: jsonEncode({'error': 'Invalid ID'}));
      }

      final conn = await DbConfig().connection;
      final result = await conn.execute(
        'SELECT * FROM product WHERE id = :id LIMIT 1',
        {'id': id},
      );

      if (result.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Product not found'}));
      }

      final product = _mapProduct(result.rows.first.assoc());

      return Response.ok(
        jsonEncode(product),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Fetch by ID failed: $e'}),
      );
    }
  }

  /// PUT /api/v1/products/:id/price
  /// Updates retail price and optionally wholesale price, with audit log in activity_log
  Future<Response> _updateProductPrice(Request request, String idStr) async {
    try {
      final id = int.tryParse(idStr);
      if (id == null || id <= 0) {
        return Response.badRequest(body: jsonEncode({'error': 'Invalid product ID'}));
      }

      final payload = await request.readAsString();
      final Map<String, dynamic> data = jsonDecode(payload);

      final double? newRetail = data['retailPrice'] != null
          ? double.tryParse(data['retailPrice'].toString())
          : (data['price'] != null ? double.tryParse(data['price'].toString()) : null);

      if (newRetail == null || newRetail < 0) {
        return Response.badRequest(body: jsonEncode({'error': 'Invalid retail price'}));
      }

      final double? newWholesale = data['wholesalePrice'] != null
          ? double.tryParse(data['wholesalePrice'].toString())
          : null;

      final String reason = data['reason']?.toString().trim() ?? 'แก้ไขราคาผ่าน S-Link';
      final String updatedBy = data['updatedBy']?.toString().trim() ?? 'Admin';

      final conn = await DbConfig().connection;

      // 1. Fetch existing product data
      final existingRes = await conn.execute(
        'SELECT id, name, barcode, retailPrice, wholesalePrice FROM product WHERE id = :id',
        {'id': id},
      );

      if (existingRes.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Product not found'}));
      }

      final oldRow = existingRes.rows.first.assoc();
      final String prodName = oldRow['name']?.toString() ?? 'Product #$id';
      final double oldRetail = double.tryParse(oldRow['retailPrice']?.toString() ?? '0') ?? 0.0;
      final double oldWholesale = double.tryParse(oldRow['wholesalePrice']?.toString() ?? '0') ?? 0.0;

      // 2. Build Update SQL
      final Map<String, dynamic> params = {
        'id': id,
        'retailPrice': newRetail,
      };

      String updateSql = 'UPDATE product SET retailPrice = :retailPrice';
      if (newWholesale != null) {
        updateSql += ', wholesalePrice = :wholesalePrice';
        params['wholesalePrice'] = newWholesale;
      }
      updateSql += ' WHERE id = :id';

      await conn.execute(updateSql, params);

      // 3. Write Audit Log to activity_log
      try {
        final wholesaleInfo = newWholesale != null
            ? ', ส่ง ฿${oldWholesale.toStringAsFixed(2)} -> ฿${newWholesale.toStringAsFixed(2)}'
            : '';
        final auditDetails =
            'เปลี่ยนราคา [$prodName]: ปลีก ฿${oldRetail.toStringAsFixed(2)} -> ฿${newRetail.toStringAsFixed(2)}$wholesaleInfo โดย $updatedBy (เหตุผล: $reason)';

        await conn.execute(
          '''
          INSERT INTO activity_log (action, details, createdAt)
          VALUES ('PRODUCT_PRICE_UPDATE', :details, NOW())
          ''',
          {
            'details': 'Product #$id | $auditDetails',
          },
        );
      } catch (logErr) {
        stdout.writeln('⚠️ Failed to write activity_log for price update: $logErr');
      }

      stdout.writeln('✅ Price updated for product $id ($prodName): $oldRetail -> $newRetail by $updatedBy');

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'ปรับปรุงราคาสำเร็จ',
          'productId': id,
          'oldRetailPrice': oldRetail,
          'newRetailPrice': newRetail,
          'wholesalePrice': newWholesale,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Update price failed: $e'}),
      );
    }
  }

  /// GET /api/v1/products/:id/sales-history?limit=50&offset=0
  /// Fetches summary and chronological sales history for a specific product
  Future<Response> _getProductSalesHistory(Request request, String idStr) async {
    try {
      final id = int.tryParse(idStr);
      if (id == null || id <= 0) {
        return Response.badRequest(body: jsonEncode({'error': 'Invalid product ID'}));
      }

      final limit = int.tryParse(request.url.queryParameters['limit'] ?? '50') ?? 50;
      final offset = int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;

      final conn = await DbConfig().connection;

      // 1. Fetch Product Basic Info
      final prodRes = await conn.execute(
        '''
        SELECT p.id, p.name, p.barcode, p.retailPrice, p.stockQuantity, COALESCE(u.name, 'ชิ้น') as unit 
        FROM product p 
        LEFT JOIN unit u ON p.unitId = u.id 
        WHERE p.id = :id
        ''',
        {'id': id},
      );

      if (prodRes.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Product not found'}));
      }

      final prodRow = prodRes.rows.first.assoc();

      // 2. Fetch Summary Statistics
      final summaryRes = await conn.execute(
        '''
        SELECT 
          COUNT(DISTINCT oi.orderId) as totalOrders,
          COALESCE(SUM(oi.quantity), 0) as totalQuantitySold,
          COALESCE(SUM(oi.total), 0) as totalSalesAmount,
          MAX(o.createdAt) as lastSaleDate
        FROM orderitem oi
        INNER JOIN `order` o ON oi.orderId = o.id
        WHERE oi.productId = :pid AND o.status != 'CANCELLED'
        ''',
        {'pid': id},
      );

      final summaryRow = summaryRes.rows.isNotEmpty ? summaryRes.rows.first.assoc() : {};
      final int totalOrders = int.tryParse(summaryRow['totalOrders']?.toString() ?? '0') ?? 0;
      final double totalQuantitySold = double.tryParse(summaryRow['totalQuantitySold']?.toString() ?? '0') ?? 0.0;
      final double totalSalesAmount = double.tryParse(summaryRow['totalSalesAmount']?.toString() ?? '0') ?? 0.0;
      final String? lastSaleDate = summaryRow['lastSaleDate']?.toString();

      // 3. Fetch Itemized Sales Timeline
      final historyRes = await conn.execute(
        '''
        SELECT 
          oi.id as orderItemId,
          oi.orderId,
          oi.productId,
          oi.productName,
          oi.quantity,
          oi.price,
          oi.discount,
          oi.total as itemTotal,
          o.createdAt as saleDate,
          o.paymentMethod,
          o.status as orderStatus,
          COALESCE(NULLIF(TRIM(CONCAT(IFNULL(c.firstName, ''), ' ', IFNULL(c.lastName, ''))), ''), 'ลูกค้าทั่วไป') as customerName,
          c.phone as customerPhone,
          COALESCE(u.displayName, u.username, 'แคชเชียร์') as cashierName
        FROM orderitem oi
        INNER JOIN `order` o ON oi.orderId = o.id
        LEFT JOIN customer c ON o.customerId = c.id
        LEFT JOIN user u ON o.userId = u.id
        WHERE oi.productId = :pid AND o.status != 'CANCELLED'
        ORDER BY o.createdAt DESC
        LIMIT :limit OFFSET :offset
        ''',
        {
          'pid': id,
          'limit': limit,
          'offset': offset,
        },
      );

      final historyList = historyRes.rows.map((row) {
        final d = row.assoc();
        return {
          'orderItemId': int.tryParse(d['orderItemId']?.toString() ?? '0') ?? 0,
          'orderId': int.tryParse(d['orderId']?.toString() ?? '0') ?? 0,
          'productId': int.tryParse(d['productId']?.toString() ?? '0') ?? 0,
          'productName': d['productName']?.toString() ?? '',
          'quantity': double.tryParse(d['quantity']?.toString() ?? '0') ?? 0.0,
          'price': double.tryParse(d['price']?.toString() ?? '0') ?? 0.0,
          'discount': double.tryParse(d['discount']?.toString() ?? '0') ?? 0.0,
          'itemTotal': double.tryParse(d['itemTotal']?.toString() ?? '0') ?? 0.0,
          'saleDate': d['saleDate']?.toString() ?? '',
          'paymentMethod': d['paymentMethod']?.toString() ?? 'CASH',
          'orderStatus': d['orderStatus']?.toString() ?? 'COMPLETED',
          'customerName': d['customerName']?.toString() ?? 'ลูกค้าทั่วไป',
          'customerPhone': d['customerPhone']?.toString(),
          'cashierName': d['cashierName']?.toString() ?? 'แคชเชียร์',
        };
      }).toList();

      return Response.ok(
        jsonEncode({
          'product': {
            'id': int.tryParse(prodRow['id']?.toString() ?? '0') ?? 0,
            'name': prodRow['name']?.toString() ?? '',
            'barcode': prodRow['barcode']?.toString() ?? '',
            'retailPrice': double.tryParse(prodRow['retailPrice']?.toString() ?? '0') ?? 0.0,
            'stockQuantity': double.tryParse(prodRow['stockQuantity']?.toString() ?? '0') ?? 0.0,
            'unit': prodRow['unit']?.toString() ?? 'ชิ้น',
          },
          'summary': {
            'totalOrders': totalOrders,
            'totalQuantitySold': totalQuantitySold,
            'totalSalesAmount': totalSalesAmount,
            'lastSaleDate': lastSaleDate,
          },
          'history': historyList,
          'hasMore': historyList.length == limit,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to fetch sales history: $e'}),
      );
    }
  }
}

// PUT /api/v1/products/:id
Future<Response> _updateProduct(Request request, String idStr) async {
  try {
    final id = int.tryParse(idStr);
    if (id == null) {
      return Response.badRequest(body: jsonEncode({'error': 'Invalid ID'}));
    }

    final payload = await request.readAsString();
    final Map<String, dynamic> data = jsonDecode(payload);

    stdout.writeln('✏️ API: Updating product ID: $id');

    final conn = await DbConfig().connection;

    // Build Dynamic Update Query
    List<String> updates = [];
    Map<String, dynamic> params = {'id': id};

    if (data.containsKey('name')) {
      updates.add('name = :name');
      params['name'] = data['name'];
    }
    if (data.containsKey('barcode')) {
      updates.add('barcode = :barcode');
      params['barcode'] = data['barcode'];
    }
    if (data.containsKey('retailPrice')) {
      updates.add('retailPrice = :retailPrice');
      params['retailPrice'] = data['retailPrice'];
    }
    if (data.containsKey('wholesalePrice')) {
      updates.add('wholesalePrice = :wholesalePrice');
      params['wholesalePrice'] = data['wholesalePrice'];
    }
    else if (data.containsKey('price') && !data.containsKey('retailPrice')) {
      // Alias for retailPrice
      updates.add('retailPrice = :price');
      params['price'] = data['price'];
    }

    if (updates.isEmpty) {
      return Response.badRequest(
        body: jsonEncode({'error': 'No fields to update'}),
      );
    }

    final sql = 'UPDATE product SET ${updates.join(', ')} WHERE id = :id';

    final result = await conn.execute(sql, params);

    if (result.affectedRows > BigInt.zero) {
      return Response.ok(
        jsonEncode({
          'message': 'Product updated successfully',
          'success': true,
        }),
        headers: {'content-type': 'application/json'},
      );
    } else {
      // Check if product exists if no rows affected
      final check = await conn.execute(
        'SELECT id FROM product WHERE id = :id',
        {'id': id},
      );
      if (check.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Product not found'}));
      }
      // Exists but nothing changed
      return Response.ok(
        jsonEncode({'message': 'No changes made', 'success': true}),
        headers: {'content-type': 'application/json'},
      );
    }
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({'error': 'Update failed: $e'}),
    );
  }
}
