import '../mysql_service.dart';

class VehicleNormalizer {
  /// Fetches vehicles list directly from MySQL vehicle_settings
  static Future<List<Map<String, dynamic>>> fetchVehicles() async {
    try {
      final rows = await MySQLService().query(
        'SELECT vehicle_plate, vehicle_type FROM vehicle_settings',
      );
      return rows.map((data) {
        return {
          'vehicle_type': data['vehicle_type']?.toString() ?? '',
          'vehicle_plate': data['vehicle_plate']?.toString() ?? '',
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
