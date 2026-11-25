part of '../stock_repository.dart';

extension SpecialStockWriteOffExtension on StockRepository {
  /// บันทึกตัดสต็อกพิเศษ: เบิกใช้เองในร้าน (USE_INTERNAL), ชำรุดเสียหาย (DAMAGE_LOSS), หรือของรอเคลม (CLAIM_PENDING)
  /// ใช้ All-or-Nothing Atomic Transaction 100% พร้อม Row Lock ป้องกัน Race Condition
  Future<Map<String, dynamic>> recordSpecialStockOut({
    required int productId,
    required double quantity,
    required String typeCode, // 'USE_INTERNAL', 'DAMAGE_LOSS', 'CLAIM_PENDING'
    required String reason,
    int branchId = 1,
    int? userId,
    String? userName,
    String? serialNumber,
    int? supplierId,
    String? supplierName,
    String? imageUrl,
  }) async {
    if (quantity <= 0) {
      return {'success': false, 'error': 'จำนวนต้องมากกว่า 0'};
    }

    if (!_dbService.isConnected()) await _dbService.connect();
    if (!_dbService.isConnected()) {
      return {'success': false, 'error': 'ไม่สามารถเชื่อมต่อฐานข้อมูลได้'};
    }

    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');

      try {
        // 1. Pessimistic Row Lock เพื่อตรวจเช็คสินค้าและความถูกต้อง พร้อมดึงหน่วยจริงของสินค้า
        final productRows = await _dbService.query(
          '''
          SELECT p.id, p.name, p.stockQuantity, COALESCE(NULLIF(TRIM(u.name), ''), 'ชิ้น') AS unitName
          FROM product p
          LEFT JOIN unit u ON u.id = p.unitId
          WHERE p.id = :id FOR UPDATE;
          ''',
          {'id': productId},
        );

        if (productRows.isEmpty) {
          await _dbService.execute('ROLLBACK;');
          return {'success': false, 'error': 'ไม่พบสินค้ารหัส #$productId'};
        }

        final product = productRows.first;
        final String productName = product['name']?.toString() ?? 'ไม่ระบุชื่อ';
        final String unit = product['unitName']?.toString() ?? 'ชิ้น';

        // 2. ตัดสต็อกโดยใช้ _adjustRecursive เพื่อให้สินค้าชุด/แม่ลูก (Components) ปรับยอดอย่างถูกต้อง
        // ค่าเป็นลบ (-quantity) เพื่อตัดสต็อกออกจากคลัง
        final noteText = '$reason ${userName != null ? "(โดย $userName)" : ""}';
        await _adjustRecursive(
          productId,
          -quantity,
          typeCode,
          noteText,
          null,
          maxDepth: 10,
        );

        String? claimNo;
        int? claimId;

        // 3. ถ้าเป็นของรอเคลมโรงงาน (CLAIM_PENDING) บันทึกลงตาราง stock_claims
        if (typeCode == 'CLAIM_PENDING') {
          final now = DateTime.now();
          final datePrefix =
              '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';

          // ล็อกหาเลขลำดับสูงสุดของวันนี้ป้องกัน race condition
          final seqResult = await _dbService.query(
            "SELECT COALESCE(MAX(CAST(SUBSTRING_INDEX(claim_no, '-', -1) AS UNSIGNED)), 0) AS maxSeq FROM stock_claims WHERE claim_no LIKE :pattern FOR UPDATE;",
            {'pattern': 'CLM-$datePrefix-%'},
          );
          final int nextSeq =
              (int.tryParse(seqResult.first['maxSeq']?.toString() ?? '0') ?? 0) + 1;
          claimNo = 'CLM-$datePrefix-${nextSeq.toString().padLeft(4, '0')}';

          final insertResult = await _dbService.execute(
            '''
            INSERT INTO stock_claims (
              claim_no, branch_id, product_id, product_name, quantity, unit,
              supplier_id, supplier_name, serial_number, reason, status, image_url,
              created_by, created_by_name, created_at
            ) VALUES (
              :claimNo, :branchId, :productId, :productName, :quantity, :unit,
              :supplierId, :supplierName, :serialNumber, :reason, 'PENDING', :imageUrl,
              :createdBy, :createdByName, NOW()
            );
            ''',
            {
              'claimNo': claimNo,
              'branchId': branchId,
              'productId': productId,
              'productName': productName,
              'quantity': quantity,
              'unit': unit,
              'supplierId': supplierId,
              'supplierName': supplierName,
              'serialNumber': serialNumber,
              'reason': reason,
              'imageUrl': imageUrl,
              'createdBy': userId,
              'createdByName': userName,
            },
          );
          claimId = insertResult.lastInsertID.toInt();
        }

        await _dbService.execute('COMMIT;');

        // 4. บันทึกประวัติกิจกรรมและส่งแจ้งเตือน Telegram (Post-Transaction)
        ActivityRepository().log(
          action: 'SPECIAL_STOCK_OUT',
          details:
              'Type: $typeCode, Product: $productName (ID: $productId), Qty: -$quantity $unit, Reason: $reason, ClaimNo: ${claimNo ?? "-"}',
        );

        _notifySpecialStockOut(
          productName: productName,
          quantity: quantity,
          unit: unit,
          typeCode: typeCode,
          reason: reason,
          userName: userName,
          claimNo: claimNo,
        );

        return {
          'success': true,
          'claimNo': claimNo,
          'claimId': claimId,
          'productName': productName,
        };
      } catch (e, stack) {
        try {
          await _dbService.execute('ROLLBACK;');
        } catch (_) {}
        debugPrint('Error in recordSpecialStockOut: $e\n$stack');
        return {'success': false, 'error': 'บันทึกตัดสต็อกไม่สำเร็จ: $e'};
      }
    });
  }

  /// อัปเดตสถานะการเคลม เช่น 'SENT_SUPPLIER' (ส่งโรงงานแล้ว) หรือ 'CANCELLED' (ยกเลิก)
  Future<bool> updateClaimStatus({
    required int claimId,
    required String status,
    String? note,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final res = await _dbService.execute(
        '''
        UPDATE stock_claims 
        SET status = :status, 
            resolved_note = IFNULL(:note, resolved_note),
            updated_at = NOW()
        WHERE id = :id;
        ''',
        {
          'id': claimId,
          'status': status,
          'note': note,
        },
      );
      return res.affectedRows.toInt() > 0;
    } catch (e) {
      debugPrint('Error updating claim status: $e');
      return false;
    }
  }

  /// ปิดงานเคลม:
  /// - 'RESOLVED_REPLACED': ได้ของใหม่มาเปลี่ยน -> บวกสต็อกกลับเข้าคลัง (+quantity) อัตโนมัติ!
  /// - 'RESOLVED_REFUNDED': คืนเป็นเงิน/ใบลดหนี้ -> สต็อกไม่ขยับ
  /// - 'REJECTED': เคลมไม่ได้ -> สต็อกไม่ขยับ (หรือถ้าโอนเป็นชำรุดเสียหาย ให้บันทึก note)
  Future<Map<String, dynamic>> resolveClaim({
    required int claimId,
    required String resolutionType, // 'RESOLVED_REPLACED', 'RESOLVED_REFUNDED', 'REJECTED'
    int? resolvedBy,
    String? resolvedByName,
    String? resolvedNote,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    if (!_dbService.isConnected()) {
      return {'success': false, 'error': 'ไม่สามารถเชื่อมต่อฐานข้อมูลได้'};
    }

    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');

      try {
        final claimRows = await _dbService.query(
          'SELECT * FROM stock_claims WHERE id = :id FOR UPDATE;',
          {'id': claimId},
        );

        if (claimRows.isEmpty) {
          await _dbService.execute('ROLLBACK;');
          return {'success': false, 'error': 'ไม่พบใบเคลม #$claimId'};
        }

        final claim = claimRows.first;
        final currentStatus = claim['status']?.toString();
        if (currentStatus == 'RESOLVED_REPLACED' ||
            currentStatus == 'RESOLVED_REFUNDED' ||
            currentStatus == 'CANCELLED') {
          await _dbService.execute('ROLLBACK;');
          return {'success': false, 'error': 'ใบเคลมนี้ถูกปิดรายการไปแล้ว ($currentStatus)'};
        }

        final int productId = int.tryParse(claim['product_id'].toString()) ?? 0;
        final double quantity = double.tryParse(claim['quantity'].toString()) ?? 1.0;
        final String claimNo = claim['claim_no']?.toString() ?? '';
        final String productName = claim['product_name']?.toString() ?? '';

        // 1. ถ้าได้ของใหม่มาเปลี่ยน (RESOLVED_REPLACED) -> บวกสต็อกกลับเข้าคลัง (+quantity)
        if (resolutionType == 'RESOLVED_REPLACED') {
          final note = 'เคลมสำเร็จ ได้ของใหม่ทดแทน ($claimNo) ${resolvedNote ?? ""}';
          await _adjustRecursive(
            productId,
            quantity, // ค่าบวก เพิ่มสต็อกกลับ
            'CLAIM_RESOLVED',
            note,
            null,
            maxDepth: 10,
          );
        }

        // 2. อัปเดตสถานะในตาราง stock_claims
        await _dbService.execute(
          '''
          UPDATE stock_claims 
          SET status = :status,
              resolved_by = :resolvedBy,
              resolved_by_name = :resolvedByName,
              resolved_at = NOW(),
              resolved_note = :resolvedNote,
              updated_at = NOW()
          WHERE id = :id;
          ''',
          {
            'id': claimId,
            'status': resolutionType,
            'resolvedBy': resolvedBy,
            'resolvedByName': resolvedByName,
            'resolvedNote': resolvedNote,
          },
        );

        await _dbService.execute('COMMIT;');

        ActivityRepository().log(
          action: 'RESOLVE_CLAIM',
          details:
              'ClaimNo: $claimNo, Resolution: $resolutionType, Product: $productName, Qty: $quantity, By: ${resolvedByName ?? "-"}',
        );

        return {'success': true};
      } catch (e, stack) {
        try {
          await _dbService.execute('ROLLBACK;');
        } catch (_) {}
        debugPrint('Error in resolveClaim: $e\n$stack');
        return {'success': false, 'error': 'ปิดงานเคลมไม่สำเร็จ: $e'};
      }
    });
  }

  /// ยกเลิกใบเคลมและคืนสต็อกกลับเข้าคลังแบบ Atomic Transaction
  Future<Map<String, dynamic>> cancelClaim({
    required int claimId,
    int? cancelledBy,
    String? cancelledByName,
    String? cancelReason,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    if (!_dbService.isConnected()) {
      return {'success': false, 'error': 'ไม่สามารถเชื่อมต่อฐานข้อมูลได้'};
    }

    return await _dbService.runExclusiveTransaction(() async {
      await _dbService.execute('START TRANSACTION;');

      try {
        final claimRows = await _dbService.query(
          'SELECT * FROM stock_claims WHERE id = :id FOR UPDATE;',
          {'id': claimId},
        );

        if (claimRows.isEmpty) {
          await _dbService.execute('ROLLBACK;');
          return {'success': false, 'error': 'ไม่พบใบเคลม #$claimId'};
        }

        final claim = claimRows.first;
        final currentStatus = claim['status']?.toString();
        if (currentStatus != 'PENDING' && currentStatus != 'SENT_SUPPLIER') {
          await _dbService.execute('ROLLBACK;');
          return {
            'success': false,
            'error': 'ไม่สามารถยกเลิกได้ (สถานะปัจจุบัน: $currentStatus)',
          };
        }

        final int productId = int.tryParse(claim['product_id'].toString()) ?? 0;
        final double quantity =
            double.tryParse(claim['quantity'].toString()) ?? 1.0;
        final String claimNo = claim['claim_no']?.toString() ?? '';
        final String productName = claim['product_name']?.toString() ?? '';
        final String cleanReason = cancelReason?.trim() ?? '';

        // คืนสต็อกกลับเข้าคลัง (+quantity)
        final note =
            'ยกเลิกใบเคลม ($claimNo)${cleanReason.isNotEmpty ? ': $cleanReason' : ''}';
        await _adjustRecursive(
          productId,
          quantity,
          'CLAIM_CANCELLED',
          note,
          null,
          maxDepth: 10,
        );

        await _dbService.execute(
          '''
          UPDATE stock_claims
          SET status = 'CANCELLED',
              resolved_by = :cancelledBy,
              resolved_by_name = :cancelledByName,
              resolved_at = NOW(),
              resolved_note = :cancelReason,
              updated_at = NOW()
          WHERE id = :id;
          ''',
          {
            'id': claimId,
            'cancelledBy': cancelledBy,
            'cancelledByName': cancelledByName,
            'cancelReason': cleanReason.isNotEmpty ? cleanReason : 'ยกเลิกใบเคลม',
          },
        );

        await _dbService.execute('COMMIT;');

        ActivityRepository().log(
          action: 'CANCEL_CLAIM',
          details:
              'ClaimNo: $claimNo, Product: $productName, Qty: +$quantity, Reason: $cleanReason, By: ${cancelledByName ?? "-"}',
        );

        return {'success': true};
      } catch (e, stack) {
        try {
          await _dbService.execute('ROLLBACK;');
        } catch (_) {}
        debugPrint('Error in cancelClaim: $e\n$stack');
        return {'success': false, 'error': 'ยกเลิกใบเคลมไม่สำเร็จ: $e'};
      }
    });
  }

  /// ดึงรายการของรอเคลม (Stock Claims)
  Future<List<Map<String, dynamic>>> getStockClaims({
    String? status,
    String? search,
    int limit = 100,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    if (!_dbService.isConnected()) return [];

    try {
      final List<String> conditions = [];
      final Map<String, dynamic> params = {'limit': limit};

      if (status != null && status.isNotEmpty && status != 'ALL') {
        conditions.add('status = :status');
        params['status'] = status;
      }

      if (search != null && search.trim().isNotEmpty) {
        conditions.add(
            '(product_name LIKE :search OR claim_no LIKE :search OR serial_number LIKE :search OR supplier_name LIKE :search)');
        params['search'] = '%${search.trim()}%';
      }

      final String whereClause =
          conditions.isNotEmpty ? 'WHERE ${conditions.join(' AND ')}' : '';

      final sql = '''
        SELECT * FROM stock_claims 
        $whereClause 
        ORDER BY created_at DESC 
        LIMIT :limit;
      ''';

      return await _dbService.query(sql, params);
    } catch (e) {
      debugPrint('Error getting stock claims: $e');
      return [];
    }
  }

  /// ดึงประวัติการตัดสต็อกพิเศษจาก stockledger พร้อมราคาทุนและตัวกรอง
  Future<List<Map<String, dynamic>>> getSpecialStockHistory({
    String? typeFilter,
    String? search,
    bool onlyWithExpense = false,
    int limit = 200,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    if (!_dbService.isConnected()) return [];

    try {
      final List<String> conditions = [];
      final Map<String, dynamic> params = {'limit': limit};

      if (typeFilter != null &&
          typeFilter.isNotEmpty &&
          typeFilter != 'ALL') {
        conditions.add('sl.transactionType = :typeFilter');
        params['typeFilter'] = typeFilter;
      } else {
        conditions.add(
            "sl.transactionType IN ('USE_INTERNAL', 'DAMAGE_LOSS', 'CLAIM_PENDING', 'CLAIM_RESOLVED')");
      }

      if (onlyWithExpense) {
        conditions.add("sl.note LIKE '%[มีค่าใช้จ่าย%'");
      }

      if (search != null && search.trim().isNotEmpty) {
        conditions.add(
            '(p.name LIKE :search OR sl.note LIKE :search)');
        params['search'] = '%${search.trim()}%';
      }

      final whereClause = 'WHERE ${conditions.join(' AND ')}';
      final sql = '''
        SELECT sl.*, 
               COALESCE(p.name, CONCAT('สินค้า #', sl.productId)) AS productName,
               COALESCE(p.costPrice, 0) AS costPrice
        FROM stockledger sl
        LEFT JOIN product p ON sl.productId = p.id
        $whereClause
        ORDER BY sl.createdAt DESC
        LIMIT :limit;
      ''';

      return await _dbService.query(sql, params);
    } catch (e) {
      debugPrint('Error getting special stock history: $e');
      return [];
    }
  }

  /// อัปเดตหมายเหตุ / บันทึกค่าใช้จ่ายเพิ่มเติมย้อนหลังใน stockledger
  Future<bool> updateSpecialStockLedgerNote({
    required int ledgerId,
    required String note,
  }) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final res = await _dbService.execute(
        'UPDATE stockledger SET note = :note WHERE id = :id;',
        {'id': ledgerId, 'note': note},
      );
      return res.affectedRows.toInt() > 0;
    } catch (e) {
      debugPrint('Error updating stockledger note: $e');
      return false;
    }
  }

  /// แจ้งเตือน Telegram เมื่อมีการตัดสต็อกพิเศษ
  void _notifySpecialStockOut({
    required String productName,
    required double quantity,
    required String unit,
    required String typeCode,
    required String reason,
    String? userName,
    String? claimNo,
  }) {
    Future.microtask(() async {
      try {
        final telegram = TelegramService();
        String emoji = '📦';
        String title = 'ตัดสต็อกพิเศษ';

        if (typeCode == 'USE_INTERNAL') {
          emoji = '🏢';
          title = 'เบิกใช้เองในร้าน (Store Use)';
        } else if (typeCode == 'DAMAGE_LOSS') {
          emoji = '⚠️';
          title = 'ของชำรุดเสียหาย (Damage Loss)';
        } else if (typeCode == 'CLAIM_PENDING') {
          emoji = '🔧';
          title = 'ของรอเคลมโรงงาน (Claim Pending)';
        }

        final msg = '$emoji *$title*\n'
            '━━━━━━━━━━━━━━━━━━\n'
            'สินค้า: $productName\n'
            'จำนวนตัดออก: -$quantity $unit\n'
            'สาเหตุ: $reason\n'
            'ผู้ทำรายการ: ${userName ?? "แคชเชียร์"}\n'
            '${claimNo != null ? "เลขที่เคลม: $claimNo\n" : ""}'
            'เวลา: ${DateTime.now().toString().substring(0, 19)}\n'
            '━━━━━━━━━━━━━━━━━━';

        telegram.sendMessage(msg);
      } catch (_) {}
    });
  }
}
