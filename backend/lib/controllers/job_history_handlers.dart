part of 'job_controller.dart';

extension _JobHistoryHandlers on JobController {
  Future<Response> _listJobs(Request request) async {
    try {
      final params = request.url.queryParameters;
      final String start = params['start'] ?? '';
      final String end = params['end'] ?? '';
      final String? vehicle = params['vehicle'];

      final conn = await DbConfig().connection;

      String sql;
      Map<String, dynamic> sqlParams = {};

      if (start.isNotEmpty && end.isNotEmpty) {
        if (vehicle != null && vehicle.isNotEmpty) {
          sql = '''
            SELECT * FROM delivery_history
            WHERE DATE(completedAt) >= :start AND DATE(completedAt) <= :end
              AND vehiclePlate = :vehicle
            ORDER BY completedAt DESC
            LIMIT 500
          ''';
          sqlParams = {'start': start, 'end': end, 'vehicle': vehicle};
        } else {
          sql = '''
            SELECT * FROM delivery_history
            WHERE DATE(completedAt) >= :start AND DATE(completedAt) <= :end
            ORDER BY completedAt DESC
            LIMIT 500
          ''';
          sqlParams = {'start': start, 'end': end};
        }
      } else {
        sql = '''
          SELECT * FROM delivery_history
          ORDER BY completedAt DESC
          LIMIT 100
        ''';
      }

      final result = await conn.execute(sql, sqlParams);
      final rows = result.rows.map((r) => r.assoc()).toList();

      return Response.ok(
        jsonEncode({'success': true, 'data': rows, 'count': rows.length}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      stderr.writeln('❌ [JobController] listJobs error: $e');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to list jobs: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// GET /jobs/stats
  Future<Response> _getStats(Request request) async {
    try {
      final conn = await DbConfig().connection;

      // 1. Total Jobs
      final totalRes = await conn.execute(
          "SELECT COUNT(*) as total FROM delivery_history WHERE status = 'completed'");
      final int totalCount =
          int.tryParse(totalRes.rows.first.colAt(0) ?? '0') ?? 0;

      // 2. Stats by Driver
      final driverRes = await conn.execute('''
        SELECT driverName as name, COUNT(*) as count 
        FROM delivery_history 
        WHERE status = 'completed' AND driverName IS NOT NULL AND driverName != ''
        GROUP BY driverName
        ORDER BY count DESC
      ''');
      final driverStats = driverRes.rows.map((r) {
        final count = int.tryParse(r.colAt(1) ?? '0') ?? 0;
        return {
          'name': r.colAt(0),
          'count': count,
          'percentage': totalCount > 0 ? (count / totalCount * 100) : 0
        };
      }).toList();

      // 3. Stats by Vehicle
      final vehicleRes = await conn.execute('''
        SELECT vehiclePlate as name, COUNT(*) as count 
        FROM delivery_history 
        WHERE status = 'completed' AND vehiclePlate IS NOT NULL AND vehiclePlate != ''
        GROUP BY vehiclePlate
        ORDER BY count DESC
      ''');
      final vehicleStats = vehicleRes.rows.map((r) {
        final count = int.tryParse(r.colAt(1) ?? '0') ?? 0;
        return {
          'name': r.colAt(0),
          'count': count,
          'percentage': totalCount > 0 ? (count / totalCount * 100) : 0
        };
      }).toList();

      return Response.ok(
        jsonEncode({
          'success': true,
          'totalJobs': totalCount,
          'drivers': driverStats,
          'vehicles': vehicleStats,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      stderr.writeln('❌ [JobController] getStats error: $e');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to get stats: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  /// POST /jobs/upload — อัปโหลดรูปภาพหลักฐานส่งของมาเก็บไว้ที่เครื่องแม่ (Local Server / สมุดโน๊ต)
  Future<Response> _uploadProofImage(Request request) async {
    final tag = '[JobController/upload]';
    try {
      final body = await request.readAsString();
      final Map<String, dynamic> payload = jsonDecode(body);

      final String imageBase64 = payload['image']?.toString() ?? '';
      final String rawJobId = payload['jobId']?.toString() ?? 'job';
      final String safeJobId = rawJobId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final fileName =
          'proof_${safeJobId}_${DateTime.now().millisecondsSinceEpoch}.jpg';

      final saved = await ImageStorageService.saveBase64Image(
        rawEncoded: imageBase64,
        subDir: 'bills/proofs',
        fileName: fileName,
        emptyMessage: 'No image data',
      );

      stdout.writeln('📸 $tag Saved proof image to ${saved.file.path}');

      return Response.ok(
        jsonEncode({
          'success': true,
          'url': saved.relativeUrl,
          'filename': saved.fileName,
        }),
        headers: {'content-type': 'application/json'},
      );
    } on ImageUploadException catch (e) {
      return Response(
        e.statusCode,
        body: jsonEncode({'success': false, 'message': e.message}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e, st) {
      stdout.writeln('❌ $tag Error uploading image: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'message': 'Image upload failed'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  void _notifyN8nDeliveryCompleted({
    required int orderId,
    required String driverName,
    required String vehiclePlate,
    required String customerName,
    required double totalAmount,
    double? collectedCod,
    required String locationUrl,
    required String billImageUrl,
    String slipImageUrl = '',
    required String note,
  }) {
    try {
      final uri = Uri.parse('http://192.168.1.205:5678/webhook/pos-notify');
      http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event': 'delivery_completed',
              'orderId': orderId,
              'driver': driverName,
              'vehicle': vehiclePlate,
              'customerName': customerName,
              'totalAmount': totalAmount,
              'collectedCod': collectedCod,
              'locationUrl': locationUrl,
              'billImageUrl': billImageUrl,
              'slipImageUrl': slipImageUrl,
              'note': note,
            }),
          )
          .timeout(const Duration(seconds: 3))
          .catchError((e) {
            stderr.writeln(
              '⚠️ [JobController] n8n delivery_completed notification error: $e',
            );
            return http.Response('', 500);
          });
    } catch (e) {
      stderr.writeln(
        '⚠️ [JobController] Failed to dispatch n8n delivery_completed: $e',
      );
    }
  }
}
