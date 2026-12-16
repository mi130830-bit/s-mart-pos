import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import '../middlewares/role_middleware.dart';
import '../services/image_storage_service.dart';
import '../services/product_search_service.dart';
import 'dart:io';

part 'product_write_handlers.dart';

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
    router.get('/id/<id>', (Request r, String id) => _getProductById(r, id));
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

      final conn = await DbConfig().connection;
      final product = await conn.execute(
        'SELECT id FROM product WHERE id = :id LIMIT 1',
        {'id': productId},
      );
      if (product.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Product not found'}));
      }

      final fileName =
          'product_${productId}_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final saved = await ImageStorageService.saveBase64Image(
        rawEncoded: encoded,
        subDir: 'products',
        fileName: fileName,
        maxBytes: 8 * 1024 * 1024,
        emptyMessage: 'No image data',
      );
      final relativeUrl = saved.relativeUrl;

      await conn.execute('UPDATE product SET imageUrl = :url WHERE id = :id', {
        'url': relativeUrl,
        'id': productId,
      });

      final source = payload is Map ? payload['source']?.toString().trim() : null;
      final capturedBy =
          payload is Map ? payload['capturedBy']?.toString().trim() : null;
      final note = payload is Map ? payload['note']?.toString().trim() : null;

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
    } on ImageUploadException catch (e) {
      return Response(
        e.statusCode,
        body: jsonEncode({'error': e.message}),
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
    List<Map<String, dynamic>>? linkedProducts,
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
      // สินค้าแม่/ลูกที่ใช้สต๊อกร่วมกัน (ฟิลด์เพิ่ม ไม่กระทบไคลเอนต์เก่า)
      'linkedProducts': linkedProducts ?? const <Map<String, dynamic>>[],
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

  /// โหลดสินค้าที่ผูกแม่/ลูก (product_components) ของรายการ [productIds]
  /// role = บทบาทของ "สินค้าที่ผูก" (child/parent), ratio = จำนวนลูกต่อแม่ 1 หน่วย
  Future<Map<int, List<Map<String, dynamic>>>> _loadLinkedMap(
    dynamic conn,
    List<int> productIds,
  ) async {
    if (productIds.isEmpty) return {};
    try {
      final ids = productIds.join(',');
      final res = await conn.execute('''
        SELECT pc.parent_product_id AS pid, pc.child_product_id AS cid,
               pc.quantity AS ratio, pp.name AS pname, cp.name AS cname,
               pu.name AS punit, cu.name AS cunit
        FROM product_components pc
        JOIN product pp ON pp.id = pc.parent_product_id
        JOIN product cp ON cp.id = pc.child_product_id
        LEFT JOIN unit pu ON pu.id = pp.unitId
        LEFT JOIN unit cu ON cu.id = cp.unitId
        WHERE pc.parent_product_id IN ($ids) OR pc.child_product_id IN ($ids)
      ''');
      final map = <int, List<Map<String, dynamic>>>{};
      for (final row in res.rows) {
        final a = row.assoc();
        final pid = int.tryParse(a['pid']?.toString() ?? '') ?? 0;
        final cid = int.tryParse(a['cid']?.toString() ?? '') ?? 0;
        final ratio = double.tryParse(a['ratio']?.toString() ?? '') ?? 0.0;
        if (pid <= 0 || cid <= 0) continue;
        map.putIfAbsent(pid, () => []).add({
          'role': 'child',
          'id': cid,
          'name': a['cname']?.toString() ?? '',
          'unit': a['cunit']?.toString() ?? '',
          'ratio': ratio,
        });
        map.putIfAbsent(cid, () => []).add({
          'role': 'parent',
          'id': pid,
          'name': a['pname']?.toString() ?? '',
          'unit': a['punit']?.toString() ?? '',
          'ratio': ratio,
        });
      }
      return map;
    } catch (e) {
      stdout.writeln('⚠️ linked products lookup failed: $e');
      return {};
    }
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
      final linkedMap = await _loadLinkedMap(conn, ids);

      final List<Map<String, dynamic>> products = rawRows.map((row) {
        final pid = int.tryParse(row['id']?.toString() ?? '0') ?? 0;
        return _mapProduct(row,
            extraBarcodes: extraMap[pid], linkedProducts: linkedMap[pid]);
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

      final linkedMap = await _loadLinkedMap(conn, ranked
          .map((e) => int.tryParse(
                  (e['row'] as Map<String, dynamic>)['id']?.toString() ?? '') ??
              0)
          .where((id) => id > 0)
          .toList());

      final List<Map<String, dynamic>> products = ranked.map((entry) {
        final rowMap = entry['row'] as Map<String, dynamic>;
        return _mapProduct(
          rowMap,
          linkedProducts:
              linkedMap[int.tryParse(rowMap['id']?.toString() ?? '') ?? 0],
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
        linkedProducts: (await _loadLinkedMap(conn, [pid]))[pid],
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
}
