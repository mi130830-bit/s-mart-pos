part of '../product_repository.dart';

extension ProductRepositoryTrash on ProductRepository {
  Future<bool> deleteProduct(int id, {String reason = ''}) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      String productName = 'Unknown';
      try {
        final p = await getProductById(id);
        if (p != null) productName = p.name;
      } catch (_) {}

      await _dbService.execute(
        'UPDATE product SET isActive = 0, deleteReason = :reason, deletedAt = NOW() WHERE id = :id',
        {'id': id, 'reason': reason},
      );

      await _isar.writeTxn(() async {
        await _isar.productCollections.filter().remoteIdEqualTo(id).deleteAll();
      });

      await _activityRepo.log(
          action: 'DELETE_PRODUCT',
          details: 'ลบสินค้า ID: $id (Soft Delete) สาเหตุ: $reason');

      if (await TelegramService()
          .shouldNotify(TelegramService.keyNotifyDeleteProduct)) {
        TelegramService().sendEvent('delete_product', data: {
          'productName': productName,
          'productId': id,
          'reason': reason,
        });
      }

      return true;
    } catch (e) {
      debugPrint('Error deleting product: $e');
      return false;
    }
  }

  Future<bool> restoreProduct(int id, {int? userId}) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final result = await _dbService.execute(
        'UPDATE product SET isActive = 1, deletedAt = NULL, deleteReason = NULL WHERE id = :id AND isActive = 0 AND deletedAt IS NOT NULL',
        {'id': id},
      );
      if (result.affectedRows == BigInt.zero) return false;

      await _activityRepo.log(
          userId: userId, action: 'RESTORE_PRODUCT', details: 'กู้คืนสินค้า ID: $id');

      try {
        final p = await getProductById(id);
        if (p != null) await _saveToIsar(p);
      } catch (e) {
        debugPrint('Product restored in MySQL; local cache refresh pending: $e');
      }

      return true;
    } catch (e) {
      debugPrint('Error restoring product: $e');
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> getDeletedProducts() async {
    try {
      return await loadDeletedProducts();
    } catch (e) {
      debugPrint('Error fetching deleted products: $e');
      return [];
    }
  }

  Future<List<Map<String, dynamic>>> loadDeletedProducts({bool includeOlder = false}) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    final sql = '''
         SELECT * FROM product 
         WHERE isActive = 0 
           AND deletedAt IS NOT NULL 
           ${includeOlder ? '' : 'AND deletedAt >= DATE_SUB(NOW(), INTERVAL 15 DAY)'}
         ORDER BY deletedAt DESC
       ''';
    return await _dbService.query(sql);
  }

  Future<void> cleanOldDeletedProducts() async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final sql = '''
        DELETE FROM product 
        WHERE isActive = 0 
          AND deletedAt < DATE_SUB(NOW(), INTERVAL 15 DAY)
          AND id NOT IN (SELECT DISTINCT productId FROM stockledger)
          AND id NOT IN (SELECT DISTINCT productId FROM orderitem)
      ''';
      final res = await _dbService.execute(sql);
      if (res.affectedRows.toInt() > 0) {
        debugPrint(
            '🧹 Auto-Cleaned ${res.affectedRows} old products (Unused ones only).');
        await _activityRepo.log(
            action: 'AUTO_CLEAN',
            details:
                'ลบสินค้าถาวร ${res.affectedRows} รายการ (เฉพาะที่ไม่ถูกใช้งาน)');
      }
    } catch (e) {
      debugPrint('Error auto-cleaning products: $e');
    }
  }
}
