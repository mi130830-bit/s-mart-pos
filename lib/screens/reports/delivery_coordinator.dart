import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../repositories/delivery_history_repository.dart';
import '../../repositories/fuel_price_repository.dart';
import '../../repositories/vehicle_settings_repository.dart';
import '../../services/firestore_rest_service.dart';

/// Immutable data container for delivery dashboard query results
@immutable
class DeliveryDashboardData {
  final List<Map<String, dynamic>> records;
  final Map<String, double> priceLookup;
  final Map<String, double> efficiencyMap;
  final List<Map<String, dynamic>> vehicles;

  const DeliveryDashboardData({
    required this.records,
    required this.priceLookup,
    required this.efficiencyMap,
    required this.vehicles,
  });
}

/// Orchestrates data aggregation from multiple storage backends (Firestore + MySQL)
/// for the delivery dashboard report and analysis UI.
class DeliveryCoordinator {
  final DeliveryHistoryRepository _historyRepo;
  final FuelPriceRepository _fuelRepo;
  final VehicleSettingsRepository _vehicleRepo;

  static const double defaultEfficiency = VehicleSettingsRepository.defaultEfficiency;

  static double resolvePriceFromLookup(Map<String, double> lookup, DateTime date) {
    return FuelPriceRepository.resolvePriceFromLookup(lookup, date);
  }

  DeliveryCoordinator({
    DeliveryHistoryRepository? historyRepo,
    FuelPriceRepository? fuelRepo,
    VehicleSettingsRepository? vehicleRepo,
  })  : _historyRepo = historyRepo ?? DeliveryHistoryRepository(),
        _fuelRepo = fuelRepo ?? FuelPriceRepository(),
        _vehicleRepo = vehicleRepo ?? VehicleSettingsRepository();

  // ── 1. ดึงรถจาก MySQL vehicle_settings (Base) ──
  Future<bool> deleteJob(int historyId) async {
    return await _historyRepo.deleteHistory(historyId);
  }

  /// Loads and merges vehicle settings, remote Firestore active fleets,
  /// archived histories in date range, fuel prices, and fuel efficiencies.
  Future<DeliveryDashboardData> loadDashboardData(DateTime startDate, DateTime endDate) async {
    final start = DateTime(startDate.year, startDate.month, startDate.day, 0, 0, 0);
    final end = DateTime(endDate.year, endDate.month, endDate.day, 23, 59, 59);

    // ── 1. ดึงรถจาก MySQL vehicle_settings (Primary Source of Truth) ──
    final vehicleResult = await _vehicleRepo.getAllVehicles();
    final Map<String, Map<String, dynamic>> vehicleMap = {};
    for (final v in vehicleResult) {
      final plate = v['vehicle_plate']?.toString().trim().toUpperCase() ?? '';
      if (plate.isNotEmpty) vehicleMap[plate] = Map<String, dynamic>.from(v);
    }

    // ── 2. Fallback ไปยัง Firestore cars เฉพาะกรณีที่ MySQL ไม่มีข้อมูลรถ ──
    if (vehicleMap.isEmpty) {
      try {
        List<Map<String, dynamic>> carsData = [];
        if (defaultTargetPlatform == TargetPlatform.windows) {
          carsData = await FirestoreRestService.fetchCars();
        } else {
          final snapshot = await FirebaseFirestore.instance.collection('cars').orderBy('name').get();
          carsData = snapshot.docs.map((d) => d.data()).toList();
        }
        
        for (final data in carsData) {
          final name = data['name']?.toString().trim() ?? '';
          final plate = data['licensePlate']?.toString().trim().toUpperCase() ?? '';
          if (plate.isEmpty && name.isEmpty) continue;

          final key = plate.isNotEmpty ? plate : name.toUpperCase();
          if (vehicleMap.containsKey(key)) {
            if ((vehicleMap[key]!['vehicle_type']?.toString() ?? '').isEmpty && name.isNotEmpty) {
              vehicleMap[key]!['vehicle_type'] = name;
            }
          } else {
            vehicleMap[key] = {
              'vehicle_plate': plate.isNotEmpty ? plate : name,
              'vehicle_type': name,
              'fuel_efficiency': 7.0, // Default efficiency fallback
            };
          }
        }
      } catch (e) {
        debugPrint('⚠️ [DeliveryCoordinator] Firestore cars load fallback failed: $e');
      }
    }

    final mergedVehicles = vehicleMap.values.toList()
      ..sort((a, b) {
        final pa = a['vehicle_plate']?.toString() ?? '';
        final pb = b['vehicle_plate']?.toString() ?? '';
        return pa.compareTo(pb);
      });

    // ── 3. Fetch history, fuel price lookup, and efficiency map concurrently ──
    final results = await Future.wait([
      _historyRepo.getHistoryByDateRange(start, end),
      _fuelRepo.buildPriceLookup(start, end),
      _vehicleRepo.getEfficiencyMap(),
    ]);

    final rawRecords = results[0] as List<Map<String, dynamic>>;
    final priceLookup = results[1] as Map<String, double>;
    final efficiencyMap = results[2] as Map<String, double>;

    // ── 4. Enrich records with fuelCost and map coords ──
    for (int i = 0; i < rawRecords.length; i++) {
      final r = rawRecords[i];
      // Fuel Cost
      final dist = double.tryParse(r['distanceKm']?.toString() ?? '0') ?? 0.0;
      double fuelCost = 0.0;
      if (dist > 0) {
        final rawPlate = r['vehiclePlate']?.toString().trim().toUpperCase() ?? '';
        String plate = rawPlate;
        for (var v in mergedVehicles) {
          final p = (v['vehicle_plate']?.toString() ?? '').trim().toUpperCase();
          final t = (v['vehicle_type']?.toString() ?? '').trim().toUpperCase();
          if (p.isNotEmpty && (rawPlate == p || (t.isNotEmpty && rawPlate == t))) {
            plate = p; 
            break;
          }
        }
        
        double fuelPrice = 0.0;
        final rawDate = r['completedAt']?.toString() ?? '';
        if (rawDate.isNotEmpty) {
          try {
            final dt = DateTime.parse(rawDate);
            fuelPrice = resolvePriceFromLookup(priceLookup, dt);
          } catch (_) {}
        }
        final eff = efficiencyMap[plate] ?? defaultEfficiency;
        fuelCost = (dist / eff) * fuelPrice;
      }
      r['_calculatedFuelCost'] = fuelCost;

      // Map Coords
      final locationUrl = r['locationUrl']?.toString() ?? '';
      double lat = 13.7563;
      double lng = 100.5018;
      bool hasCoords = false;
      if (locationUrl.isNotEmpty) {
        try {
          final uri = Uri.parse(locationUrl);
          final q = uri.queryParameters['q'];
          if (q != null && q.contains(',')) {
            final parts = q.split(',');
            lat = double.parse(parts[0].trim());
            lng = double.parse(parts[1].trim());
            hasCoords = true;
          }
        } catch (_) {}
      }
      r['_mapLat'] = lat;
      r['_mapLng'] = lng;
      r['_hasCoords'] = hasCoords;
      r['_markerId'] = 'marker_${r['id'] ?? i}';
    }

    return DeliveryDashboardData(
      records: rawRecords,
      priceLookup: priceLookup,
      efficiencyMap: efficiencyMap,
      vehicles: mergedVehicles,
    );
  }
}
