import 'package:flutter/foundation.dart';
import '../customer_display_service.dart';
import '../printing/receipt_service.dart';
import '../cashier_feed_service.dart';
import '../../models/order_item.dart';

class HardwareService {
  // Singleton
  static final HardwareService _instance = HardwareService._internal();
  factory HardwareService() => _instance;
  HardwareService._internal();

  final CustomerDisplayService _displayService = CustomerDisplayService();
  final ReceiptService _receiptService = ReceiptService();
  final CashierFeedService _cashierFeedService = CashierFeedService();

  // --- Customer Display ---
  bool _suppressDisplayUpdate = false;

  void setSuppressDisplay(bool value) {
    _suppressDisplayUpdate = value;
  }

  Future<void> openDisplay() async {
    await _displayService.openDisplay();
  }

  void closeDisplay() {
    _displayService.closeDisplay();
  }

  void updateCart({
    required double grandTotal,
    required List<OrderItem> items,
    double received = 0.0,
    double change = 0.0,
  }) {
    if (_suppressDisplayUpdate) return;
    _displayService.updateCart(
      total: grandTotal,
      items: items,
      received: received,
      change: change,
    );
    _cashierFeedService.updateCart(
      total: grandTotal,
      itemCount: items.length,
      received: received,
      change: change,
    );
  }

  void showIdle() {
    if (_suppressDisplayUpdate) return;
    _displayService.showIdle();
    _cashierFeedService.showIdle();
  }

  Future<void> showSuccess({
    required double received,
    required double change,
    required double total,
    required List<OrderItem> items,
  }) async {
    await _displayService.showSuccess(
      received: received,
      change: change,
      total: total,
      items: items,
    );
    _cashierFeedService.showSuccess(
      total: total,
      received: received,
      change: change,
      itemCount: items.length,
    );
  }

  Future<void> showQrCode({
    required String qrData,
    required double amount,
    required double total,
    required List<OrderItem> items,
  }) async {
    _suppressDisplayUpdate = false;
    await _displayService.showQrCode(
      qrData: qrData,
      amount: amount,
      total: total,
      items: items,
      received: amount,
      change: 0.0,
    );
    _cashierFeedService.showQrCode(
      total: total,
      qrData: qrData,
      itemCount: items.length,
    );
  }

  /// ✍️ ส่งคำสั่งขอลายเซ็นไปยังจอ ESP32 เมื่อลงบัญชี
  void requestSignature({
    required double total,
    String customerName = 'ลูกค้าลงบัญชี',
    int itemCount = 0,
  }) {
    _cashierFeedService.requestSignature(
      total: total,
      customerName: customerName,
      itemCount: itemCount,
    );
  }

  /// ✍️ ดึงภาพลายเซ็นล่าสุดจากจอ ESP32 สำหรับพิมพ์ลงบิล (one-time: ล้างออกอัตโนมัติหลังอ่าน)
  Future<Uint8List?> fetchLatestSignature() async {
    return await _cashierFeedService.fetchLatestSignature();
  }

  /// 🧹 ล้างลายเซ็นที่ค้างบน Backend (เรียกเมื่อปิดบิลโดยไม่มีการเซ็น)
  void clearSignature() {
    _cashierFeedService.clearSignature();
  }

  // --- Cash Drawer ---
  Future<void> openDrawer() async {
    try {
      await _receiptService.openDrawer();
    } catch (e) {
      debugPrint('HardwareService: Failed to open drawer: $e');
    }
  }
}
