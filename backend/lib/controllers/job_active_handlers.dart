part of 'job_controller.dart';

extension JobActiveHandlers on JobController {
  static bool _schemaEnsured = false;

  Future<void> _ensureDeliveryJobsSchema(dynamic conn) async {
    if (_schemaEnsured) return;
    final existingCols = <String>{};
    final res = await conn.execute('SHOW COLUMNS FROM delivery_jobs');
    for (final r in res.rows) {
      final name = r.colByName('Field')?.toString() ?? '';
      if (name.isNotEmpty) existingCols.add(name);
    }
    const additions = <String, String>{
      'isDepartureApproved': 'TINYINT(1) NOT NULL DEFAULT 0',
      'driverIdsJson': 'TEXT NULL',
      'vehicleIdsJson': 'TEXT NULL',
      'deliveryTeamJson': 'LONGTEXT NULL',
      'billImageUrlsJson': 'LONGTEXT NULL',
      'proofImage': 'VARCHAR(500) NULL',
      'note': 'TEXT NULL',
      'palletOutQty': 'INT NOT NULL DEFAULT 0',
      'palletType': 'VARCHAR(100) NULL',
      'createdBy': 'VARCHAR(191) NULL',
      'customerNameOverride': 'VARCHAR(255) NULL',
      'customerPhoneOverride': 'VARCHAR(50) NULL',
      'customerAddressOverride': 'TEXT NULL',
      'customerGpsOverride': 'VARCHAR(100) NULL',
      'totalAmountOverride': 'DECIMAL(15,2) NULL',
      'paymentMethodOverride': 'VARCHAR(50) NULL',
      'itemsJson': 'LONGTEXT NULL',
      'updatedAt': 'DATETIME DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP',
      'completedAt': 'DATETIME NULL',
    };
    for (final entry in additions.entries) {
      if (!existingCols.contains(entry.key)) {
        await conn.execute(
          'ALTER TABLE delivery_jobs ADD COLUMN ${entry.key} ${entry.value}',
        );
      }
    }
    // Drop strict orderId FK so mobile manual jobs (negative orderId) can coexist cleanly
    try {
      await conn.execute(
        'ALTER TABLE delivery_jobs DROP FOREIGN KEY DeliveryJob_orderId_fkey',
      );
    } catch (_) {}
    _schemaEnsured = true;
  }

  List<dynamic> _decodeJsonList(dynamic raw) {
    if (raw == null) return const [];
    final str = raw.toString().trim();
    if (str.isEmpty) return const [];
    try {
      final decoded = jsonDecode(str);
      return decoded is List ? decoded : const [];
    } catch (_) {
      return const [];
    }
  }

  Future<Response> _createJob(Request request) async {
    try {
      final payload =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final conn = await DbConfig().connection;
      await _ensureDeliveryJobsSchema(conn);

      int orderId = int.tryParse(payload['orderId']?.toString() ?? '') ?? 0;
      if (orderId <= 0) {
        // Manual mobile-created job without POS order uses negative timestamp-safe ID
        final minRes = await conn.execute(
          'SELECT COALESCE(MIN(orderId), 0) AS minId FROM delivery_jobs WHERE orderId < 0',
        );
        final minId =
            int.tryParse(minRes.rows.first.colByName('minId')?.toString() ?? '0') ??
                0;
        orderId = minId < 0 ? minId - 1 : -1;
      }

      final jobType =
          (payload['jobType'] ?? payload['job_type'] ?? 'delivery').toString();
      final note = (payload['note'] ?? payload['details'] ?? '').toString();
      final createdBy = (payload['createdBy'] ?? payload['created_by'] ?? '').toString();
      final palletOutQty =
          int.tryParse(payload['palletOutQty']?.toString() ?? '0') ?? 0;
      final palletType = payload['palletType']?.toString();
      final firebaseJobId =
          (payload['firebaseJobId'] ?? orderId.toString()).toString();
      final billImageUrls = payload['billImageUrls'] is List
          ? jsonEncode(payload['billImageUrls'])
          : null;
      final itemsJson =
          payload['items'] is List ? jsonEncode(payload['items']) : null;
      final customer = payload['customer'] is Map
          ? Map<String, dynamic>.from(payload['customer'] as Map)
          : const <String, dynamic>{};
      final custLat = customer['lat']?.toString() ?? '';
      final custLng = customer['lng']?.toString() ?? '';
      final custGps = (custLat.isNotEmpty && custLng.isNotEmpty)
          ? '$custLat,$custLng'
          : (customer['gps']?.toString() ?? '');
      final totalOverride =
          double.tryParse(payload['totalAmount']?.toString() ?? '');
      final paymentOverride = payload['paymentMethod']?.toString();

      await conn.execute('''
        INSERT INTO delivery_jobs (
          orderId, firebaseJobId, status, jobType, note, createdBy,
          palletOutQty, palletType, billImageUrlsJson, itemsJson,
          customerNameOverride, customerPhoneOverride, customerAddressOverride,
          customerGpsOverride, totalAmountOverride, paymentMethodOverride
        ) VALUES (
          :oid, :fid, 'PENDING', :jtype, :note, :createdBy,
          :palletQty, :palletType, :bills, :items,
          :cName, :cPhone, :cAddr, :cGps, :total, :payMethod
        )
        ON DUPLICATE KEY UPDATE
          status = 'PENDING',
          jobType = VALUES(jobType),
          note = VALUES(note),
          palletOutQty = VALUES(palletOutQty),
          palletType = VALUES(palletType),
          billImageUrlsJson = COALESCE(VALUES(billImageUrlsJson), billImageUrlsJson),
          itemsJson = COALESCE(VALUES(itemsJson), itemsJson),
          customerNameOverride = COALESCE(VALUES(customerNameOverride), customerNameOverride),
          customerPhoneOverride = COALESCE(VALUES(customerPhoneOverride), customerPhoneOverride),
          customerAddressOverride = COALESCE(VALUES(customerAddressOverride), customerAddressOverride),
          customerGpsOverride = COALESCE(VALUES(customerGpsOverride), customerGpsOverride),
          totalAmountOverride = COALESCE(VALUES(totalAmountOverride), totalAmountOverride),
          paymentMethodOverride = COALESCE(VALUES(paymentMethodOverride), paymentMethodOverride)
      ''', {
        'oid': orderId,
        'fid': firebaseJobId,
        'jtype': jobType,
        'note': note,
        'createdBy': createdBy.isEmpty ? null : createdBy,
        'palletQty': palletOutQty,
        'palletType': (palletType != null && palletType.isNotEmpty) ? palletType : null,
        'bills': billImageUrls,
        'items': itemsJson,
        'cName': customer['name']?.toString(),
        'cPhone': customer['phone']?.toString() ?? customer['phoneNumber']?.toString(),
        'cAddr': customer['address']?.toString(),
        'cGps': custGps.isEmpty ? null : custGps,
        'total': totalOverride,
        'payMethod': paymentOverride,
      });

      return Response.ok(
        jsonEncode({'success': true, 'orderId': orderId, 'id': firebaseJobId}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to create job: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  Future<Response> _approveDeparture(Request request, String rawId) async {
    try {
      final payload =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final conn = await DbConfig().connection;
      await _ensureDeliveryJobsSchema(conn);
      final driverIds = (payload['driverIds'] as List? ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
      final vehicleIds = (payload['vehicleIds'] as List? ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
      final deliveryTeam = payload['deliveryTeam'] as List? ?? const [];
      final numericId = int.tryParse(rawId) ?? 0;

      await conn.execute('''
        UPDATE delivery_jobs
        SET isDepartureApproved = 1,
            driverIdsJson = :dids,
            vehicleIdsJson = :vids,
            deliveryTeamJson = :team
        WHERE orderId = :oid OR firebaseJobId = :rawId
      ''', {
        'dids': jsonEncode(driverIds),
        'vids': jsonEncode(vehicleIds),
        'team': jsonEncode(deliveryTeam),
        'oid': numericId,
        'rawId': rawId,
      });

      return Response.ok(
        jsonEncode({'success': true, 'id': rawId}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to approve job departure: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  Future<Response> _claimJob(Request request, String rawId) async {
    try {
      final payload =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final driverUid = payload['driverUid']?.toString().trim() ?? '';
      if (driverUid.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'error': 'driverUid required'}),
        );
      }
      final conn = await DbConfig().connection;
      await _ensureDeliveryJobsSchema(conn);
      final numericId = int.tryParse(rawId) ?? 0;

      final existing = await conn.execute(
        'SELECT driverIdsJson FROM delivery_jobs WHERE orderId = :oid OR firebaseJobId = :rawId LIMIT 1',
        {'oid': numericId, 'rawId': rawId},
      );
      if (existing.rows.isEmpty) {
        return Response.notFound(jsonEncode({'error': 'Job not found'}));
      }
      final current = _decodeJsonList(existing.rows.first.colByName('driverIdsJson'))
          .map((e) => e.toString())
          .toSet()
        ..add(driverUid);

      await conn.execute('''
        UPDATE delivery_jobs
        SET driverIdsJson = :dids
        WHERE orderId = :oid OR firebaseJobId = :rawId
      ''', {'dids': jsonEncode(current.toList()), 'oid': numericId, 'rawId': rawId});

      return Response.ok(
        jsonEncode({'success': true, 'id': rawId}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to claim job: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  Future<Response> _updateJob(Request request, String rawId) async {
    try {
      final payload =
          jsonDecode(await request.readAsString()) as Map<String, dynamic>;
      final conn = await DbConfig().connection;
      await _ensureDeliveryJobsSchema(conn);
      final numericId = int.tryParse(rawId) ?? 0;

      final sets = <String>[];
      final params = <String, dynamic>{'oid': numericId, 'rawId': rawId};
      if (payload.containsKey('status')) {
        sets.add('status = :status');
        params['status'] = payload['status'].toString().toUpperCase();
      }
      if (payload.containsKey('details') || payload.containsKey('note')) {
        sets.add('note = :note');
        params['note'] = (payload['details'] ?? payload['note'] ?? '').toString();
      }
      if (payload.containsKey('jobType') || payload.containsKey('job_type')) {
        sets.add('jobType = :jtype');
        params['jtype'] = (payload['jobType'] ?? payload['job_type']).toString();
      }
      if (payload.containsKey('palletOutQty') || payload.containsKey('pallet_out_qty')) {
        sets.add('palletOutQty = :pQty');
        params['pQty'] = int.tryParse(
                (payload['palletOutQty'] ?? payload['pallet_out_qty']).toString()) ??
            0;
      }
      if (payload.containsKey('palletType') || payload.containsKey('pallet_type')) {
        sets.add('palletType = :pType');
        params['pType'] = (payload['palletType'] ?? payload['pallet_type'])?.toString();
      }
      if (payload.containsKey('billImageUrls') || payload.containsKey('bill_image_urls')) {
        sets.add('billImageUrlsJson = :bills');
        params['bills'] =
            jsonEncode(payload['billImageUrls'] ?? payload['bill_image_urls'] ?? []);
      }
      if (payload.containsKey('vehicleIds') || payload.containsKey('vehicle_ids')) {
        sets.add('vehicleIdsJson = :vids');
        params['vids'] =
            jsonEncode(payload['vehicleIds'] ?? payload['vehicle_ids'] ?? []);
      }
      if (payload.containsKey('driverIds') || payload.containsKey('driver_ids')) {
        sets.add('driverIdsJson = :dids');
        params['dids'] =
            jsonEncode(payload['driverIds'] ?? payload['driver_ids'] ?? []);
      }
      if (payload.containsKey('deliveryTeam') || payload.containsKey('delivery_team')) {
        sets.add('deliveryTeamJson = :team');
        params['team'] =
            jsonEncode(payload['deliveryTeam'] ?? payload['delivery_team'] ?? []);
      }
      if (payload.containsKey('customer') && payload['customer'] is Map) {
        final cust = Map<String, dynamic>.from(payload['customer'] as Map);
        sets.add('customerNameOverride = :cName');
        sets.add('customerPhoneOverride = :cPhone');
        sets.add('customerAddressOverride = :cAddr');
        params['cName'] = cust['name']?.toString();
        params['cPhone'] = cust['phone']?.toString() ?? cust['phoneNumber']?.toString();
        params['cAddr'] = cust['address']?.toString();
      }
      if (payload.containsKey('destinationLat') && payload.containsKey('destinationLng')) {
        final lat = payload['destinationLat']?.toString() ?? '';
        final lng = payload['destinationLng']?.toString() ?? '';
        if (lat.isNotEmpty && lng.isNotEmpty) {
          sets.add('customerGpsOverride = :cGps');
          params['cGps'] = '$lat,$lng';
        }
      }

      if (sets.isNotEmpty) {
        await conn.execute(
          'UPDATE delivery_jobs SET ${sets.join(', ')} WHERE orderId = :oid OR firebaseJobId = :rawId',
          params,
        );
      }

      return Response.ok(
        jsonEncode({'success': true, 'id': rawId}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to update job: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  Future<Response> _deleteJob(Request request, String rawId) async {
    try {
      final conn = await DbConfig().connection;
      await _ensureDeliveryJobsSchema(conn);
      final numericId = int.tryParse(rawId) ?? 0;

      await conn.execute('''
        UPDATE delivery_jobs
        SET status = 'CANCELLED'
        WHERE orderId = :oid OR firebaseJobId = :rawId
      ''', {'oid': numericId, 'rawId': rawId});

      return Response.ok(
        jsonEncode({'success': true, 'id': rawId}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to delete job: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }
}
