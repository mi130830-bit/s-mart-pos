import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:http/http.dart' as http;
import '../db_config.dart';
import '../services/image_storage_service.dart';
import 'customer_tracking_controller.dart';
import 'line_controller.dart';
import 'gps_controller.dart';

part 'job_history_handlers.dart';
part 'job_active_handlers.dart';


/// POST /jobs/complete — เรียกจาก S-Link เมื่อพนักงานส่งของเสร็จ
/// POST /jobs/list     — ดูประวัติจาก MySQL (สำหรับตรวจสอบ)
/// GET  /jobs/active   — ดึงงานที่ยังไม่เสร็จทั้งหมดจาก MySQL
class JobController {
  Router get router {
    final router = Router();
    router.post('/complete', _completeJob);
    router.post('/create', _createJob);
    router.post('/<id>/approve', _approveDeparture);
    router.post('/<id>/claim', _claimJob);
    router.patch('/<id>', _updateJob);
    router.delete('/<id>', _deleteJob);
    router.post('/upload', (Request r) => _uploadProofImage(r));
    router.get('/list', (Request r) => _listJobs(r));
    router.get('/stats', (Request r) => _getStats(r));
    router.get('/active', _getActiveJobs);
    return router;
  }

  /// GET /jobs/active?since=2026-08-01T00:00:00Z
  /// ส่งคืนงานที่สถานะยัง PENDING ทั้งหมด พร้อม JOIN ข้อมูลลูกค้าและรายการสินค้า
  /// รองรับ ?since= เพื่อทำ Delta Sync (โหลดเฉพาะงานที่อัปเดตล่าสุด)
  Future<Response> _getActiveJobs(Request request) async {
    final tag = '[JobController/active]';
    final startTime = DateTime.now();
    try {
      final params = request.url.queryParameters;
      final String? since = params['since']; // ISO8601 timestamp (optional)

      stdout.writeln('📥 $tag Request received. since=$since');

      final conn = await DbConfig().connection;
      await _ensureDeliveryJobsSchema(conn);

      // Auto-cancel stale pickup tickets (> 15 minutes) directly in MySQL
      await conn.execute('''
        UPDATE delivery_jobs
        SET status = 'CANCELLED'
        WHERE jobType IN ('pickup', 'customer_pickup')
          AND status = 'PENDING'
          AND createdAt < DATE_SUB(NOW(), INTERVAL 15 MINUTE)
      ''');

      // ── 1. ดึง delivery_jobs ที่ยังไม่ปิด ──────────────────────────────
      String jobSql = '''
        SELECT
          dj.orderId,
          dj.firebaseJobId,
          dj.driverId,
          dj.status,
          dj.createdAt AS jobCreatedAt,
          dj.isDepartureApproved,
          dj.driverIdsJson,
          dj.vehicleIdsJson,
          dj.deliveryTeamJson,
          dj.billImageUrlsJson,
          dj.proofImage,
          dj.note AS djNote,
          dj.palletOutQty,
          dj.palletType,
          dj.createdBy,
          dj.customerNameOverride,
          dj.customerPhoneOverride,
          dj.customerAddressOverride,
          dj.customerGpsOverride,
          dj.totalAmountOverride,
          dj.paymentMethodOverride,
          dj.itemsJson,
          o.grandTotal,
          o.received,
          o.changeAmount,
          o.note,
          o.deliveryType,
          dj.jobType,
          o.paymentMethod,
          c.id         AS customerId,
          TRIM(CONCAT(IFNULL(c.firstName, ''), ' ', IFNULL(c.lastName, ''))) AS customerName,
          c.phone      AS customerPhone,
          c.address    AS customerAddress,
          c.gpsLocation AS customerGps,
          c.distanceKm AS customerDistKm
        FROM delivery_jobs dj
        LEFT JOIN `order` o  ON o.id  = dj.orderId
        LEFT JOIN customer c ON c.id  = o.customerId
        WHERE dj.status IN ('PENDING', 'SHIPPING', 'ACCEPTED', 'ENROUTE')
        ORDER BY dj.createdAt DESC LIMIT 200
      ''';

      final Map<String, dynamic> sqlParams = {};

      final jobResult = await conn.execute(jobSql, sqlParams);
      final jobs = jobResult.rows.map((r) => r.assoc()).toList();
      stdout.writeln('📦 $tag Found ${jobs.length} active jobs from MySQL');

      if (jobs.isEmpty) {
        final elapsed = DateTime.now().difference(startTime).inMilliseconds;
        stdout.writeln('✅ $tag No active jobs. Responded in ${elapsed}ms');
        return Response.ok(
          jsonEncode({'success': true, 'data': [], 'count': 0}),
          headers: {'content-type': 'application/json'},
        );
      }

      // ── 2. ดึงรายการสินค้าสำหรับแต่ละ order (batch query) ──────────────
      final orderIds = jobs
          .map((j) => j['orderId']?.toString() ?? '0')
          .where((id) => id != '0')
          .toSet()
          .toList();

      Map<String, List<Map<String, dynamic>>> itemsByOrderId = {};

      if (orderIds.isNotEmpty) {
        final idsPlaceholder = orderIds.map((id) => id).join(',');
        final itemResult = await conn.execute('''
          SELECT
            oi.orderId,
            oi.productName AS name,
            oi.quantity    AS qty,
            oi.price,
            oi.total
          FROM orderitem oi
          WHERE oi.orderId IN ($idsPlaceholder)
          ORDER BY oi.id ASC
        ''');

        for (final row in itemResult.rows) {
          final r = row.assoc();
          final oid = r['orderId']?.toString() ?? '';
          if (oid.isNotEmpty) {
            itemsByOrderId.putIfAbsent(oid, () => []).add({
              'name': r['name'] ?? '',
              'qty': r['qty'] ?? '1',
              'price': r['price'] ?? '0',
              'total': r['total'] ?? '0',
            });
          }
        }
        stdout.writeln('📋 $tag Loaded items for ${itemsByOrderId.length} orders');
      }

      // ── 3. ประกอบร่างข้อมูลส่งกลับ ─────────────────────────────────────
      final List<Map<String, dynamic>> result = jobs.map((j) {
        final oid = j['orderId']?.toString() ?? '0';
        final orderIdInt = int.tryParse(oid) ?? 0;
        final hasOrder = orderIdInt > 0 && j['grandTotal'] != null;
        final grandTotal = hasOrder
            ? (double.tryParse(j['grandTotal']?.toString() ?? '0') ?? 0.0)
            : (double.tryParse(j['totalAmountOverride']?.toString() ?? '0') ?? 0.0);
        final tendered =
            double.tryParse(j['received']?.toString() ?? '0') ?? 0.0;
        final change =
            double.tryParse(j['changeAmount']?.toString() ?? '0') ?? 0.0;
        final collected = (tendered - change).clamp(0.0, grandTotal);
        final outstanding = hasOrder
            ? (grandTotal - collected).clamp(0.0, grandTotal)
            : grandTotal;

        String customerLat = '';
        String customerLng = '';
        final gpsRaw = (j['customerGpsOverride']?.toString().trim().isNotEmpty == true)
            ? j['customerGpsOverride']!.toString().trim()
            : (j['customerGps']?.toString().trim() ?? '');
        if (gpsRaw.contains(',')) {
          final parts = gpsRaw.split(',');
          if (parts.length == 2) {
            customerLat = parts[0].trim();
            customerLng = parts[1].trim();
          }
        }
        final djType = j['jobType']?.toString().trim() ?? '';
        final ordDeliveryType = j['deliveryType']?.toString().trim() ?? '';
        final fbId = j['firebaseJobId']?.toString().trim() ?? '';
        final effectiveId = fbId.isNotEmpty ? fbId : oid;
        final djNote = j['djNote']?.toString() ?? '';
        final ordNote = j['note']?.toString() ?? '';
        final effectiveNote = djNote.isNotEmpty ? djNote : ordNote;
        final driverIds = _decodeJsonList(j['driverIdsJson'])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();
        final legacyDriverId = j['driverId']?.toString().trim() ?? '';
        if (legacyDriverId.isNotEmpty && !driverIds.contains(legacyDriverId)) {
          driverIds.add(legacyDriverId);
        }
        final vehicleIds = _decodeJsonList(j['vehicleIdsJson'])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();
        final deliveryTeam = _decodeJsonList(j['deliveryTeamJson']);
        final billImageUrls = _decodeJsonList(j['billImageUrlsJson'])
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();
        final custName = (j['customerNameOverride']?.toString().trim().isNotEmpty == true)
            ? j['customerNameOverride']!.toString().trim()
            : (j['customerName']?.toString() ?? '');
        final custPhone = (j['customerPhoneOverride']?.toString().trim().isNotEmpty == true)
            ? j['customerPhoneOverride']!.toString().trim()
            : (j['customerPhone']?.toString() ?? '');
        final custAddr = (j['customerAddressOverride']?.toString().trim().isNotEmpty == true)
            ? j['customerAddressOverride']!.toString().trim()
            : (j['customerAddress']?.toString() ?? '');
        final rawPayMethod = j['paymentMethodOverride']?.toString().trim().isNotEmpty == true
            ? j['paymentMethodOverride']!.toString().trim()
            : (j['paymentMethod']?.toString() ?? 'credit');
        final itemsList = (itemsByOrderId[oid]?.isNotEmpty == true)
            ? itemsByOrderId[oid]!
            : _decodeJsonList(j['itemsJson']);

        // หากไม่มีหมายเหตุ แต่มีรายการสินค้า/ยอดเงิน ให้สร้างสรุปขึ้นต้นด้วย "- "
        // เพื่อให้แอป S-Link ทุกเวอร์ชันแสดงกล่องรายละเอียดสินค้าครบถ้วน
        String displayNote = effectiveNote.trim();
        if (displayNote.isEmpty && itemsList.isNotEmpty) {
          displayNote = itemsList
              .map((it) {
                if (it is! Map) return '';
                final name =
                    (it['name'] ?? it['productName'] ?? '').toString().trim();
                final qtyVal = it['qty'] ?? it['quantity'] ?? 1;
                final qtyNum = double.tryParse(qtyVal.toString()) ?? 1;
                final qtyStr = qtyNum == qtyNum.truncateToDouble()
                    ? qtyNum.toInt().toString()
                    : qtyNum.toStringAsFixed(1);
                return name.isNotEmpty ? '- $name x$qtyStr' : '';
              })
              .where((s) => s.isNotEmpty)
              .join('\n');
        }
        if (displayNote.isEmpty && outstanding > 0.01) {
          displayNote = '- รายการสั่งซื้อ';
        }

        return {
          'id':             effectiveId,
          'orderId':        orderIdInt,
          'firebaseJobId':  fbId,
          'status':         (j['status'] ?? 'pending').toString().toLowerCase(),
          'isDepartureApproved': j['isDepartureApproved'] == '1' ||
              j['isDepartureApproved']?.toLowerCase() == 'true',
          'driverId':       driverIds.isNotEmpty ? driverIds.first : legacyDriverId,
          'driverIds':      driverIds,
          'vehicleIds':     vehicleIds,
          'deliveryTeam':   deliveryTeam,
          'billImageUrls':  billImageUrls,
          'proofImage':     j['proofImage']?.toString(),
          'palletOutQty':   int.tryParse(j['palletOutQty']?.toString() ?? '0') ?? 0,
          'palletType':     j['palletType']?.toString(),
          'createdBy':      j['createdBy']?.toString() ?? '',
          'jobType':        djType.isNotEmpty ? djType : (ordDeliveryType.isNotEmpty ? ordDeliveryType : 'delivery'),
          'paymentMethod':  hasOrder && outstanding <= 0.01 ? 'paid' : rawPayMethod,
          'note':           displayNote,
          'totalAmount':    outstanding.toStringAsFixed(2),
          'createdAt':      j['jobCreatedAt']?.toString() ?? '',
          'customer': {
            'id':      j['customerId'] ?? '',
            'name':    custName,
            'phone':   custPhone,
            'address': custAddr,
            'lat':     customerLat,
            'lng':     customerLng,
          },
          'items': itemsList,
        };
      }).toList();

      final elapsed = DateTime.now().difference(startTime).inMilliseconds;
      stdout.writeln('✅ $tag Responded ${result.length} jobs in ${elapsed}ms');

      return Response.ok(
        jsonEncode({'success': true, 'data': result, 'count': result.length}),
        headers: {'content-type': 'application/json'},
      );
    } catch (e, stack) {
      stderr.writeln('❌ $tag Error: $e');
      stderr.writeln('$tag Stack: $stack');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to get active jobs: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }


  /// POST /jobs/complete
  /// Body: {
  ///   "orderId": 123,
  ///   "firebaseJobId": "abc123",
  ///   "driverName": "สมชาย",
  ///   "vehiclePlate": "กก 1234",
  ///   "customerName": "ลูกค้า",
  ///   "customerPhone": "0812345678",
  ///   "customerAddress": "123 ถ.ท่าข้าม",
  ///   "totalAmount": 500.0,
  ///   "jobType": "delivery",
  ///   "note": "",
  ///   "latitude": 13.736717,
  ///   "longitude": 100.523186
  /// }
  Future<Response> _completeJob(Request request) async {
    try {
      final body = await request.readAsString();
      stdout.writeln('📦 [JobController] complete request: $body');

      final Map<String, dynamic> payload = jsonDecode(body);

      final int orderId =
          int.tryParse(payload['orderId']?.toString() ?? '0') ?? 0;
      final String firebaseJobId = payload['firebaseJobId']?.toString() ?? '';
      final String driverName = payload['driverName']?.toString() ?? '';
      final String vehiclePlate = payload['vehiclePlate']?.toString() ?? '';
      final String customerName = payload['customerName']?.toString() ?? '';
      final String customerPhone = payload['customerPhone']?.toString() ?? '';
      final String customerAddress =
          payload['customerAddress']?.toString() ?? '';
      final double totalAmount =
          double.tryParse(payload['totalAmount']?.toString() ?? '0') ?? 0.0;
      final String jobType = payload['jobType']?.toString() ?? 'delivery';
      final String note = payload['note']?.toString() ?? '';
      final String billImageUrl = payload['billImageUrl']?.toString() ?? '';
      final String slipImageUrl = payload['slipImageUrl']?.toString() ?? '';

      // Build GPS URL & parse coordinates
      String locationUrl = '';
      final lat = payload['latitude'];
      final lng = payload['longitude'];
      double? destinationLat = lat != null ? double.tryParse(lat.toString()) : null;
      double? destinationLng = lng != null ? double.tryParse(lng.toString()) : null;
      if (destinationLat != null && destinationLng != null) {
        locationUrl =
            'https://maps.google.com/?q=${destinationLat.toString()},${destinationLng.toString()}';
      }

      // Normalization of vehicle plate and driver name
      String finalVehiclePlate = vehiclePlate;
      String finalDriverName = driverName;
      if (finalVehiclePlate.isEmpty && finalDriverName.isNotEmpty) {
        final lower = finalDriverName.toLowerCase();
        if (lower.contains('ดั้มใหญ่') || lower.contains('ใหญ่')) {
          finalVehiclePlate = '81-3250';
        } else if (lower.contains('ดั้มเล็ก') || lower.contains('เล็ก')) {
          finalVehiclePlate = '81-2812';
        } else if (lower.contains('เครน')) {
          finalVehiclePlate = '82-0686';
        } else if (lower.contains('ตัก')) {
          finalVehiclePlate = '0002';
        } else if (lower.contains('โฟล์ค') || lower.contains('ลิฟท์')) {
          finalVehiclePlate = '0001';
        } else if (lower.contains('ซาเล้ง')) {
          finalVehiclePlate = '1104';
        }
        final cleaned = finalDriverName
            .split(',')
            .map((s) => s.trim())
            .where((s) => !s.contains('ดั้ม') && !s.contains('เครน') && !s.contains('รถ') && !s.contains('โฟล์ค') && !s.contains('ซาเล้ง'))
            .join(', ');
        if (cleaned.isNotEmpty) {
          finalDriverName = cleaned;
        }
      }

      final conn = await DbConfig().connection;
      await _ensureDeliveryJobsSchema(conn);
      final normalizedJobType = jobType.trim().toLowerCase();
      if (normalizedJobType == 'pickup' ||
          normalizedJobType == 'customer_pickup') {
        if (orderId != 0 || firebaseJobId.isNotEmpty) {
          if (orderId > 0) {
            await _saveOrderSignatureIfProvided(
              conn,
              orderId: orderId,
              rawBase64: payload['customerSignatureBase64']?.toString() ?? '',
              signerName: payload['signerName']?.toString() ?? customerName,
            );
          }
          await conn.execute(
            "UPDATE delivery_jobs SET status = 'COMPLETED', completedAt = NOW() WHERE orderId = :oid OR (:fid <> '' AND firebaseJobId = :fid)",
            {'oid': orderId, 'fid': firebaseJobId},
          );
          if (orderId > 0) await CustomerTrackingController.revoke(orderId);
        }
        stdout.writeln(
          '⏭️ [JobController] Skipped delivery_history for $normalizedJobType job #$orderId',
        );
        return Response.ok(
          jsonEncode({
            'success': true,
            'skippedHistory': true,
            'message': 'Pickup job completed without delivery history',
            'orderId': orderId,
          }),
          headers: {'content-type': 'application/json'},
        );
      }

      // ── ป้องกัน duplicate (กรณี S-Link ส่งซ้ำ) ──────────────
      if (firebaseJobId.isNotEmpty) {
        final dupCheck = await conn.execute(
          'SELECT id FROM delivery_history WHERE firebaseJobId = :fid LIMIT 1',
          {'fid': firebaseJobId},
        );
        if (dupCheck.numOfRows > 0) {
          stdout.writeln(
              '⏭️ [JobController] Duplicate skip: $firebaseJobId');
          return Response.ok(
            jsonEncode({
              'success': true,
              'message': 'Already recorded',
              'id': dupCheck.rows.first.colAt(0)
            }),
            headers: {'content-type': 'application/json'},
          );
        }
      } else if (orderId > 0) {
        final dupOrder = await conn.execute(
          'SELECT id FROM delivery_history WHERE orderId = :oid LIMIT 1',
          {'oid': orderId},
        );
        if (dupOrder.numOfRows > 0) {
          return Response.ok(
            jsonEncode({
              'success': true,
              'message': 'Already recorded',
              'id': dupOrder.rows.first.colAt(0)
            }),
            headers: {'content-type': 'application/json'},
          );
        }
      }

      // ── ตรวจสอบสถานะชำระเงินจริงจาก MySQL ก่อนบันทึก ────────────────────
      // กรณีลูกค้าโอนที่ POS ก่อนคนขับปิดงาน ป้องกันบันทึก "ลูกค้าลงบัญชี" ซ้ำ
      double? realGrandTotal;
      double? realReceived;
      if (orderId > 0) {
        try {
          final orderCheck = await conn.execute(
            'SELECT grandTotal, received FROM `order` WHERE id = :id LIMIT 1',
            {'id': orderId},
          );
          if (orderCheck.numOfRows > 0) {
            realGrandTotal = double.tryParse(orderCheck.rows.first.colAt(0)?.toString() ?? '');
            realReceived = double.tryParse(orderCheck.rows.first.colAt(1)?.toString() ?? '');
          }
        } catch (e) {
          stderr.writeln('⚠️ [JobController] Error checking order payment status: $e');
        }
      }
      final bool alreadyPaidAtPos = realGrandTotal != null &&
          realReceived != null &&
          realGrandTotal > 0 &&
          realReceived >= realGrandTotal - 0.01;

      final double? collectedCod = payload['collectedCod'] != null
          ? double.tryParse(payload['collectedCod'].toString())
          : null;

      String deliveryStatusNote = note;
      if (alreadyPaidAtPos) {
        // ชำระเต็มแล้วจาก POS Desktop ก่อนปิดงาน
        deliveryStatusNote =
            '🟢 จัดส่งสำเร็จ (ชำระเงินแล้วที่ร้าน)${note.isNotEmpty ? " ($note)" : ""}';
      } else if (collectedCod != null && collectedCod > 0) {
        deliveryStatusNote =
            '💰 เก็บเงิน COD สำเร็จ: ฿${collectedCod.toStringAsFixed(2)}${note.isNotEmpty ? " ($note)" : ""}';
      } else if (totalAmount > 0 && jobType != 'pickup') {
        deliveryStatusNote =
            '📝 ลูกค้าลงบัญชี (เซ็นรับของ)${note.isNotEmpty ? " ($note)" : ""}';
      } else if (jobType == 'pickup') {
        deliveryStatusNote = '📦 ลูกค้ารับของเองเรียบร้อย';
      } else {
        deliveryStatusNote = '🟢 จัดส่งสำเร็จ (ชำระเงินแล้ว)';
      }

      // ── Calculate Distance & Fuel Cost ────────────────────────
      double distanceKm = 0.0;
      double fuelCostEstimate = 0.0;

      // 1. Check if customer already has distance in master table
      if (customerName.isNotEmpty && customerName != 'ลูกค้าทั่วไป') {
        try {
          final custRes = await conn.execute(
            'SELECT distanceKm FROM customer WHERE (firstName LIKE :cname OR CONCAT(firstName, " ", IFNULL(lastName, "")) LIKE :cname) AND distanceKm > 0 LIMIT 1',
            {'cname': '%$customerName%'},
          );
          if (custRes.numOfRows > 0) {
            distanceKm = double.tryParse(custRes.rows.first.colAt(0)?.toString() ?? '0') ?? 0.0;
            if (distanceKm > 0.0) {
              stdout.writeln('📍 [JobController] Using customer predefined distance: $distanceKm km');
            }
          }
        } catch (e) {
          stderr.writeln('⚠️ [JobController] Error checking customer distance: $e');
        }
      }

      // 2. If no customer distance, calculate from destination GPS
      if (distanceKm == 0.0 && destinationLat != null && destinationLng != null && destinationLat != 0.0 && destinationLng != 0.0) {
        distanceKm = await _calculateRoadDistanceRoundTrip(destinationLat, destinationLng);
        stdout.writeln('🛣️ [JobController] Calculated road distance: $distanceKm km (RT)');

        // Auto-save distance to customer for future deliveries
        if (distanceKm > 0.0 && customerName.isNotEmpty && customerName != 'ลูกค้าทั่วไป') {
          try {
            await conn.execute(
              'UPDATE customer SET distanceKm = :d WHERE (firstName LIKE :cname OR CONCAT(firstName, " ", IFNULL(lastName, "")) LIKE :cname) AND (distanceKm IS NULL OR distanceKm = 0)',
              {'d': distanceKm, 'cname': '%$customerName%'},
            );
            stdout.writeln('✅ [JobController] Auto-saved distance $distanceKm km to customer $customerName');
          } catch (e) {
            stderr.writeln('⚠️ [JobController] Failed to auto-save distance to customer: $e');
          }
        }
      }

      // 3. Fuel Cost Estimate
      if (distanceKm > 0.0) {
        try {
          double efficiency = 7.0;
          if (finalVehiclePlate.isNotEmpty) {
            final effRes = await conn.execute(
              'SELECT fuel_efficiency FROM vehicle_settings WHERE vehicle_plate = :plate LIMIT 1',
              {'plate': finalVehiclePlate},
            );
            if (effRes.numOfRows > 0) {
              efficiency = double.tryParse(effRes.rows.first.colAt(0)?.toString() ?? '7.0') ?? 7.0;
            }
          }
          if (efficiency <= 0.0) efficiency = 7.0;

          double fuelPrice = 32.60;
          final fuelRes = await conn.execute(
            'SELECT price_per_liter FROM fuel_prices WHERE effective_date <= CURDATE() ORDER BY effective_date DESC LIMIT 1',
          );
          if (fuelRes.numOfRows > 0) {
            fuelPrice = double.tryParse(fuelRes.rows.first.colAt(0)?.toString() ?? '32.60') ?? 32.60;
          }

          fuelCostEstimate = double.parse(((distanceKm / efficiency) * fuelPrice).toStringAsFixed(2));
          stdout.writeln('⛽ [JobController] Fuel cost: ฿$fuelCostEstimate (Price: $fuelPrice, Eff: $efficiency)');
        } catch (e) {
          stderr.writeln('⚠️ [JobController] Error calculating fuel cost: $e');
        }
      }

      // ── Insert delivery_history ───────────────────────────────
      final result = await conn.execute('''
        INSERT INTO delivery_history (
          orderId, firebaseJobId, driverName, vehiclePlate,
          customerName, customerPhone, customerAddress,
          totalAmount, status, jobType, note, locationUrl,
          billImageUrl, slipImageUrl, destinationLat, destinationLng,
          distanceKm, fuelCostEstimate,
          completedAt
        ) VALUES (
          :oid, :fid, :driver, :vehicle,
          :cname, :cphone, :caddr,
          :total, 'completed', :jtype, :note, :locUrl,
          :billImg, :slipImg, :destLat, :destLng,
          :dist, :fuel,
          NOW()
        )
      ''', {
        'oid': orderId,
        'fid': firebaseJobId.isEmpty ? null : firebaseJobId,
        'driver': finalDriverName,
        'vehicle': finalVehiclePlate,
        'cname': customerName,
        'cphone': customerPhone,
        'caddr': customerAddress,
        'total': totalAmount,
        'jtype': jobType,
        'note': deliveryStatusNote,
        'locUrl': locationUrl.isEmpty ? null : locationUrl,
        'billImg': billImageUrl.isEmpty ? null : billImageUrl,
        'slipImg': slipImageUrl.isEmpty ? null : slipImageUrl,
        'destLat': destinationLat,
        'destLng': destinationLng,
        'dist': distanceKm,
        'fuel': fuelCostEstimate,
      });

      final insertId = result.lastInsertID.toInt();

      // ── Update delivery_jobs status ───────────────────────────
      try {
        await conn.execute(
          "UPDATE delivery_jobs SET status = 'COMPLETED', completedAt = NOW(), proofImage = CASE WHEN :proof <> '' THEN :proof ELSE proofImage END WHERE (orderId = :oid AND :oid <> 0) OR (:fid <> '' AND firebaseJobId = :fid)",
          {'oid': orderId, 'fid': firebaseJobId, 'proof': billImageUrl},
        );
      } catch (e) {
        stderr.writeln('⚠️ [JobController] delivery_jobs update error: $e');
      }
      if (orderId > 0) {
        await _saveOrderSignatureIfProvided(
          conn,
          orderId: orderId,
          rawBase64: payload['customerSignatureBase64']?.toString() ?? '',
          signerName: payload['signerName']?.toString() ?? customerName,
        );
        await CustomerTrackingController.revoke(orderId);

        // ── Send Stage 3 LINE Notification directly ────────────────
        try {
          await LineController().sendStage3Notification(
            orderId: orderId,
            imageUrl: billImageUrl.isNotEmpty ? billImageUrl : null,
            locationUrl: locationUrl.isNotEmpty ? locationUrl : null,
            collectedCod: collectedCod,
          );
        } catch (e) {
          stderr.writeln(
            '⚠️ [JobController] Stage 3 LINE notification error: $e',
          );
        }
      }

      // ── Notify n8n Hub for Internal Fleet & POS Alerting ───────
      _notifyN8nDeliveryCompleted(
        orderId: orderId,
        driverName: driverName,
        vehiclePlate: vehiclePlate,
        customerName: customerName,
        totalAmount: totalAmount,
        collectedCod: collectedCod,
        locationUrl: locationUrl,
        billImageUrl: '', // ✅ No photo in telegram alert as requested ("ไม่ต้องเอารูปหรอก แค่ยอดก็พอ")
        slipImageUrl: slipImageUrl,
        note: deliveryStatusNote,
      );

      // เคลียร์สถานะการจัดส่งออกจาก GPS Tracker
      GpsController.clearActiveDelivery(vehiclePlate);

      stdout.writeln(
          '✅ [JobController] Archived delivery job #$orderId → delivery_history id=$insertId');

      return Response.ok(
        jsonEncode({
          'success': true,
          'message': 'Delivery job recorded',
          'id': insertId,
          'orderId': orderId,
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (e) {
      stderr.writeln('❌ [JobController] completeJob error: $e');
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to record job: $e'}),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  static Future<double> _calculateRoadDistanceRoundTrip(
    double destLat,
    double destLng,
  ) async {
    const double shopLat = 16.160189;
    const double shopLng = 100.802307;
    try {
      final url =
          'http://router.project-osrm.org/route/v1/driving/$shopLng,$shopLat;$destLng,$destLat?overview=false';
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 4);
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'POS-Backend/1.0');
      final resp = await req.close();
      if (resp.statusCode == 200) {
        final body = await resp.transform(const Utf8Decoder()).join();
        final json = jsonDecode(body) as Map<String, dynamic>;
        final routes = json['routes'] as List?;
        if (routes != null && routes.isNotEmpty) {
          final distanceM = (routes[0]['distance'] as num).toDouble();
          final oneWayKm = distanceM / 1000.0;
          return double.parse((oneWayKm * 2).toStringAsFixed(2));
        }
      }
    } catch (e) {
      stderr.writeln(
        '⚠️ [JobController] OSRM failed, falling back to Haversine: $e',
      );
    }
    return double.parse(
      (_haversine(shopLat, shopLng, destLat, destLng) * 1.4 * 2)
          .toStringAsFixed(2),
    );
  }

  static double _haversine(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const double earthRadiusKm = 6371.0;
    final double dLat = (lat2 - lat1) * (pi / 180.0);
    final double dLon = (lon2 - lon1) * (pi / 180.0);
    final double a =
        sin(dLat / 2) * sin(dLat / 2) +
        cos(lat1 * (pi / 180.0)) *
            cos(lat2 * (pi / 180.0)) *
            sin(dLon / 2) *
            sin(dLon / 2);
    final double c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadiusKm * c;
  }

  static Future<void> _saveOrderSignatureIfProvided(
    dynamic conn, {
    required int orderId,
    required String rawBase64,
    String? signerName,
  }) async {
    final trimmed = rawBase64.trim();
    if (orderId <= 0 || trimmed.isEmpty) return;
    final cleanB64 = trimmed.contains(',') ? trimmed.split(',').last : trimmed;
    if (cleanB64.length > 700000) return; // Guard against oversized payloads

    try {
      final decoded = base64Decode(cleanB64);
      if (decoded.isEmpty) return;

      await conn.execute('''
        CREATE TABLE IF NOT EXISTS order_signatures (
          orderId INT PRIMARY KEY,
          signatureBase64 MEDIUMTEXT NOT NULL,
          source VARCHAR(32) NOT NULL DEFAULT 'ESP32',
          signerName VARCHAR(255) NULL,
          signedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
          updatedAt DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
      ''');
      await conn.execute('''
        INSERT INTO order_signatures (orderId, signatureBase64, source, signerName, signedAt)
        VALUES (:orderId, :sig, 'SLINK', :signerName, NOW())
        ON DUPLICATE KEY UPDATE
          signatureBase64 = VALUES(signatureBase64),
          source = VALUES(source),
          signerName = COALESCE(VALUES(signerName), signerName),
          signedAt = NOW()
      ''', {
        'orderId': orderId,
        'sig': cleanB64,
        'signerName': (signerName != null && signerName.trim().isNotEmpty)
            ? signerName.trim()
            : null,
      });
    } catch (e) {
      stderr.writeln('⚠️ [JobController] save signature error: $e');
    }
  }
}
