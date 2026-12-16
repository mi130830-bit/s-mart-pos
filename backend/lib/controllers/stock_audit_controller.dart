import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import '../middlewares/role_middleware.dart';
import '../services/image_storage_service.dart';
import '../services/linked_stock_service.dart';

class StockAuditController {
  Router get router {
    final router = Router();
    final auditApproverGuard = requireRoles({
      'admin',
      'owner',
      'manager',
      'cashier',
    });

    // 1. Overall Summary Statistics
    router.get('/summary', _getSummary);

    // 2. Category list with progress
    router.get('/categories', _getCategories);

    // 3. Items list with filtering
    router.get('/items', _getItems);

    // 4. Submit audit for single item (from staff)
    router.post('/submit-item', _submitItemAudit);

    // 5. Upload evidence photo (ป.79/2541)
    router.post('/upload-photo', _uploadPhoto);

    // 6. Approve audit and sync to live POS stock (Admin / Cashier)
    router.post('/approve', auditApproverGuard(_approveAudit));

    // 7. Report data for A4 Print / PDF (Admin / Cashier)
    router.get('/report-data', auditApproverGuard(_getReportData));

    return router;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 1. GET /api/v1/stock-audit/summary
  // ─────────────────────────────────────────────────────────────────────────
  Future<Response> _getSummary(Request req) async {
    try {
      final conn = await DbConfig().connection;
      final batch = req.url.queryParameters['batch'] ?? '2026_TRANSITION_SME';

      final res = await conn.execute(
        '''
        SELECT 
          COUNT(*) as total_items,
          COALESCE(ROUND(SUM(systemStock * costPrice), 2), 0.0) as total_system_cost,
          COALESCE(SUM(CASE WHEN auditStatus != 'PENDING' THEN 1 ELSE 0 END), 0) as checked_count,
          COALESCE(SUM(CASE WHEN auditStatus = 'PENDING' THEN 1 ELSE 0 END), 0) as pending_count,
          COALESCE(SUM(CASE WHEN auditStatus = 'GHOST_ZERO' THEN 1 ELSE 0 END), 0) as ghost_zero_count,
          COALESCE(SUM(CASE WHEN auditStatus = 'COUNTED' THEN 1 ELSE 0 END), 0) as counted_count,
          COALESCE(SUM(CASE WHEN auditStatus = 'DAMAGED' THEN 1 ELSE 0 END), 0) as damaged_count,
          COALESCE(SUM(CASE WHEN isApproved = 1 THEN 1 ELSE 0 END), 0) as approved_count,
          COALESCE(ROUND(SUM(CASE WHEN auditStatus = 'GHOST_ZERO' THEN systemStock * costPrice ELSE 0 END), 2), 0.0) as ghost_cost_written_off,
          COALESCE(ROUND(SUM(CASE WHEN auditStatus = 'COUNTED' THEN actualStock * costPrice ELSE 0 END), 2), 0.0) as actual_cost_retained
        FROM stock_audit_checklist
        WHERE batchName = :batch
        ''',
        {'batch': batch},
      );

      final row = res.rows.first.assoc();
      final total = int.tryParse(row['total_items']?.toString() ?? '0') ?? 0;
      final checked =
          int.tryParse(row['checked_count']?.toString() ?? '0') ?? 0;
      final double progress = total > 0 ? (checked / total) * 100 : 0.0;

      return Response.ok(
        jsonEncode({
          'success': true,
          'totalItems': total,
          'totalSystemCost':
              double.tryParse(row['total_system_cost']?.toString() ?? '0') ??
                  0.0,
          'checkedCount': checked,
          'pendingCount':
              int.tryParse(row['pending_count']?.toString() ?? '0') ?? 0,
          'ghostZeroCount':
              int.tryParse(row['ghost_zero_count']?.toString() ?? '0') ?? 0,
          'countedCount':
              int.tryParse(row['counted_count']?.toString() ?? '0') ?? 0,
          'damagedCount':
              int.tryParse(row['damaged_count']?.toString() ?? '0') ?? 0,
          'approvedCount':
              int.tryParse(row['approved_count']?.toString() ?? '0') ?? 0,
          'ghostCostWrittenOff':
              double.tryParse(
                    row['ghost_cost_written_off']?.toString() ?? '0',
                  ) ??
                  0.0,
          'actualCostRetained':
              double.tryParse(
                    row['actual_cost_retained']?.toString() ?? '0',
                  ) ??
                  0.0,
          'progressPercent': double.parse(progress.toStringAsFixed(1)),
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln('❌ [StockAuditController/_getSummary] Error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'error': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 2. GET /api/v1/stock-audit/categories
  // ─────────────────────────────────────────────────────────────────────────
  Future<Response> _getCategories(Request req) async {
    try {
      final conn = await DbConfig().connection;
      final batch = req.url.queryParameters['batch'] ?? '2026_TRANSITION_SME';

      final res = await conn.execute(
        '''
        SELECT 
          COALESCE(pt.name, sac.categoryName, 'ทั่วไป') as categoryName,
          COUNT(*) as total_items,
          COALESCE(SUM(CASE WHEN sac.auditStatus != 'PENDING' THEN 1 ELSE 0 END), 0) as checked_items,
          COALESCE(SUM(CASE WHEN sac.auditStatus = 'PENDING' THEN 1 ELSE 0 END), 0) as pending_items,
          COALESCE(ROUND(SUM(sac.systemStock * sac.costPrice), 2), 0.0) as total_cost,
          COALESCE(SUM(CASE WHEN sac.isApproved = 1 THEN 1 ELSE 0 END), 0) as approved_items
        FROM stock_audit_checklist sac
        LEFT JOIN product p ON p.id = sac.productId
        LEFT JOIN product_type pt ON pt.id = p.productType
        WHERE sac.batchName = :batch
        GROUP BY COALESCE(pt.name, sac.categoryName, 'ทั่วไป')
        ORDER BY total_cost DESC
        ''',
        {'batch': batch},
      );

      final List<Map<String, dynamic>> categories = [];
      for (final r in res.rows) {
        final a = r.assoc();
        final int tot = int.tryParse(a['total_items']?.toString() ?? '0') ?? 0;
        final int chk =
            int.tryParse(a['checked_items']?.toString() ?? '0') ?? 0;
        final double pct = tot > 0 ? (chk / tot) * 100 : 0.0;

        categories.add({
          'categoryName': a['categoryName']?.toString() ?? 'ไม่ระบุหมวด',
          'totalItems': tot,
          'checkedItems': chk,
          'pendingItems':
              int.tryParse(a['pending_items']?.toString() ?? '0') ?? 0,
          'approvedItems':
              int.tryParse(a['approved_items']?.toString() ?? '0') ?? 0,
          'totalCost':
              double.tryParse(a['total_cost']?.toString() ?? '0') ?? 0.0,
          'progressPercent': double.parse(pct.toStringAsFixed(1)),
        });
      }

      return Response.ok(
        jsonEncode({'success': true, 'categories': categories}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln('❌ [StockAuditController/_getCategories] Error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'error': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 3. GET /api/v1/stock-audit/items
  // ─────────────────────────────────────────────────────────────────────────
  Future<Response> _getItems(Request req) async {
    try {
      final conn = await DbConfig().connection;
      final qp = req.url.queryParameters;
      final batch = qp['batch'] ?? '2026_TRANSITION_SME';
      final category = qp['category'];
      final status = qp['status'] ?? 'ALL'; // ALL, PENDING, CHECKED
      final search = qp['search']?.trim() ?? '';
      final limit = int.tryParse(qp['limit'] ?? '100') ?? 100;
      final offset = int.tryParse(qp['offset'] ?? '0') ?? 0;

      final whereClauses = <String>['sac.batchName = :batch'];
      final params = <String, dynamic>{'batch': batch};

      if (category != null && category.isNotEmpty) {
        whereClauses.add("COALESCE(pt.name, sac.categoryName, 'ทั่วไป') = :category");
        params['category'] = category;
      }

      if (status == 'PENDING') {
        whereClauses.add("sac.auditStatus = 'PENDING'");
      } else if (status == 'CHECKED') {
        whereClauses.add("sac.auditStatus != 'PENDING'");
      } else if (status == 'GHOST_ZERO' ||
          status == 'COUNTED' ||
          status == 'DAMAGED') {
        whereClauses.add('sac.auditStatus = :status');
        params['status'] = status;
      }

      if (search.isNotEmpty) {
        whereClauses.add(
          '(COALESCE(p.name, sac.productName) LIKE :search OR COALESCE(p.barcode, sac.barcode) LIKE :search OR sac.productId = :searchId)',
        );
        params['search'] = '%$search%';
        params['searchId'] = int.tryParse(search) ?? -1;
      }

      final whereSql = whereClauses.join(' AND ');
      const fromJoinSql = '''
        FROM stock_audit_checklist sac
        LEFT JOIN product p ON p.id = sac.productId
        LEFT JOIN product_type pt ON pt.id = p.productType
      ''';

      final countRes = await conn.execute(
        'SELECT COUNT(*) as count $fromJoinSql WHERE $whereSql',
        params,
      );
      final int totalCount =
          int.tryParse(
            countRes.rows.first.assoc()['count']?.toString() ?? '0',
          ) ??
          0;

      final sql = '''
        SELECT 
          sac.id, sac.productId,
          COALESCE(p.barcode, sac.barcode) as barcode,
          COALESCE(p.name, sac.productName) as productName,
          COALESCE(pt.name, sac.categoryName, 'ทั่วไป') as categoryName,
          sac.unitName,
          sac.systemStock, sac.costPrice, sac.retailPrice, sac.movementStatus,
          sac.actualStock, sac.auditStatus, sac.countedBy, sac.countedAt, sac.photoUrl, sac.notes,
          sac.isApproved, sac.approvedBy, sac.approvedAt
        $fromJoinSql
        WHERE $whereSql
        ORDER BY 
          CASE WHEN sac.auditStatus = 'PENDING' THEN 1 ELSE 2 END,
          (sac.systemStock * sac.costPrice) DESC
        LIMIT $limit OFFSET $offset
      ''';

      final res = await conn.execute(sql, params);

      final List<Map<String, dynamic>> items = [];
      for (final r in res.rows) {
        final a = r.assoc();
        items.add({
          'id': int.parse(a['id']!.toString()),
          'productId': int.parse(a['productId']!.toString()),
          'barcode': a['barcode']?.toString() ?? '',
          'productName': a['productName']?.toString() ?? '',
          'categoryName': a['categoryName']?.toString() ?? 'ไม่ระบุหมวด',
          'unitName': a['unitName']?.toString() ?? 'ชิ้น',
          'systemStock':
              double.tryParse(a['systemStock']?.toString() ?? '0') ?? 0.0,
          'costPrice':
              double.tryParse(a['costPrice']?.toString() ?? '0') ?? 0.0,
          'retailPrice':
              double.tryParse(a['retailPrice']?.toString() ?? '0') ?? 0.0,
          'movementStatus': a['movementStatus']?.toString() ?? '',
          'actualStock': a['actualStock'] != null
              ? double.tryParse(a['actualStock'].toString())
              : null,
          'auditStatus': a['auditStatus']?.toString() ?? 'PENDING',
          'countedBy': a['countedBy']?.toString(),
          'countedAt': a['countedAt']?.toString(),
          'photoUrl': a['photoUrl']?.toString(),
          'notes': a['notes']?.toString(),
          'isApproved': (a['isApproved']?.toString() ?? '0') == '1',
          'approvedBy': a['approvedBy']?.toString(),
          'approvedAt': a['approvedAt']?.toString(),
        });
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'total': totalCount,
          'limit': limit,
          'offset': offset,
          'items': items,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln('❌ [StockAuditController/_getItems] Error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'error': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 4. POST /api/v1/stock-audit/submit-item
  // ─────────────────────────────────────────────────────────────────────────
  Future<Response> _submitItemAudit(Request req) async {
    try {
      final bodyStr = await req.readAsString();
      final Map<String, dynamic> data = jsonDecode(bodyStr);

      final int? id = int.tryParse(data['id']?.toString() ?? '');
      final String status = data['auditStatus']?.toString() ?? '';
      final double? actualStock =
          data['actualStock'] != null
              ? double.tryParse(data['actualStock'].toString())
              : (status == 'GHOST_ZERO' ? 0.0 : null);
      final String? photoUrl = data['photoUrl']?.toString();
      final String? notes = data['notes']?.toString();
      final String countedBy = data['countedBy']?.toString() ?? 'S-Link Staff';

      if (id == null || status.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({
            'success': false,
            'message': 'Missing required fields: id or auditStatus',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final conn = await DbConfig().connection;
      await conn.execute(
        '''
        UPDATE stock_audit_checklist
        SET 
          actualStock = :actualStock,
          auditStatus = :status,
          photoUrl = :photoUrl,
          notes = :notes,
          countedBy = :countedBy,
          countedAt = NOW()
        WHERE id = :id
        ''',
        {
          'id': id,
          'actualStock': actualStock ?? 0.0,
          'status': status,
          'photoUrl': photoUrl,
          'notes': notes,
          'countedBy': countedBy,
        },
      );

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Audit result saved successfully',
          'id': id,
          'status': status,
          'actualStock': actualStock ?? 0.0,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln(
        '❌ [StockAuditController/_submitItemAudit] Error: $e\n$st',
      );
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'error': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 5. POST /api/v1/stock-audit/upload-photo (ป.79/2541 Proof)
  // ─────────────────────────────────────────────────────────────────────────
  Future<Response> _uploadPhoto(Request req) async {
    try {
      final bodyStr = await req.readAsString();
      final Map<String, dynamic> data = jsonDecode(bodyStr);
      final String imageBase64 = data['image']?.toString() ?? '';

      final fileName =
          'audit_${DateTime.now().millisecondsSinceEpoch}_${ImageStorageService.randomSuffix()}.jpg';
      final saved = await ImageStorageService.saveBase64Image(
        rawEncoded: imageBase64,
        subDir: 'bills/proofs',
        fileName: fileName,
        emptyMessage: 'Missing base64 image data',
      );

      return Response.ok(
        jsonEncode({
          'success': true,
          'url': saved.relativeUrl,
          'filename': saved.fileName,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } on ImageUploadException catch (e) {
      return Response(
        e.statusCode,
        body: jsonEncode({'success': false, 'message': e.message}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln('❌ [StockAuditController/_uploadPhoto] Error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'error': 'Image upload failed'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 6. POST /api/v1/stock-audit/approve (Admin Review & POS Sync)
  // ─────────────────────────────────────────────────────────────────────────
  Future<Response> _approveAudit(Request req) async {
    try {
      final bodyStr = await req.readAsString();
      final Map<String, dynamic> data = jsonDecode(bodyStr);

      final String? category = data['categoryName']?.toString();
      final List<dynamic>? itemIds = data['itemIds'] as List<dynamic>?;
      final String approvedBy =
          data['approvedBy']?.toString() ?? 'พี่ติ (Admin)';
      final String batch = data['batch']?.toString() ?? '2026_TRANSITION_SME';

      final conn = await DbConfig().connection;

      final whereClauses = <String>[
        'sac.batchName = :batch',
        "sac.auditStatus IN ('GHOST_ZERO', 'COUNTED', 'DAMAGED')",
        'sac.isApproved = 0',
      ];
      final params = <String, dynamic>{'batch': batch};

      if (category != null && category.isNotEmpty) {
        whereClauses.add("COALESCE(pt.name, sac.categoryName, 'ทั่วไป') = :category");
        params['category'] = category;
      }

      if (itemIds != null && itemIds.isNotEmpty) {
        final idsList = itemIds.map((e) => int.parse(e.toString())).join(',');
        whereClauses.add('sac.id IN ($idsList)');
      }

      final sql = '''
        SELECT sac.id, sac.productId, sac.productName, sac.systemStock, sac.actualStock, sac.costPrice, sac.auditStatus, sac.countedBy
        FROM stock_audit_checklist sac
        LEFT JOIN product p ON p.id = sac.productId
        LEFT JOIN product_type pt ON pt.id = p.productType
        WHERE ${whereClauses.join(' AND ')}
      ''';

      final res = await conn.execute(sql, params);
      if (res.rows.isEmpty) {
        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'No pending audited items found to approve',
            'updatedCount': 0,
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      int successCount = 0;
      await conn.execute('START TRANSACTION');

      try {
        for (final r in res.rows) {
          final a = r.assoc();
          final int checklistId = int.parse(a['id']!.toString());
          final int productId = int.parse(a['productId']!.toString());
          final double actualStock =
              double.tryParse(a['actualStock']?.toString() ?? '0') ?? 0.0;
          final String auditStatus = a['auditStatus']?.toString() ?? 'COUNTED';
          final String countedBy = a['countedBy']?.toString() ?? 'Staff';

          final String note =
              '[SME Transition Audit] Status: $auditStatus | Counted by: $countedBy | Approved by: $approvedBy';

          // Call LinkedStockService to update stockQuantity and write stockledger
          final adjResult = await LinkedStockService.adjustStockToExact(
            conn,
            productId: productId,
            actualQty: actualStock,
            note: note,
            user: approvedBy,
          );

          if (adjResult['success'] == true) {
            await conn.execute(
              '''
              UPDATE stock_audit_checklist
              SET isApproved = 1, approvedBy = :approvedBy, approvedAt = NOW()
              WHERE id = :id
              ''',
              {'id': checklistId, 'approvedBy': approvedBy},
            );
            successCount++;
          }
        }

        await conn.execute('COMMIT');

        return Response.ok(
          jsonEncode({
            'success': true,
            'message':
                'Successfully approved and synced $successCount items to POS',
            'updatedCount': successCount,
          }),
          headers: {'Content-Type': 'application/json'},
        );
      } catch (e) {
        await conn.execute('ROLLBACK');
        rethrow;
      }
    } catch (e, st) {
      stderr.writeln('❌ [StockAuditController/_approveAudit] Error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'error': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 7. GET /api/v1/stock-audit/report-data (For A4 PDF Sheet)
  // ─────────────────────────────────────────────────────────────────────────
  Future<Response> _getReportData(Request req) async {
    try {
      final conn = await DbConfig().connection;
      final qp = req.url.queryParameters;
      final batch = qp['batch'] ?? '2026_TRANSITION_SME';
      final category = qp['category'];

      final whereClauses = <String>['sac.batchName = :batch'];
      final params = <String, dynamic>{'batch': batch};

      if (category != null && category.isNotEmpty) {
        whereClauses.add("COALESCE(pt.name, sac.categoryName, 'ทั่วไป') = :category");
        params['category'] = category;
      }

      final sql = '''
        SELECT 
          sac.id, sac.productId,
          COALESCE(p.barcode, sac.barcode) as barcode,
          COALESCE(p.name, sac.productName) as productName,
          COALESCE(pt.name, sac.categoryName, 'ทั่วไป') as categoryName,
          sac.unitName,
          sac.systemStock, sac.actualStock, sac.costPrice, sac.auditStatus,
          sac.countedBy, sac.countedAt, sac.isApproved, sac.approvedBy, sac.approvedAt, sac.notes
        FROM stock_audit_checklist sac
        LEFT JOIN product p ON p.id = sac.productId
        LEFT JOIN product_type pt ON pt.id = p.productType
        WHERE ${whereClauses.join(' AND ')}
        ORDER BY COALESCE(pt.name, sac.categoryName, 'ทั่วไป'), (sac.systemStock * sac.costPrice) DESC
      ''';

      final res = await conn.execute(sql, params);

      final List<Map<String, dynamic>> items = [];
      final Set<String> countedBySet = {};
      double totalSystemCost = 0.0;
      double totalActualCost = 0.0;
      double totalDiffCost = 0.0;

      for (final r in res.rows) {
        final a = r.assoc();
        final double sysStock =
            double.tryParse(a['systemStock']?.toString() ?? '0') ?? 0.0;
        final double? actStock =
            a['actualStock'] != null
                ? double.tryParse(a['actualStock'].toString())
                : null;
        final double cost =
            double.tryParse(a['costPrice']?.toString() ?? '0') ?? 0.0;

        final double effectiveActStock = actStock ?? 0.0;
        final double diffStock = effectiveActStock - sysStock;
        final double diffCost = diffStock * cost;

        totalSystemCost += (sysStock * cost);
        if (actStock != null) {
          totalActualCost += (effectiveActStock * cost);
          totalDiffCost += diffCost;
        }

        final countedBy = a['countedBy']?.toString();
        if (countedBy != null && countedBy.isNotEmpty) {
          countedBySet.add(countedBy);
        }

        items.add({
          'id': int.parse(a['id']!.toString()),
          'productId': int.parse(a['productId']!.toString()),
          'barcode': a['barcode']?.toString() ?? '',
          'productName': a['productName']?.toString() ?? '',
          'categoryName': a['categoryName']?.toString() ?? 'ไม่ระบุหมวด',
          'unitName': a['unitName']?.toString() ?? 'ชิ้น',
          'systemStock': sysStock,
          'actualStock': actStock,
          'diffStock': diffStock,
          'costPrice': cost,
          'diffCostValue': double.parse(diffCost.toStringAsFixed(2)),
          'auditStatus': a['auditStatus']?.toString() ?? 'PENDING',
          'countedBy': countedBy,
          'countedAt': a['countedAt']?.toString(),
          'isApproved': (a['isApproved']?.toString() ?? '0') == '1',
          'approvedBy': a['approvedBy']?.toString(),
          'approvedAt': a['approvedAt']?.toString(),
        });
      }

      return Response.ok(
        jsonEncode({
          'success': true,
          'storeName': 'ร้าน ส.บริการ ท่าข้าม',
          'reportTitle':
              'ใบรายงานผลการตรวจนับสินค้าคงเหลือ (Stock Count Audit Sheet)',
          'objective':
              'การปรับลดสต็อกสินค้าไม่เคลื่อนไหว เพื่อโอนย้ายเข้า บริษัท ส.บริการ ท่าข้าม จำกัด (SME)',
          'categoryFilter': category ?? 'ทุกหมวดหมู่',
          'printDate': DateTime.now().toIso8601String(),
          'totalItems': items.length,
          'totalSystemCost': double.parse(totalSystemCost.toStringAsFixed(2)),
          'totalActualCost': double.parse(totalActualCost.toStringAsFixed(2)),
          'totalDiffCost': double.parse(totalDiffCost.toStringAsFixed(2)),
          'countedByList': countedBySet.toList(),
          'approvedBy': 'นายมิติ (กรรมการผู้จัดการ)',
          'items': items,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln(
        '❌ [StockAuditController/_getReportData] Error: $e\n$st',
      );
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'error': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }
}
