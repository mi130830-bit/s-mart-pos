import 'dart:convert';
import 'dart:io';
import '../db_config.dart';
import '../env_config.dart';

class ShopCatalogService {
  File featuredConfigFile() {
    final writableFile = File(
      '${EnvConfig().writableDir}/shop/featured_config.json',
    );
    if (!writableFile.existsSync()) {
      writableFile.parent.createSync(recursive: true);
      final legacyFile = legacyFeaturedConfigFile();
      if (legacyFile != null) {
        writableFile.writeAsStringSync(legacyFile.readAsStringSync());
      } else {
        writableFile.writeAsStringSync('[]');
      }
    }
    return writableFile;
  }

  File? legacyFeaturedConfigFile() {
    final candidatePaths = [
      'backend/public/shop/featured_config.json',
      'public/shop/featured_config.json',
      '${Directory.current.path}/backend/public/shop/featured_config.json',
      '${Directory.current.path}/public/shop/featured_config.json',
    ];
    for (final path in candidatePaths) {
      final file = File(path);
      if (file.existsSync()) return file;
    }
    return null;
  }

  Map<String, dynamic> readFeaturedConfig() {
    final defaultCategories = [
      {'id': 'sand_rock_cement', 'name': 'หิน ทราย ปูน', 'emoji': '🪨'},
      {'id': 'steel', 'name': 'เหล็ก', 'emoji': '🏗️'},
      {'id': 'pipe_pvc', 'name': 'ท่อ & PVC', 'emoji': '🚰'},
      {'id': 'electric', 'name': 'อุปกรณ์ไฟฟ้า', 'emoji': '⚡'},
      {'id': 'roof_tile', 'name': 'ไม้อัด & แผ่นบอร์ด', 'emoji': '🏠'},
      {'id': 'drainage', 'name': 'วงบ่อท่อระบายน้ำ', 'emoji': '🪨'},
      {'id': 'poles', 'name': 'เสา', 'emoji': '🏗️'},
      {'id': 'tools', 'name': 'เครื่องมือช่าง', 'emoji': '🔨'},
      {'id': 'fasteners', 'name': 'ตะปู+สกรู', 'emoji': '🔩'},
    ];

    try {
      final file = featuredConfigFile();
      if (!file.existsSync()) {
        return {'categories': defaultCategories, 'items': []};
      }
      final content = file.readAsStringSync();
      final decoded = jsonDecode(content);
      if (decoded is Map) {
        final rawCategories = decoded['categories'];
        final rawItems = decoded['items'];
        final List<Map<String, dynamic>> categories = [];
        if (rawCategories is List) {
          for (final c in rawCategories) {
            if (c is Map &&
                c['name'] != null &&
                c['name'].toString().trim().isNotEmpty) {
              categories.add({
                'id':
                    c['id']?.toString() ??
                    'cat_${DateTime.now().millisecondsSinceEpoch}',
                'name': c['name'].toString(),
                'emoji': c['emoji']?.toString() ?? '📦',
              });
            }
          }
        }
        final List<Map<String, dynamic>> items = [];
        if (rawItems is List) {
          for (final item in rawItems) {
            if (item is Map && item['productId'] != null) {
              items.add({
                'productId': item['productId'].toString(),
                'categoryId': item['categoryId']?.toString() ?? '',
                'categoryName': item['categoryName']?.toString() ?? '',
                'tag': item['tag']?.toString() ?? '⭐ สินค้าแนะนำ',
                'badgeColor': item['badgeColor']?.toString() ?? '#168a68',
              });
            }
          }
        }
        return {
          'categories': categories.isNotEmpty ? categories : defaultCategories,
          'items': items,
        };
      } else if (decoded is List) {
        final List<Map<String, dynamic>> items = [];
        final Map<String, String> categoryNames = {};
        for (final item in decoded) {
          if (item is Map && item['productId'] != null) {
            final cid = item['categoryId']?.toString() ?? '';
            final cname = item['categoryName']?.toString() ?? '';
            if (cid.isNotEmpty && cname.isNotEmpty) {
              categoryNames[cid] = cname;
            }
            items.add({
              'productId': item['productId'].toString(),
              'categoryId': cid,
              'categoryName': cname,
              'tag': item['tag']?.toString() ?? '⭐ สินค้าแนะนำ',
              'badgeColor': item['badgeColor']?.toString() ?? '#168a68',
            });
          }
        }
        final List<Map<String, dynamic>> categories = [];
        for (final defCat in defaultCategories) {
          categories.add(Map<String, dynamic>.from(defCat));
        }
        for (final entry in categoryNames.entries) {
          if (!categories.any((c) => c['id'] == entry.key)) {
            categories.add({
              'id': entry.key,
              'name': entry.value,
              'emoji': '📦',
            });
          }
        }
        return {'categories': categories, 'items': items};
      }
    } catch (e) {
      stderr.writeln('⚠️ Error reading featured config: $e');
    }
    return {'categories': defaultCategories, 'items': []};
  }

  Future<Map<String, dynamic>> getAdminFeaturedData() async {
    final config = readFeaturedConfig();
    final List rawItems = (config['items'] as List?) ?? [];

    if (rawItems.isNotEmpty) {
      final productIds = rawItems
          .map((it) => int.tryParse(it['productId']?.toString() ?? ''))
          .whereType<int>()
          .toList();

      if (productIds.isNotEmpty) {
        final conn = await DbConfig().connection;
        final idList = productIds.join(',');
        final productsRes = await conn.execute(
          'SELECT id, barcode, name, retailPrice, stockQuantity, imageUrl FROM product WHERE id IN ($idList)',
        );
        final Map<int, Map<String, dynamic>> productMap = {};
        for (var row in productsRes.rows) {
          final a = row.assoc();
          final id = int.parse(a['id']!);
          productMap[id] = a;
        }

        for (var it in rawItems) {
          final pid = int.tryParse(it['productId']?.toString() ?? '');
          if (pid != null && productMap.containsKey(pid)) {
            final p = productMap[pid]!;
            it['name'] = p['name'] ?? '';
            it['barcode'] = p['barcode'] ?? '';
            it['price'] =
                double.tryParse(p['retailPrice']?.toString() ?? '0') ?? 0.0;
            it['retailPrice'] =
                double.tryParse(p['retailPrice']?.toString() ?? '0') ?? 0.0;
            it['stockQuantity'] =
                (double.tryParse(p['stockQuantity']?.toString() ?? '0') ??
                        0.0)
                    .toInt();
            it['imageUrl'] = p['imageUrl'] ?? '';
          }
        }
      }
    }

    return config;
  }

  Future<Map<String, dynamic>> saveAdminFeaturedData(dynamic body) async {
    List<Map<String, dynamic>> cleanCategories = [];
    List<Map<String, dynamic>> cleanItems = [];

    if (body is Map) {
      final rawCategories = body['categories'];
      if (rawCategories is List) {
        for (final c in rawCategories) {
          if (c is Map &&
              c['name'] != null &&
              c['name'].toString().trim().isNotEmpty) {
            final id = c['id']?.toString().trim().isNotEmpty == true
                ? c['id'].toString().trim()
                : 'cat_${DateTime.now().millisecondsSinceEpoch}';
            cleanCategories.add({
              'id': id,
              'name': c['name'].toString().trim(),
              'emoji': c['emoji']?.toString().trim().isNotEmpty == true
                  ? c['emoji'].toString().trim()
                  : '📦',
            });
          }
        }
      }
      final rawItems = body['items'];
      if (rawItems is List) {
        for (final item in rawItems) {
          if (item is Map && item['productId'] != null) {
            cleanItems.add({
              'productId': item['productId'].toString().trim(),
              'categoryId': item['categoryId']?.toString().trim() ?? '',
              'categoryName': item['categoryName']?.toString().trim() ?? '',
              'tag': item['tag']?.toString().trim() ?? '⭐ สินค้าแนะนำ',
              'badgeColor': item['badgeColor']?.toString().trim() ?? '#168a68',
            });
          }
        }
      }
    } else if (body is List) {
      for (final item in body) {
        if (item is Map && item['productId'] != null) {
          cleanItems.add({
            'productId': item['productId'].toString().trim(),
            'categoryId': item['categoryId']?.toString().trim() ?? '',
            'categoryName': item['categoryName']?.toString().trim() ?? '',
            'tag': item['tag']?.toString().trim() ?? '⭐ สินค้าแนะนำ',
            'badgeColor': item['badgeColor']?.toString().trim() ?? '#168a68',
          });
        }
      }
      final existingConfig = readFeaturedConfig();
      cleanCategories = (existingConfig['categories'] as List)
          .cast<Map<String, dynamic>>();
    }

    final savedData = {'categories': cleanCategories, 'items': cleanItems};
    final jsonContent = const JsonEncoder.withIndent('  ').convert(savedData);
    final file = featuredConfigFile();
    await file.writeAsString(jsonContent);

    final altPaths = [
      'public/shop/featured_config.json',
      'backend/public/shop/featured_config.json',
      '${Directory.current.path}/public/shop/featured_config.json',
      '${Directory.current.path}/backend/public/shop/featured_config.json',
      'C:/Users/msiri/AppData/Local/Programs/S_Mart POS/backend/public/shop/featured_config.json',
    ];
    for (final p in altPaths) {
      try {
        final f = File(p);
        if (f.existsSync()) {
          await f.writeAsString(jsonContent);
        }
      } catch (_) {}
    }

    return savedData;
  }

  Future<List<Map<String, dynamic>>> getCategoriesData({bool showAll = false}) async {
    final config = readFeaturedConfig();
    final List<Map<String, dynamic>> allCategories =
        (config['categories'] as List).cast<Map<String, dynamic>>();
    final List<Map<String, dynamic>> items =
        (config['items'] as List).cast<Map<String, dynamic>>();

    if (showAll) {
      return allCategories;
    }

    final selectedCategoryIds = items
        .map((i) => i['categoryId']?.toString())
        .whereType<String>()
        .toSet();

    final activeCategories = allCategories
        .where((c) => selectedCategoryIds.contains(c['id']?.toString()))
        .toList();

    return activeCategories.isNotEmpty ? activeCategories : allCategories;
  }

  Future<List<Map<String, dynamic>>> getFeaturedProductsData() async {
    final List<Map<String, dynamic>> featuredItems = [];
    final config = readFeaturedConfig();
    final list = (config['items'] as List).cast<Map<String, dynamic>>();

    if (list.isEmpty) return featuredItems;

    final productIds = <String>[];
    final tagsByPid = <String, String>{};
    final badgeColors = <String, String>{};

    for (final item in list) {
      final pid = item['productId']?.toString();
      if (pid != null && pid.isNotEmpty) {
        productIds.add(pid);
        if (item['tag'] != null) {
          tagsByPid[pid] = item['tag'].toString();
        }
        if (item['badgeColor'] != null) {
          badgeColors[pid] = item['badgeColor'].toString();
        }
      }
    }

    if (productIds.isEmpty) return featuredItems;

    final conn = await DbConfig().connection;
    final ids = productIds
        .map((id) => int.tryParse(id))
        .whereType<int>()
        .where((id) => id > 0)
        .toList();
    final parameters = <String, dynamic>{};
    final placeholders = <String>[];
    for (var i = 0; i < ids.length; i++) {
      final key = 'product$i';
      parameters[key] = ids[i];
      placeholders.add(':$key');
    }

    if (placeholders.isEmpty) return featuredItems;

    final sql = '''
      SELECT p.id, p.barcode, p.name, p.retailPrice, p.stockQuantity, p.imageUrl, p.categoryId, c.name as categoryName 
      FROM product p
      LEFT JOIN category c ON p.categoryId = c.id
      WHERE p.id IN (${placeholders.join(',')}) AND p.isActive = 1
    ''';
    final result = await conn.execute(sql, parameters);
    for (final row in result.rows) {
      final map = mapProduct(row.assoc());
      final pid = map['id']?.toString() ?? '';
      if (tagsByPid.containsKey(pid)) {
        map['tag'] = tagsByPid[pid];
      }
      if (badgeColors.containsKey(pid)) {
        map['badgeColor'] = badgeColors[pid];
      }
      featuredItems.add(map);
    }
    return featuredItems;
  }

  Future<List<Map<String, dynamic>>> getProductsData({
    required bool isFullCatalog,
    required int limit,
    required int offset,
    String? categoryId,
    String? query,
  }) async {
    final conn = await DbConfig().connection;
    List<Map<String, dynamic>> products = [];
    final queryParams = <String, dynamic>{'limit': limit, 'offset': offset};

    if (isFullCatalog || (query != null && query.isNotEmpty)) {
      // Full database search / Admin catalog mode
      String whereClause = 'p.isActive = 1';
      if (!isFullCatalog) {
        whereClause +=
            " AND p.name NOT LIKE 'สีผสม %' AND p.barcode NOT LIKE 'BEGER-2IN1%'";
      }
      if (categoryId != null && categoryId.isNotEmpty && categoryId != 'all') {
        whereClause += ' AND (${getCategorySqlClause(categoryId, queryParams)})';
      }
      String orderByClause = 'p.name ASC';
      if (query != null && query.isNotEmpty) {
        queryParams['q'] = '%$query%';
        queryParams['qRaw'] = query;
        queryParams['qPrefix'] = '$query%';
        whereClause += ' AND (p.name LIKE :q OR p.barcode LIKE :q)';
        orderByClause = '''
          CASE 
            WHEN p.barcode = :qRaw THEN 1
            WHEN p.name LIKE :qPrefix THEN 2
            WHEN p.name LIKE :q THEN 3
            ELSE 4
          END ASC,
          p.name ASC
        ''';
      }

      final sql = '''
        SELECT p.id, p.barcode, p.name, p.retailPrice, p.stockQuantity, p.imageUrl, p.categoryId, c.name as categoryName 
        FROM product p
        LEFT JOIN category c ON p.categoryId = c.id
        WHERE $whereClause
        ORDER BY $orderByClause
        LIMIT :limit OFFSET :offset
      ''';
      final result = await conn.execute(sql, queryParams);
      products = result.rows.map((row) => mapProduct(row.assoc())).toList();
    } else {
      // Customer storefront: Load products curated by Store in featured_config.json
      final config = readFeaturedConfig();
      final items = (config['items'] as List).cast<Map<String, dynamic>>();
      final List<String> targetProductIds = [];

      for (final item in items) {
        final pid = item['productId']?.toString();
        final cid = item['categoryId']?.toString();
        if (pid != null && pid.isNotEmpty) {
          if (categoryId == null ||
              categoryId.isEmpty ||
              categoryId == 'all' ||
              cid == categoryId) {
            targetProductIds.add(pid);
          }
        }
      }

      if (targetProductIds.isNotEmpty) {
        final pageIds = targetProductIds.skip(offset).take(limit).toList();
        if (pageIds.isNotEmpty) {
          final placeholders = pageIds
              .map((id) => int.tryParse(id) ?? 0)
              .where((id) => id > 0)
              .toList();
          if (placeholders.isNotEmpty) {
            final inClause = placeholders.join(',');
            final sql = '''
              SELECT p.id, p.barcode, p.name, p.retailPrice, p.stockQuantity, p.imageUrl, p.categoryId, c.name as categoryName 
              FROM product p
              LEFT JOIN category c ON p.categoryId = c.id
              WHERE p.id IN ($inClause) AND p.isActive = 1 AND p.name NOT LIKE 'สีผสม %' AND p.barcode NOT LIKE 'BEGER-2IN1%'
              ORDER BY FIELD(p.id, $inClause)
            ''';
            final result = await conn.execute(sql);
            products = result.rows
                .map((row) => mapProduct(row.assoc()))
                .toList();
          }
        }
      } else {
        // Fallback if category has no items in featured_config: query active category products
        String whereClause =
            "p.isActive = 1 AND p.name NOT LIKE 'สีผสม %' AND p.barcode NOT LIKE 'BEGER-2IN1%'";
        if (categoryId != null && categoryId != 'all') {
          whereClause += ' AND (${getCategorySqlClause(categoryId, queryParams)})';
        }
        final sql = '''
          SELECT p.id, p.barcode, p.name, p.retailPrice, p.stockQuantity, p.imageUrl, p.categoryId, c.name as categoryName 
          FROM product p
          LEFT JOIN category c ON p.categoryId = c.id
          WHERE $whereClause
          ORDER BY p.name ASC
          LIMIT :limit OFFSET :offset
        ''';
        final result = await conn.execute(sql, queryParams);
        products = result.rows.map((row) => mapProduct(row.assoc())).toList();
      }
    }

    return products;
  }

  Map<String, dynamic> mapProduct(Map<String, dynamic> data) {
    final price = double.tryParse(
          data['retailPrice']?.toString() ??
              data['retail_price']?.toString() ??
              data['price']?.toString() ??
              '0',
        ) ??
        0.0;

    final stock = (double.tryParse(
              data['stockQuantity']?.toString() ??
                  data['stock_quantity']?.toString() ??
                  data['qty']?.toString() ??
                  '0',
            ) ??
            0.0)
        .toInt();

    return {
      'id': data['id'],
      'barcode': data['barcode'] ?? '',
      'name': data['name'] ?? '',
      'retailPrice': price,
      'price': price,
      'stockQuantity': stock,
      'imageUrl': data['imageUrl'] ?? data['image_url'] ?? '',
      'categoryId': data['categoryId'] ?? data['category_id'],
      'categoryName': data['categoryName'] ?? data['category_name'] ?? 'ทั่วไป',
    };
  }

  String getCategorySqlClause(
    String catId,
    Map<String, dynamic> queryParameters,
  ) {
    if (catId == 'sand_rock_cement' ||
        catId == 'หิน ทราย ปูน' ||
        catId == 'หินทราย') {
      return '''(
        c.name = 'หินทราย' OR p.categoryId = 64 
        OR p.name LIKE '%ปูน%' OR p.name LIKE '%ทราย%' OR p.name LIKE '%หิน%' OR p.name LIKE '%อิฐ%' 
        OR p.name LIKE '%วงบ่อ%' OR p.name LIKE '%ฝาวงบ่อ%' OR p.name LIKE '%ท่อระบายน้ำ%' OR p.name LIKE '%บ่อพัก%'
      )''';
    } else if (catId == 'steel' || catId == 'เหล็ก') {
      return '''(
        c.name = 'เหล็ก' OR p.categoryId = 44 
        OR p.name LIKE '%เหล็ก%' OR p.name LIKE '%ลวด%' OR p.name LIKE '%ซีลาย%' 
        OR p.name LIKE '%ฉาก%' OR p.name LIKE '%ข้ออ้อย%' OR p.name LIKE '%ทีเมน%' OR p.name LIKE '%ทีซอย%'
      )''';
    } else if (catId == 'pipe_pvc' ||
        catId == 'ท่อ & PVC' ||
        catId == 'ท่อ pvc' ||
        catId == 'pvc') {
      return '''(
        (c.name = 'pvc' OR p.categoryId = 41 OR p.name LIKE '%pvc%') 
        AND p.name NOT LIKE '%เหลือง%' AND p.name NOT LIKE '%ขาว%'
      )''';
    } else if (catId == 'electric' || catId == 'อุปกรณ์ไฟฟ้า') {
      return '''(
        c.name LIKE '%ไฟฟ้า%' OR p.categoryId = 17 
        OR p.name LIKE '%ท่อเหลือง%' OR p.name LIKE '%ท่อขาว%' OR p.name LIKE '%เฟล็ก%'
      )''';
    } else if (catId == 'roof_tile' ||
        catId == 'ไม้อัด & แผ่นบอร์ด' ||
        catId == 'กระเบื้อง & หลังคา' ||
        catId == 'กระเบื้อง') {
      return '''(
        c.name = 'กระเบื้อง' OR p.categoryId = 69 
        OR p.name LIKE '%ไม้อัด%' OR p.name LIKE '%สมาร์ทบอร์ด%' OR p.name LIKE '%ยิบซั่ม%' OR p.name LIKE '%ยิปซัม%'
      )''';
    } else if (catId == 'drainage' ||
        catId == 'วงบ่อท่อระบายน้ำ' ||
        catId == 'วงบ่อ' ||
        catId == 'ท่อระบายน้ำ') {
      return '''(
        c.name = 'เสาและคอนกรีตหล่อ'
        OR p.name LIKE '%วงบ่อ%' OR p.name LIKE '%ฝาวงบ่อ%'
        OR p.name LIKE '%ท่อระบายน้ำ%' OR p.name LIKE '%บ่อพัก%'
      )''';
    } else if (catId == 'poles' || catId == 'เสา') {
      return '''(
        c.name = 'เสาและคอนกรีตหล่อ'
        OR p.name LIKE '%เสาปูน%' OR p.name LIKE '%เสารั้ว%'
        OR p.name LIKE '%เสาบ่า%' OR p.name LIKE '%เสาเหล็ก%'
      )''';
    } else if (catId == 'fasteners' ||
        catId == 'ตะปู+สกรู' ||
        catId == 'ตะปู สกรู') {
      return '''(
        c.name = 'ตะปู สกรู'
        OR p.name LIKE '%ตะปู%' OR p.name LIKE '%สกรู%'
        OR p.name LIKE '%น็อต%' OR p.name LIKE '%พุก%' OR p.name LIKE '%รีเวท%'
      )''';
    } else if (catId == 'cutting_disc' || catId == 'ใบตัด') {
      return '(p.categoryId = 6 OR p.name LIKE "%ใบตัด%" OR p.name LIKE "%ใบเจีย%")';
    } else if (catId == 'paint' || catId == 'สี & เคมีภัณฑ์' || catId == 'สี') {
      return '''(
        p.categoryId IN (SELECT id FROM category WHERE name IN ('สี', 'สีสเปรย์', 'แปรงทาสี', 'กาว', 'เคมีภัณฑ์'))
        OR p.name LIKE '%สี%' OR p.name LIKE '%กาว%' OR p.name LIKE '%ทินเนอร์%'
      )''';
    } else if (catId == 'tools' || catId == 'เครื่องมือช่าง') {
      return '''(
        p.categoryId IN (SELECT id FROM category WHERE name IN ('เครื่องมือช่าง', 'อุปกรณ์ช่าง', 'ดอกสว่าน', 'กระดาษทราย'))
        OR p.name LIKE '%สว่าน%' OR p.name LIKE '%ค้อน%' OR p.name LIKE '%ตลับเมตร%'
      )''';
    }
    final numericId = int.tryParse(catId);
    if (numericId != null && numericId > 0) {
      queryParameters['categoryId'] = numericId;
      return 'p.categoryId = :categoryId';
    }
    queryParameters['customCatName'] = '%$catId%';
    return '(c.name LIKE :customCatName OR p.name LIKE :customCatName)';
  }
}
