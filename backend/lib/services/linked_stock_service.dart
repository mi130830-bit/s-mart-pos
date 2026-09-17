import 'package:mysql_client_plus/mysql_client_plus.dart';

/// Service จัดการสต็อกสินค้าเชื่อมโยง (Two-Way Linked Stock Synchronization)
/// รองรับการซิงค์สต็อกแบบสองทาง:
/// 1. ปรับสต็อกตัวแม่ (Parent / Bundle / Unit Conversion) -> วิ่งไปปรับสต็อกตัวลูก (Child) ตามสัดส่วน
/// 2. ปรับสต็อกตัวลูก (Child) -> วิ่งไปคำนวณสต็อกตัวแม่ใหม่ (Parent Recalculate) ตามสูตร min(childStock / ratio)
class LinkedStockService {
  static const int defaultMaxDepth = 10;

  /// ปรับสต็อกแบบกำหนดจำนวนที่นับได้จริง (Set to Exact / Stock Count)
  static Future<Map<String, dynamic>> adjustStockToExact(
    MySQLConnection conn, {
    required int productId,
    required double actualQty,
    String note = 'Stock Check',
    String user = 'App User',
    Set<int>? visited,
    int maxDepth = defaultMaxDepth,
  }) async {
    visited ??= {};
    if (visited.contains(productId) || maxDepth <= 0) {
      return {'success': true, 'skipped': true, 'productId': productId};
    }
    visited.add(productId);

    // 1. ดึงข้อมูลสินค้าปัจจุบัน (Lock row ด้วย FOR UPDATE)
    final res = await conn.execute(
      'SELECT id, name, stockQuantity FROM product WHERE id = :id FOR UPDATE',
      {'id': productId},
    );

    if (res.rows.isEmpty) {
      return {'success': false, 'error': 'Product not found: $productId'};
    }

    final row = res.rows.first.assoc();
    final String productName = row['name']?.toString() ?? 'Product #$productId';
    final double currentStock =
        double.tryParse(row['stockQuantity']?.toString() ?? '0') ?? 0.0;

    // ตรวจสอบว่าสินค้านี้เป็นตัวแม่ (Parent) หรือไม่
    final compRes = await conn.execute(
      '''
      SELECT pc.child_product_id, pc.quantity as ratio, p.name as child_name, p.stockQuantity as child_stock
      FROM product_components pc
      JOIN product p ON pc.child_product_id = p.id
      WHERE pc.parent_product_id = :pid
      ''',
      {'pid': productId},
    );

    double effectiveStock = currentStock;
    // ถ้าเป็นตัวแม่ คำนวณ effectiveStock จากตัวลูก (เพื่อแก้ปัญหาหากก่อนหน้านี้ตัวแม่กับตัวลูกหลุดซิงค์กัน)
    if (compRes.rows.isNotEmpty) {
      double minPossible = double.infinity;
      for (final cRow in compRes.rows) {
        final cData = cRow.assoc();
        final double ratio =
            double.tryParse(cData['ratio']?.toString() ?? '0') ?? 0.0;
        final double cStock =
            double.tryParse(cData['child_stock']?.toString() ?? '0') ?? 0.0;
        if (ratio > 0) {
          final possible = cStock / ratio;
          if (possible < minPossible) {
            minPossible = possible;
          }
        }
      }
      if (minPossible != double.infinity) {
        effectiveStock = minPossible;
      }
    }

    final double diff = actualQty - effectiveStock;

    // 2. บันทึกบัญชีคุมสต็อก (stockledger) ของสินค้าปัจจุบัน
    await conn.execute(
      '''
      INSERT INTO stockledger (productId, transactionType, quantityChange, note, createdAt)
      VALUES (:pid, 'ADJUST_FIX_APP', :change, :note, NOW())
      ''',
      {
        'pid': productId,
        'change': diff,
        'note': '$note (by $user)',
      },
    );

    // 3. อัปเดตสต็อกของสินค้าปัจจุบัน
    await conn.execute(
      'UPDATE product SET stockQuantity = :qty WHERE id = :id',
      {'qty': actualQty, 'id': productId},
    );

    // 4. กรณีที่สินค้าเป็นตัวแม่ (Parent) -> อัปเดตตัวลูกทั้งหมดตามสัดส่วน
    if (compRes.rows.isNotEmpty) {
      for (final cRow in compRes.rows) {
        final cData = cRow.assoc();
        final int childId =
            int.tryParse(cData['child_product_id']?.toString() ?? '0') ?? 0;
        final double ratio =
            double.tryParse(cData['ratio']?.toString() ?? '0') ?? 0.0;
        final double childCurrentStock =
            double.tryParse(cData['child_stock']?.toString() ?? '0') ?? 0.0;

        if (childId > 0 && ratio > 0) {
          final double childQtyChange = diff * ratio;
          final double targetChildStock = childCurrentStock + childQtyChange;

          // อัปเดตตัวลูก
          await conn.execute(
            'UPDATE product SET stockQuantity = :qty WHERE id = :id',
            {'qty': targetChildStock, 'id': childId},
          );

          // บันทึก ledger ของตัวลูก
          await conn.execute(
            '''
            INSERT INTO stockledger (productId, transactionType, quantityChange, note, createdAt)
            VALUES (:pid, 'ADJUST_FIX_APP', :change, :note, NOW())
            ''',
            {
              'pid': childId,
              'change': childQtyChange,
              'note': 'Linked from Parent #$productId ($productName) by $user',
            },
          );

          // ถ้าตัวลูกมีส่วนประกอบย่อยของตัวเองอีก ให้ recursive ต่อไป
          final subComp = await conn.execute(
            'SELECT 1 FROM product_components WHERE parent_product_id = :pid LIMIT 1',
            {'pid': childId},
          );
          if (subComp.rows.isNotEmpty) {
            await adjustStockToExact(
              conn,
              productId: childId,
              actualQty: targetChildStock,
              note: 'Linked cascade from Parent #$productId',
              user: user,
              visited: Set.from(visited),
              maxDepth: maxDepth - 1,
            );
          }

          // คำนวณตัวแม่อื่นๆ ที่ใช้ตัวลูกนี้ร่วมด้วย (ถ้ามี)
          await recalculateParentStocks(
            conn,
            childId: childId,
            user: user,
            excludeParentId: productId,
            maxDepth: maxDepth - 1,
          );
        }
      }
    }

    // 5. กรณีที่สินค้านี้เป็นตัวลูก (Child) -> คำนวณสต็อกตัวแม่ใหม่ทั้งหมด
    await recalculateParentStocks(
      conn,
      childId: productId,
      user: user,
      maxDepth: maxDepth - 1,
    );

    return {
      'success': true,
      'productId': productId,
      'diff': diff,
      'actualQty': actualQty,
      'productName': productName,
    };
  }

  /// ปรับสต็อกแบบเพิ่มสัมพัทธ์ (Relative Increase / รับเข้า)
  static Future<Map<String, dynamic>> increaseStock(
    MySQLConnection conn, {
    required int productId,
    required double qtyToAdd,
    String note = 'Stock In',
    String user = 'App User',
    Set<int>? visited,
    int maxDepth = defaultMaxDepth,
  }) async {
    visited ??= {};
    if (visited.contains(productId) || maxDepth <= 0) {
      return {'success': true, 'skipped': true, 'productId': productId};
    }
    visited.add(productId);

    final res = await conn.execute(
      'SELECT id, name, stockQuantity FROM product WHERE id = :id FOR UPDATE',
      {'id': productId},
    );

    if (res.rows.isEmpty) {
      return {'success': false, 'error': 'Product not found: $productId'};
    }

    final row = res.rows.first.assoc();
    final String productName = row['name']?.toString() ?? 'Product #$productId';

    // 1. อัปเดตสต็อกสินค้าปัจจุบัน
    await conn.execute(
      'UPDATE product SET stockQuantity = stockQuantity + :qty WHERE id = :id',
      {'qty': qtyToAdd, 'id': productId},
    );

    // 2. บันทึก ledger
    await conn.execute(
      '''
      INSERT INTO stockledger (productId, transactionType, quantityChange, note, createdAt)
      VALUES (:pid, 'STOCK_IN_APP', :change, :note, NOW())
      ''',
      {
        'pid': productId,
        'change': qtyToAdd,
        'note': '$note (by $user)',
      },
    );

    // 3. ถ้าเป็นตัวแม่ -> เพิ่มสต็อกตัวลูกตามสัดส่วน
    final compRes = await conn.execute(
      '''
      SELECT pc.child_product_id, pc.quantity as ratio, p.name as child_name
      FROM product_components pc
      JOIN product p ON pc.child_product_id = p.id
      WHERE pc.parent_product_id = :pid
      ''',
      {'pid': productId},
    );

    for (final cRow in compRes.rows) {
      final cData = cRow.assoc();
      final int childId =
          int.tryParse(cData['child_product_id']?.toString() ?? '0') ?? 0;
      final double ratio =
          double.tryParse(cData['ratio']?.toString() ?? '0') ?? 0.0;

      if (childId > 0 && ratio > 0) {
        final double childQtyToAdd = qtyToAdd * ratio;
        await conn.execute(
          'UPDATE product SET stockQuantity = stockQuantity + :qty WHERE id = :id',
          {'qty': childQtyToAdd, 'id': childId},
        );
        await conn.execute(
          '''
          INSERT INTO stockledger (productId, transactionType, quantityChange, note, createdAt)
          VALUES (:pid, 'STOCK_IN_APP', :change, :note, NOW())
          ''',
          {
            'pid': childId,
            'change': childQtyToAdd,
            'note':
                'Linked Stock In from Parent #$productId ($productName) by $user',
          },
        );

        // คำนวณตัวแม่อื่นๆ ที่ใช้ตัวลูกนี้ร่วมด้วย
        await recalculateParentStocks(
          conn,
          childId: childId,
          user: user,
          excludeParentId: productId,
          maxDepth: maxDepth - 1,
        );
      }
    }

    // 4. ถ้าเป็นตัวลูก -> คำนวณสต็อกตัวแม่ใหม่
    await recalculateParentStocks(
      conn,
      childId: productId,
      user: user,
      maxDepth: maxDepth - 1,
    );

    return {
      'success': true,
      'productId': productId,
      'added': qtyToAdd,
      'productName': productName,
    };
  }

  /// หักสต็อกจากการขาย (Sale Deduction)
  static Future<void> deductStock(
    MySQLConnection conn, {
    required int productId,
    required double qtyToDeduct,
    required int orderId,
    String note = 'Sale',
    Set<int>? visited,
    int maxDepth = defaultMaxDepth,
  }) async {
    visited ??= {};
    if (visited.contains(productId) || maxDepth <= 0) return;
    visited.add(productId);

    final res = await conn.execute(
      'SELECT id, name FROM product WHERE id = :id FOR UPDATE',
      {'id': productId},
    );
    if (res.rows.isEmpty) return;
    final productName =
        res.rows.first.assoc()['name']?.toString() ?? 'Product #$productId';

    // 1. หักสต็อกสินค้าปัจจุบัน
    await conn.execute(
      'UPDATE product SET stockQuantity = stockQuantity - :qty WHERE id = :id',
      {'qty': qtyToDeduct, 'id': productId},
    );

    // 2. บันทึก ledger
    await conn.execute(
      '''
      INSERT INTO stockledger (productId, transactionType, quantityChange, orderId, note, createdAt)
      VALUES (:pid, 'SALE', :change, :orderId, :note, NOW())
      ''',
      {
        'pid': productId,
        'change': -qtyToDeduct,
        'orderId': orderId,
        'note': '$note #$orderId',
      },
    );

    // 3. ถ้าเป็นตัวแม่ -> หักสต็อกตัวลูกตามสัดส่วน
    final compRes = await conn.execute(
      '''
      SELECT pc.child_product_id, pc.quantity as ratio, p.name as child_name
      FROM product_components pc
      JOIN product p ON pc.child_product_id = p.id
      WHERE pc.parent_product_id = :pid
      ''',
      {'pid': productId},
    );

    for (final cRow in compRes.rows) {
      final cData = cRow.assoc();
      final int childId =
          int.tryParse(cData['child_product_id']?.toString() ?? '0') ?? 0;
      final double ratio =
          double.tryParse(cData['ratio']?.toString() ?? '0') ?? 0.0;

      if (childId > 0 && ratio > 0) {
        final double childQtyToDeduct = qtyToDeduct * ratio;
        await conn.execute(
          'UPDATE product SET stockQuantity = stockQuantity - :qty WHERE id = :id',
          {'qty': childQtyToDeduct, 'id': childId},
        );
        await conn.execute(
          '''
          INSERT INTO stockledger (productId, transactionType, quantityChange, orderId, note, createdAt)
          VALUES (:pid, 'USAGE', :change, :orderId, :note, NOW())
          ''',
          {
            'pid': childId,
            'change': -childQtyToDeduct,
            'orderId': orderId,
            'note':
                'Linked Usage from Parent #$productId ($productName) Order #$orderId',
          },
        );

        await recalculateParentStocks(
          conn,
          childId: childId,
          user: 'Order #$orderId',
          excludeParentId: productId,
          maxDepth: maxDepth - 1,
        );
      }
    }

    // 4. ถ้าเป็นตัวลูก -> คำนวณสต็อกตัวแม่ใหม่
    await recalculateParentStocks(
      conn,
      childId: productId,
      user: 'Order #$orderId',
      maxDepth: maxDepth - 1,
    );
  }

  /// คำนวณและอัปเดตสต็อกของตัวแม่ทุกตัวที่ผูกกับ childId
  static Future<void> recalculateParentStocks(
    MySQLConnection conn, {
    required int childId,
    String user = 'System',
    int? excludeParentId,
    Set<int>? recalculatedParents,
    int maxDepth = defaultMaxDepth,
  }) async {
    if (maxDepth <= 0) return;
    recalculatedParents ??= {};

    // ค้นหาตัวแม่ทั้งหมดที่มี childId เป็นส่วนประกอบ
    final parentsRes = await conn.execute(
      '''
      SELECT DISTINCT parent_product_id 
      FROM product_components 
      WHERE child_product_id = :cid
      ''',
      {'cid': childId},
    );

    for (final pRow in parentsRes.rows) {
      final int parentId =
          int.tryParse(pRow.assoc()['parent_product_id']?.toString() ?? '0') ??
              0;
      if (parentId <= 0 || parentId == excludeParentId) continue;
      if (recalculatedParents.contains(parentId)) continue;
      recalculatedParents.add(parentId);

      // ดึงส่วนประกอบทั้งหมดของตัวแม่นี้
      final comps = await conn.execute(
        '''
        SELECT pc.quantity as ratio, p.stockQuantity as currentStock, p.name as child_name
        FROM product_components pc
        JOIN product p ON pc.child_product_id = p.id
        WHERE pc.parent_product_id = :pid
        ''',
        {'pid': parentId},
      );

      if (comps.rows.isEmpty) continue;

      double maxPossible = double.infinity;
      for (final c in comps.rows) {
        final cData = c.assoc();
        final double ratio =
            double.tryParse(cData['ratio']?.toString() ?? '0') ?? 0.0;
        final double stock =
            double.tryParse(cData['currentStock']?.toString() ?? '0') ?? 0.0;
        if (ratio <= 0) continue;
        final double possible = stock / ratio;
        if (possible < maxPossible) {
          maxPossible = possible;
        }
      }

      if (maxPossible != double.infinity) {
        // ดึงสต็อกเดิมของตัวแม่
        final pInfo = await conn.execute(
          'SELECT name, stockQuantity FROM product WHERE id = :id FOR UPDATE',
          {'id': parentId},
        );
        if (pInfo.rows.isNotEmpty) {
          final pData = pInfo.rows.first.assoc();
          final double oldParentStock =
              double.tryParse(pData['stockQuantity']?.toString() ?? '0') ?? 0.0;
          final double pDiff = maxPossible - oldParentStock;

          if (pDiff != 0) {
            // อัปเดตสต็อกตัวแม่
            await conn.execute(
              'UPDATE product SET stockQuantity = :qty WHERE id = :pid',
              {'qty': maxPossible, 'pid': parentId},
            );

            // บันทึก ledger ของตัวแม่
            await conn.execute(
              '''
              INSERT INTO stockledger (productId, transactionType, quantityChange, note, createdAt)
              VALUES (:pid, 'ADJUST_FIX_APP', :change, :note, NOW())
              ''',
              {
                'pid': parentId,
                'change': pDiff,
                'note':
                    'Linked auto-recalculated from Child #$childId by $user',
              },
            );

            // ส่งต่อไปยังแม่ของแม่ (ถ้ามี)
            await recalculateParentStocks(
              conn,
              childId: parentId,
              user: user,
              recalculatedParents: recalculatedParents,
              maxDepth: maxDepth - 1,
            );
          }
        }
      }
    }
  }
}
