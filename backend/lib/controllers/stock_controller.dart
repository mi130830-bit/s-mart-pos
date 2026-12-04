import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import '../services/linked_stock_service.dart';
import '../services/shortage_auto_resolve_service.dart';

class StockController {
  Router get router {
    final router = Router();
    // POST /api/v1/stock/adjust
    router.post('/adjust', _handleStockAdjustment);
    // POST /api/v1/stock/increase
    router.post('/increase', _handleStockIncrease);
    return router;
  }

  // POST /api/v1/stock/adjust
  // Body: { "productId": 123, "quantity": 50, "note": "Checked via S-Link App", "user": "Driver1" }
  Future<Response> _handleStockAdjustment(Request request) async {
    try {
      final payload = await request.readAsString();
      final Map<String, dynamic> data = jsonDecode(payload);

      final int? productId = data['productId']; // or handle barcode if passed
      final double? actualQty = double.tryParse(data['quantity'].toString());
      final String note = data['note'] ?? 'Check from S-Link App';
      final String user = data['user'] ?? 'S-Link User';

      if (productId == null || actualQty == null) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Missing productId or quantity'}),
        );
      }

      final conn = await DbConfig().connection;
      await conn.execute('START TRANSACTION');

      try {
        final result = await LinkedStockService.adjustStockToExact(
          conn,
          productId: productId,
          actualQty: actualQty,
          note: note,
          user: user,
        );

        if (result['success'] != true) {
          await conn.execute('ROLLBACK');
          return Response.notFound(
            jsonEncode({'error': result['error'] ?? 'Product not found'}),
          );
        }

        await conn.execute('COMMIT');
        final diff = double.tryParse(result['diff']?.toString() ?? '0') ?? 0;
        if (diff > 0 && actualQty > 0) {
          try {
            await ShortageAutoResolveService.resolveMatchingOpenShortages(
              conn,
              productIds: [productId],
            );
          } catch (_) {}
        }

        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'Stock adjusted successfully with two-way linked sync',
            'diff': result['diff'],
          }),
          headers: {'content-type': 'application/json'},
        );
      } catch (e) {
        await conn.execute('ROLLBACK');
        rethrow;
      }
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Stock Adjustment Failed: $e'}),
      );
    }
  }

  // POST /api/v1/stock/increase
  // Body: { "productId": 123, "quantity": 10, "note": "Stock In via App", "user": "Admin" }
  Future<Response> _handleStockIncrease(Request request) async {
    try {
      final payload = await request.readAsString();
      final Map<String, dynamic> data = jsonDecode(payload);

      final int? productId = data['productId'];
      final double? qtyToAdd = double.tryParse(data['quantity'].toString());
      final String note = data['note'] ?? 'Stock In from S-Link App';
      final String user = data['user'] ?? 'S-Link User';

      if (productId == null || qtyToAdd == null) {
        return Response.badRequest(
          body: jsonEncode({'error': 'Missing productId or quantity'}),
        );
      }

      final conn = await DbConfig().connection;
      await conn.execute('START TRANSACTION');

      try {
        final result = await LinkedStockService.increaseStock(
          conn,
          productId: productId,
          qtyToAdd: qtyToAdd,
          note: note,
          user: user,
        );

        if (result['success'] != true) {
          await conn.execute('ROLLBACK');
          return Response.notFound(
            jsonEncode({'error': result['error'] ?? 'Product not found'}),
          );
        }

        await conn.execute('COMMIT');
        if (qtyToAdd > 0) {
          try {
            await ShortageAutoResolveService.resolveMatchingOpenShortages(
              conn,
              productIds: [productId],
            );
          } catch (_) {}
        }

        return Response.ok(
          jsonEncode({
            'success': true,
            'message': 'Stock increased successfully with two-way linked sync',
            'added': qtyToAdd,
          }),
          headers: {'content-type': 'application/json'},
        );
      } catch (e) {
        await conn.execute('ROLLBACK');
        rethrow;
      }
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Stock Increase Failed: $e'}),
      );
    }
  }
}
