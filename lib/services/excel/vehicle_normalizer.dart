import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../repositories/vehicle_settings_repository.dart';
import '../firestore_rest_service.dart';

class VehicleNormalizer {
  /// Fetches vehicles list from MySQL vehicle_settings (primary) or fallback to Firestore
  static Future<List<Map<String, dynamic>>> fetchVehicles() async {
    try {
      // 1. ดึงจาก MySQL vehicle_settings ก่อนเป็นหลัก
      final repo = VehicleSettingsRepository();
      final sqlVehicles = await repo.getAllVehicles();
      if (sqlVehicles.isNotEmpty) {
        return sqlVehicles.map((v) {
          return {
            'vehicle_type': v['vehicle_type']?.toString() ?? '',
            'vehicle_plate': v['vehicle_plate']?.toString() ?? '',
          };
        }).toList();
      }
    } catch (e) {
      debugPrint('⚠️ [VehicleNormalizer] Fetch from MySQL vehicle_settings error: $e');
    }

    // 2. Fallback ไปยัง Firestore หากจำเป็น
    try {
      List<Map<String, dynamic>> carsData = [];
      if (defaultTargetPlatform == TargetPlatform.windows) {
        carsData = await FirestoreRestService.fetchCars();
      } else {
        final snapshot = await FirebaseFirestore.instance.collection('cars').get();
        carsData = snapshot.docs.map((d) => d.data()).toList();
      }

      return carsData.map((data) {
        return {
          'vehicle_type': data['name']?.toString() ?? '',
          'vehicle_plate': data['licensePlate']?.toString() ?? '',
        };
      }).toList();
    } catch (_) {
      return [];
    }
  }

  /// Normalizes vehicle plate and driver name with bidirectional matching
  static String normalizeVehicleName({
    required String rawVehicle,
    required List<Map<String, dynamic>> vehicles,
  }) {
    if (rawVehicle.isEmpty) return 'ไม่ระบุรถ';
    if (vehicles.isEmpty) return rawVehicle;

    final baseV = rawVehicle;
    try {
      final matched = vehicles.firstWhere((v) {
        final n = v['vehicle_type']?.toString().toUpperCase() ?? '';
        final p = v['vehicle_plate']?.toString().toUpperCase() ?? '';
        if (n.isNotEmpty && n == baseV) return true;
        if (p.isNotEmpty && p == baseV) return true;
        if (n.isNotEmpty && baseV.contains(n)) return true;
        if (p.isNotEmpty && baseV.contains(p)) return true;
        if (baseV.isNotEmpty && n.contains(baseV)) return true;
        if (baseV.isNotEmpty && p.contains(baseV)) return true;
        return false;
      });

      final type = matched['vehicle_type']?.toString() ?? '';
      final plate = matched['vehicle_plate']?.toString() ?? '';
      if (type.isNotEmpty && plate.isNotEmpty && type != plate && !type.contains(plate)) {
        return '$type $plate';
      } else if (type.isNotEmpty) {
        return type;
      } else if (plate.isNotEmpty) {
        return plate;
      }
    } catch (_) {
      // Not found, return original
    }
    return rawVehicle;
  }
}
