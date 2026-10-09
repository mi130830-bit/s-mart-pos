import 'dart:convert';
import 'package:flutter/material.dart';

/// Unified model representing either an Active Delivery Job (Pending/Shipping)
/// or an Archived Delivery Record (Completed).
class DeliveryDisplayItem {
  final String id;
  final bool isActive;
  final int orderId;
  final String rawStatus;
  final String statusLabel;
  final Color statusColor;
  final IconData statusIcon;
  final String jobType;
  final String customerName;
  final String customerPhone;
  final String customerAddress;
  final DateTime? dateTime;
  final double totalAmount;
  final double distanceKm;
  final double fuelCost;
  final String driverName;
  final String vehiclePlate;
  final String locationUrl;
  final String details;
  final String note;
  final Map<String, dynamic> raw;

  const DeliveryDisplayItem({
    required this.id,
    required this.isActive,
    required this.orderId,
    required this.rawStatus,
    required this.statusLabel,
    required this.statusColor,
    required this.statusIcon,
    required this.jobType,
    required this.customerName,
    required this.customerPhone,
    required this.customerAddress,
    this.dateTime,
    required this.totalAmount,
    required this.distanceKm,
    required this.fuelCost,
    required this.driverName,
    required this.vehiclePlate,
    required this.locationUrl,
    required this.details,
    required this.note,
    required this.raw,
  });

  /// Factory from Active Cloud Job (Firestore / REST)
  factory DeliveryDisplayItem.fromActiveJob(Map<String, dynamic> job) {
    final status = (job['status']?.toString() ?? 'pending').toLowerCase();
    final jobType = (job['job_type']?.toString() ?? 'delivery').toLowerCase();
    final isPickup = jobType == 'pickup' || jobType == 'customer_pickup';

    Color statusColor;
    String statusLabel;
    IconData statusIcon;

    if (status == 'pending') {
      statusColor = Colors.orange.shade800;
      statusLabel = isPickup ? '🛍️ รอรับหน้าร้าน' : '⏳ รอการจัดส่ง';
      statusIcon = isPickup ? Icons.storefront : Icons.hourglass_empty;
    } else if (status == 'shipping' || status == 'enroute' || status == 'en_route') {
      statusColor = Colors.blue.shade700;
      statusLabel = '🚚 กำลังจัดส่ง';
      statusIcon = Icons.local_shipping;
    } else if (status == 'accepted' || status == 'preparing') {
      statusColor = Colors.purple.shade700;
      statusLabel = '📦 รับงานแล้ว (เตรียมจัดส่ง)';
      statusIcon = Icons.inventory_2_outlined;
    } else {
      statusColor = Colors.grey.shade700;
      statusLabel = job['status']?.toString() ?? 'รอดำเนินการ';
      statusIcon = Icons.info_outline;
    }

    // Customer
    Map<String, dynamic> customer = {};
    final rawCustomer = job['customer'];
    if (rawCustomer is Map<String, dynamic>) {
      customer = rawCustomer;
    } else if (rawCustomer is String && rawCustomer.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCustomer);
        if (decoded is Map<String, dynamic>) customer = decoded;
      } catch (_) {}
    }
    final custName = customer['name']?.toString() ?? '-';
    final custPhone = customer['phoneNumber']?.toString() ?? '';
    final custAddr = customer['address']?.toString() ?? '';

    // Date
    DateTime? dt;
    final rawDate = job['created_at'];
    if (rawDate is DateTime) {
      dt = rawDate.isUtc ? rawDate.toLocal() : rawDate;
    } else if (rawDate is String && rawDate.isNotEmpty) {
      dt = DateTime.tryParse(rawDate)?.toLocal();
    }

    // GPS URL
    String locUrl = '';
    final gp = job['destination_location'];
    if (gp != null) {
      if (gp is String) {
        locUrl = gp;
      } else if (gp is Map) {
        final lat = gp['_latitude'] ?? gp['latitude'] ?? gp['lat'];
        final lng = gp['_longitude'] ?? gp['longitude'] ?? gp['lng'];
        if (lat != null && lng != null) {
          locUrl = 'https://maps.google.com/?q=$lat,$lng';
        }
      } else {
        try {
          final lat = (gp as dynamic).latitude;
          final lng = (gp as dynamic).longitude;
          if (lat != null && lng != null) {
            locUrl = 'https://maps.google.com/?q=$lat,$lng';
          }
        } catch (_) {}
      }
    }

    final orderId = int.tryParse(job['localOrderId']?.toString() ?? '') ?? 0;
    final amount = double.tryParse(job['price']?.toString() ?? '0') ?? 0.0;
    final dist = double.tryParse(job['distanceKm']?.toString() ?? '0') ?? 0.0;
    final driver = job['driverName']?.toString() ??
        job['driver_name']?.toString() ??
        job['driver']?.toString() ??
        '';
    final plate = job['vehiclePlate']?.toString() ??
        job['vehicle_plate']?.toString() ??
        '';

    return DeliveryDisplayItem(
      id: job['id']?.toString() ?? '',
      isActive: true,
      orderId: orderId,
      rawStatus: status,
      statusLabel: statusLabel,
      statusColor: statusColor,
      statusIcon: statusIcon,
      jobType: jobType,
      customerName: custName,
      customerPhone: custPhone,
      customerAddress: custAddr,
      dateTime: dt,
      totalAmount: amount,
      distanceKm: dist,
      fuelCost: 0.0,
      driverName: driver,
      vehiclePlate: plate,
      locationUrl: locUrl,
      details: job['details']?.toString() ?? '',
      note: job['note']?.toString() ?? '',
      raw: job,
    );
  }

  /// Factory from Archived History Record (MySQL delivery_history)
  factory DeliveryDisplayItem.fromHistoryRecord(
    Map<String, dynamic> r,
    double calculatedFuelCost,
  ) {
    final status = (r['status']?.toString() ?? 'completed').toLowerCase();
    final jobType = (r['jobType']?.toString() ?? 'delivery').toLowerCase();
    final isDelivery = jobType == 'delivery';

    DateTime? dt;
    final rawDate = r['completedAt'] ?? r['createdAt'];
    if (rawDate != null) {
      if (rawDate is DateTime) {
        dt = rawDate.isUtc ? rawDate.toLocal() : rawDate;
      } else if (rawDate is String && rawDate.isNotEmpty) {
        dt = DateTime.tryParse(rawDate)?.toLocal();
      }
    }

    final orderId = int.tryParse(r['orderId']?.toString() ?? '') ?? 0;
    final amount = double.tryParse(r['totalAmount']?.toString() ?? '0') ?? 0.0;
    final dist = double.tryParse(r['distanceKm']?.toString() ?? '0') ?? 0.0;
    final driver = r['driverName']?.toString() ?? '';
    final plate = r['vehiclePlate']?.toString() ?? '';
    final locUrl = r['locationUrl']?.toString() ?? '';
    final custName = r['customerName']?.toString() ?? '-';
    final custPhone = r['customerPhone']?.toString() ?? '';
    final custAddr = r['customerAddress']?.toString() ?? '';

    return DeliveryDisplayItem(
      id: r['id']?.toString() ?? '',
      isActive: false,
      orderId: orderId,
      rawStatus: status,
      statusLabel: status == 'completed' ? '✅ จัดส่งเสร็จสิ้น' : status,
      statusColor: status == 'completed' ? Colors.green.shade700 : Colors.grey.shade700,
      statusIcon: isDelivery
          ? Icons.local_shipping_outlined
          : Icons.store_mall_directory_outlined,
      jobType: jobType,
      customerName: custName,
      customerPhone: custPhone,
      customerAddress: custAddr,
      dateTime: dt,
      totalAmount: amount,
      distanceKm: dist,
      fuelCost: calculatedFuelCost,
      driverName: driver,
      vehiclePlate: plate,
      locationUrl: locUrl,
      details: r['details']?.toString() ?? '',
      note: r['note']?.toString() ?? '',
      raw: r,
    );
  }
}
