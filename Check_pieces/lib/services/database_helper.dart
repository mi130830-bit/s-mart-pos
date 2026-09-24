import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../models/product.dart';
import '../models/store.dart';
import '../models/price_record.dart';
import '../models/cart_item.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  static const _uuid = Uuid();

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('check_pieces.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    // กำหนด FFI factory สำหรับรันบน Windows / Linux desktop
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    String path;
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
      final appDocDir = await getApplicationDocumentsDirectory();
      final dir = Directory(join(appDocDir.path, 'CheckPieces'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      path = join(dir.path, filePath);
    } else {
      final dbPath = await getDatabasesPath();
      path = join(dbPath, filePath);
    }

    return await openDatabase(
      path,
      version: 1,
      onCreate: _createDB,
    );
  }

  Future<void> _createDB(Database db, int version) async {
    // 1. ตารางสินค้า (products)
    await db.execute('''
      CREATE TABLE products (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        barcode TEXT,
        category TEXT,
        default_unit TEXT DEFAULT 'ชิ้น',
        unit_size REAL,
        unit_type TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    // 2. ตารางร้านค้า (stores)
    await db.execute('''
      CREATE TABLE stores (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        branch TEXT,
        color_hex TEXT,
        is_custom INTEGER DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    // 3. ตารางบันทึกราคาและโปรโมชั่น (price_records)
    await db.execute('''
      CREATE TABLE price_records (
        id TEXT PRIMARY KEY,
        product_id TEXT NOT NULL,
        product_name TEXT NOT NULL,
        store_id TEXT NOT NULL,
        store_name TEXT NOT NULL,
        price REAL NOT NULL,
        promo_type TEXT NOT NULL DEFAULT 'normal',
        promo_detail TEXT,
        effective_quantity REAL DEFAULT 1.0,
        effective_price_per_unit REAL NOT NULL,
        unit_size REAL,
        unit_type TEXT,
        normalized_price REAL,
        recorded_at TEXT NOT NULL,
        note TEXT,
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
      )
    ''');

    // 4. ตารางตะกร้าของที่จะซื้อ (cart_items)
    await db.execute('''
      CREATE TABLE cart_items (
        id TEXT PRIMARY KEY,
        product_id TEXT NOT NULL,
        product_name TEXT NOT NULL,
        target_quantity INTEGER DEFAULT 1,
        default_unit TEXT DEFAULT 'ชิ้น',
        added_at TEXT NOT NULL,
        FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE
      )
    ''');

    // ใส่ข้อมูลเริ่มต้นร้านค้ายอดนิยม (Preset Stores)
    await _seedInitialData(db);
  }

  Future<void> _seedInitialData(Database db) async {
    final now = DateTime.now().toIso8601String();

    final presetStores = [
      {'id': _uuid.v4(), 'name': "Lotus's", 'branch': null, 'color_hex': '#009775', 'is_custom': 0, 'created_at': now},
      {'id': _uuid.v4(), 'name': 'Big C', 'branch': null, 'color_hex': '#EA1B23', 'is_custom': 0, 'created_at': now},
      {'id': _uuid.v4(), 'name': 'Makro', 'branch': null, 'color_hex': '#D42128', 'is_custom': 0, 'created_at': now},
      {'id': _uuid.v4(), 'name': 'CJ Express', 'branch': null, 'color_hex': '#00833E', 'is_custom': 0, 'created_at': now},
      {'id': _uuid.v4(), 'name': '7-Eleven', 'branch': null, 'color_hex': '#008053', 'is_custom': 0, 'created_at': now},
      {'id': _uuid.v4(), 'name': 'Tops', 'branch': null, 'color_hex': '#9D1E1E', 'is_custom': 0, 'created_at': now},
      {'id': _uuid.v4(), 'name': 'ร้านโชห่วยแถวบ้าน', 'branch': null, 'color_hex': '#4A6572', 'is_custom': 0, 'created_at': now},
    ];

    for (var store in presetStores) {
      await db.insert('stores', store);
    }

    // ตัวอย่างสินค้าตั้งต้นให้เห็นภาพการเปรียบเทียบทันทีที่เปิดแอป
    final p1Id = _uuid.v4();
    await db.insert('products', {
      'id': p1Id,
      'name': 'น้ำยาซักผ้า บรีส เอกเซล 1400 มล.',
      'barcode': '8851932356789',
      'category': 'ซักล้างและทำความสะอาด',
      'default_unit': 'ถุง',
      'unit_size': 1400.0,
      'unit_type': 'ml',
      'created_at': now,
    });

    final stores = await db.query('stores');
    final lotuss = stores.firstWhere((s) => s['name'] == "Lotus's", orElse: () => stores.first);
    final bigC = stores.firstWhere((s) => s['name'] == 'Big C', orElse: () => stores.first);

    // ห้าง A (Lotus) มีโปร 1 แถม 1 ราคา 150 บาท (ได้ 2 ชิ้น ตกชิ้นละ 75 บาท)
    await db.insert('price_records', {
      'id': _uuid.v4(),
      'product_id': p1Id,
      'product_name': 'น้ำยาซักผ้า บรีส เอกเซล 1400 มล.',
      'store_id': lotuss['id'] as String,
      'store_name': lotuss['name'] as String,
      'price': 150.0,
      'promo_type': 'bogo',
      'promo_detail': '1 แถม 1',
      'effective_quantity': 2.0,
      'effective_price_per_unit': 75.0,
      'unit_size': 1400.0,
      'unit_type': 'ml',
      'normalized_price': (75.0 / 1400.0) * 100, // บาทต่อ 100 ml
      'recorded_at': DateTime.now().subtract(const Duration(days: 2)).toIso8601String(),
      'note': 'โปรโมชั่นสุดคุ้มประจำสัปดาห์',
    });

    // ห้าง B (Big C) ขายปกติ 140 บาท
    await db.insert('price_records', {
      'id': _uuid.v4(),
      'product_id': p1Id,
      'product_name': 'น้ำยาซักผ้า บรีส เอกเซล 1400 มล.',
      'store_id': bigC['id'] as String,
      'store_name': bigC['name'] as String,
      'price': 140.0,
      'promo_type': 'normal',
      'promo_detail': null,
      'effective_quantity': 1.0,
      'effective_price_per_unit': 140.0,
      'unit_size': 1400.0,
      'unit_type': 'ml',
      'normalized_price': (140.0 / 1400.0) * 100,
      'recorded_at': DateTime.now().subtract(const Duration(days: 1)).toIso8601String(),
      'note': 'ราคาป้ายปกติ',
    });
  }

  // ==================== PRODUCT METHODS ====================

  Future<List<Product>> getAllProducts() async {
    final db = await database;
    final res = await db.query('products', orderBy: 'name ASC');
    return res.map((m) => Product.fromMap(m)).toList();
  }

  Future<List<Product>> searchProducts(String query) async {
    final db = await database;
    final trimmed = query.trim();
    if (trimmed.isEmpty) return getAllProducts();

    final res = await db.rawQuery('''
      SELECT * FROM products 
      WHERE name LIKE ? OR barcode LIKE ?
      ORDER BY 
        CASE 
          WHEN name LIKE ? THEN 1
          WHEN name LIKE ? THEN 2
          ELSE 3
        END,
        name ASC
    ''', ['%$trimmed%', '%$trimmed%', '$trimmed%', '%$trimmed%']);

    return res.map((m) => Product.fromMap(m)).toList();
  }

  Future<Product?> getProductById(String id) async {
    final db = await database;
    final res = await db.query('products', where: 'id = ?', whereArgs: [id]);
    if (res.isNotEmpty) return Product.fromMap(res.first);
    return null;
  }

  Future<Product?> getProductByBarcode(String barcode) async {
    final db = await database;
    final res = await db.query('products', where: 'barcode = ?', whereArgs: [barcode]);
    if (res.isNotEmpty) return Product.fromMap(res.first);
    return null;
  }

  Future<void> insertProduct(Product product) async {
    final db = await database;
    await db.insert('products', product.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> updateProduct(Product product) async {
    final db = await database;
    await db.update('products', product.toMap(), where: 'id = ?', whereArgs: [product.id]);
  }

  Future<void> deleteProduct(String id) async {
    final db = await database;
    await db.delete('products', where: 'id = ?', whereArgs: [id]);
    await db.delete('price_records', where: 'product_id = ?', whereArgs: [id]);
    await db.delete('cart_items', where: 'product_id = ?', whereArgs: [id]);
  }

  // ==================== STORE METHODS ====================

  Future<List<Store>> getAllStores() async {
    final db = await database;
    final res = await db.query('stores', orderBy: 'is_custom ASC, name ASC');
    return res.map((m) => Store.fromMap(m)).toList();
  }

  Future<Store> insertCustomStore(String storeName) async {
    final db = await database;
    // ตรวจสอบว่ามีชื่อร้านนี้อยู่แล้วหรือยัง
    final existing = await db.query('stores', where: 'name = ?', whereArgs: [storeName.trim()]);
    if (existing.isNotEmpty) {
      return Store.fromMap(existing.first);
    }

    final newStore = Store(
      id: _uuid.v4(),
      name: storeName.trim(),
      colorHex: '#3F51B5', // สีม่วงครามสำหรับร้านที่เพิ่มเอง
      isCustom: true,
      createdAt: DateTime.now(),
    );

    await db.insert('stores', newStore.toMap());
    return newStore;
  }

  // ==================== PRICE RECORD METHODS ====================

  Future<List<PriceRecord>> getPriceRecordsForProduct(String productId) async {
    final db = await database;
    final res = await db.query(
      'price_records',
      where: 'product_id = ?',
      whereArgs: [productId],
      orderBy: 'effective_price_per_unit ASC, recorded_at DESC',
    );
    return res.map((m) => PriceRecord.fromMap(m)).toList();
  }

  Future<void> insertPriceRecord(PriceRecord record) async {
    final db = await database;
    await db.insert('price_records', record.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deletePriceRecord(String id) async {
    final db = await database;
    await db.delete('price_records', where: 'id = ?', whereArgs: [id]);
  }

  // ==================== CART METHODS ====================

  Future<List<CartItem>> getCartItems() async {
    final db = await database;
    final res = await db.query('cart_items', orderBy: 'added_at DESC');
    return res.map((m) => CartItem.fromMap(m)).toList();
  }

  Future<void> addToCart(Product product, {int quantity = 1}) async {
    final db = await database;
    final existing = await db.query('cart_items', where: 'product_id = ?', whereArgs: [product.id]);
    if (existing.isNotEmpty) {
      final currentQty = (existing.first['target_quantity'] as int?) ?? 1;
      await db.update(
        'cart_items',
        {'target_quantity': currentQty + quantity},
        where: 'product_id = ?',
        whereArgs: [product.id],
      );
    } else {
      final newItem = CartItem(
        id: _uuid.v4(),
        productId: product.id,
        productName: product.name,
        targetQuantity: quantity,
        defaultUnit: product.defaultUnit,
        addedAt: DateTime.now(),
      );
      await db.insert('cart_items', newItem.toMap());
    }
  }

  Future<void> updateCartQuantity(String cartItemId, int newQuantity) async {
    final db = await database;
    if (newQuantity <= 0) {
      await db.delete('cart_items', where: 'id = ?', whereArgs: [cartItemId]);
    } else {
      await db.update('cart_items', {'target_quantity': newQuantity}, where: 'id = ?', whereArgs: [cartItemId]);
    }
  }

  Future<void> removeFromCart(String cartItemId) async {
    final db = await database;
    await db.delete('cart_items', where: 'id = ?', whereArgs: [cartItemId]);
  }

  Future<void> clearCart() async {
    final db = await database;
    await db.delete('cart_items');
  }
}
