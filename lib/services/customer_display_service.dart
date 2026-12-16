import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:screen_retriever/screen_retriever.dart';
import '../models/order_item.dart';

class CustomerDisplayService {
  static final CustomerDisplayService _instance =
      CustomerDisplayService._internal();

  factory CustomerDisplayService() {
    return _instance;
  }

  CustomerDisplayService._internal();

  dynamic _windowId; // ใช้ dynamic เพราะอาจเป็น int หรือ String (UUID)
  bool get isOpen => _windowId != null;




  /// ✅ ส่งคำสั่งสั่งโหลดการตั้งค่าใหม่ (ใช้เมื่อมีการซิงก์จาก SyncService)
  Future<void> reloadSettings() async {
    final win = await _findCustomerDisplayWindow();
    if (win == null) return;
    try {
      await win.invokeMethod('reload_settings', '{}');
    } catch (e) {
      debugPrint('⚠️ Error sending reload to customer display: $e');
      _windowId = null;
    }
  }

  /// ค้นหาหน้าต่าง Customer Display ที่เปิดอยู่จริง (เช็กจาก arguments เพื่อไม่สับสนกับหน้าต่างหลักที่มี UUID)
  Future<WindowController?> _findCustomerDisplayWindow() async {
    try {
      final all = await WindowController.getAll();
      for (final w in all) {
        if (w.arguments.contains('customer_display')) {
          _windowId = w.windowId;
          return w;
        }
      }
    } catch (e) {
      debugPrint('⚠️ Error querying windows: $e');
    }
    _windowId = null;
    return null;
  }

  /// เขียนข้อมูลผ่าน IPC (Method Channel)
  Future<void> _sendToWindow(Map<String, dynamic> data) async {
    final win = await _findCustomerDisplayWindow();
    if (win == null) {
      return;
    }

    try {
      await win.invokeMethod('update_state', jsonEncode(data));
    } catch (e) {
      debugPrint('⚠️ Error sending data to customer display: $e');
      _windowId = null;
    }
  }

  /// ✅ Update Font Size in Real-time
  Future<void> updateFontSize(double fontSize) async {
    await reloadSettings();
  }

  /// เปิดหน้าต่างลูกค้า (คืนค่า true หากเปิดสำเร็จหรือเปิดอยู่แล้ว)
  Future<bool> openDisplay() async {
    // 1. หากหน้าต่างที่ 2 เปิดอยู่แล้วจริง ให้ดึงขึ้นมาแสดงด้านหน้า
    final existing = await _findCustomerDisplayWindow();
    if (existing != null) {
      try {
        await existing.show();
        return true;
      } catch (_) {
        _windowId = null;
      }
    }

    try {
      double x = 80;
      double y = 60;
      double width = 1150;
      double height = 680;
      bool useFullscreen = false;

      try {
        List<Display> displays =
            await ScreenRetriever.instance.getAllDisplays();
        if (displays.length > 1) {
          Display? targetDisplay;

          // สูตรใหม่: หาจอที่ตำแหน่งไม่ใช่ (0,0) ซึ่งมักจะเป็นจอที่ 2
          try {
            targetDisplay = displays.firstWhere(
              (d) {
                final dx = d.visiblePosition?.dx ?? 0;
                final dy = d.visiblePosition?.dy ?? 0;
                // เลือกจอที่ไม่อยู่ที่จุด 0,0
                return dx != 0 || dy != 0;
              },
              orElse: () => displays.last, // ถ้าไม่เจอ ให้ใช้จอล่างสุดในลิสต์
            );
          } catch (e) {
            targetDisplay = displays.last;
          }

          final pos = targetDisplay.visiblePosition;
          x = pos?.dx ?? 0;
          y = pos?.dy ?? 0;

          width = targetDisplay.size.width;
          height = targetDisplay.size.height;
          useFullscreen = true;

          // Fallback: ถ้ายังได้ 0,0 แต่มีมากกว่า 1 จอ ให้เดาว่าจอ 2 อยู่ขวาของจอหลัก
          if (x == 0 && y == 0) {
            if (displays.isNotEmpty) {
              x = displays.first.size.width;
            } else {
              x = 1920; // Default fallback
            }
          }

          debugPrint('🖥️ Target Display (2nd monitor): $x,$y ($width x $height)');
        } else if (displays.length == 1) {
          // ต่อหน้าจอเดียว: เปิดเป็นหน้าต่างปกติขนาดพอดีกึ่งกลางจอ ลาก/ปิด/สลับทดสอบง่าย
          final primary = displays.first;
          width = (primary.size.width * 0.82).clamp(900.0, 1280.0);
          height = (primary.size.height * 0.82).clamp(600.0, 760.0);
          final px = primary.visiblePosition?.dx ?? 0.0;
          final py = primary.visiblePosition?.dy ?? 0.0;
          x = px + ((primary.size.width - width) / 2).roundToDouble();
          y = py + ((primary.size.height - height) / 2).roundToDouble();
          useFullscreen = false;
          debugPrint('🖥️ Single Monitor Windowed Display: $x,$y ($width x $height)');
        }
      } catch (e) {
        debugPrint('Screen Retriever Error: $e');
      }

      final args = {
        'args1': 'customer_display',
        'width': width,
        'height': height,
        'x': x,
        'y': y,
        'fullscreen': useFullscreen,
      };

      final window = await WindowController.create(
          WindowConfiguration(arguments: jsonEncode(args)));

      _windowId = window.windowId;
      debugPrint('🚀 Customer Display Created: ID=$_windowId');

      await Future.delayed(const Duration(milliseconds: 300));
      await window.show();

      // รอให้หน้าต่างลูก init() ลงทะเบียน MethodChannel เสร็จก่อนส่งสถานะเริ่มต้น
      await Future.delayed(const Duration(milliseconds: 250));
      await showIdle();
      return true;
    } catch (e) {
      debugPrint('Error opening customer display: $e');
      _windowId = null;
      return false;
    }
  }

  /// ปิดหน้าต่าง
  Future<void> closeDisplay() async {
    final win = await _findCustomerDisplayWindow();
    if (win != null) {
      try {
        await win.invokeMethod('close', '{}');
      } catch (e) {
        debugPrint('Error closing display: $e');
      }
    }
    _windowId = null;
  }

  Future<void> updateCart({
    required double total,
    required List<OrderItem> items,
    double subTotal = 0.0,
    double discount = 0.0,
    double received = 0.0,
    double change = 0.0,
    String? customerName,
    int? customerPoints,
  }) async {
    final mappedItems = items.map((item) {
      return {
        'name': item.productName,
        'qty': item.quantity.toDouble(),
        'price': item.price.toDouble(),
        'total': item.total.toDouble(),
      };
    }).toList();

    await _sendToWindow({
      'state': 'active',
      'total': total,
      'subTotal': subTotal,
      'discount': discount,
      'received': received,
      'change': change,
      'customerName': customerName,
      'customerPoints': customerPoints,
      'items': mappedItems,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> showIdle() async {
    await _sendToWindow({
      'state': 'idle',
      'total': 0.0,
      'subTotal': 0.0,
      'discount': 0.0,
      'customerName': null,
      'customerPoints': null,
      'items': [],
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> showCheckoutSummary({
    required String qrData,
    required double amount,
    required double total,
    required List<OrderItem> items,
    double subTotal = 0.0,
    double discount = 0.0,
    double received = 0.0,
    double change = 0.0,
    String? customerName,
    int? customerPoints,
  }) async {
    final mappedItems = items.map((item) {
      return {
        'name': item.productName,
        'qty': item.quantity.toDouble(),
        'price': item.price.toDouble(),
        'total': item.total.toDouble(),
      };
    }).toList();

    await _sendToWindow({
      'state': 'payment',
      'qrData': qrData,
      'amount': amount,
      'total': total,
      'subTotal': subTotal,
      'discount': discount,
      'received': received,
      'change': change,
      'customerName': customerName,
      'customerPoints': customerPoints,
      'items': mappedItems,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> showQrCode({
    required String qrData,
    required double amount,
    required double total,
    required List<OrderItem> items,
    double subTotal = 0.0,
    double discount = 0.0,
    double received = 0.0,
    double change = 0.0,
    String? customerName,
    int? customerPoints,
  }) async {
    await showCheckoutSummary(
      qrData: qrData,
      amount: amount,
      total: total,
      items: items,
      subTotal: subTotal,
      discount: discount,
      received: received,
      change: change,
      customerName: customerName,
      customerPoints: customerPoints,
    );
  }

  Future<void> showSuccess({
    double received = 0.0,
    double change = 0.0,
    double total = 0.0,
    double subTotal = 0.0,
    double discount = 0.0,
    String? customerName,
    int? customerPoints,
    List<OrderItem> items = const [],
  }) async {
    final mappedItems = items.map((item) {
      return {
        'name': item.productName,
        'qty': item.quantity.toDouble(),
        'price': item.price.toDouble(),
        'total': item.total.toDouble(),
      };
    }).toList();

    await _sendToWindow({
      'state': 'success',
      'total': total,
      'subTotal': subTotal,
      'discount': discount,
      'received': received,
      'change': change,
      'customerName': customerName,
      'customerPoints': customerPoints,
      'items': mappedItems,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    // Removed auto-reset to idle
  }
}
