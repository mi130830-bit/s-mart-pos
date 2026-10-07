import 'package:flutter/material.dart';

class AlertService {
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  static OverlayEntry? _overlayEntry;
  static OverlayEntry? _paymentOverlayEntry;

  /// แสดงแถบแจ้งเตือนเงินเข้าสุดพรีเมียม (สีเขียว + ไอคอนกระเป๋าเงิน + ยอดเงินตัวใหญ่)
  static void showPaymentNotification({
    required double amount,
    required String sourceLabel,
    String? rawText,
    Duration duration = const Duration(seconds: 8),
  }) {
    final ctx = navigatorKey.currentContext;
    final overlayState = navigatorKey.currentState?.overlay ??
        (ctx != null ? Overlay.maybeOf(ctx) : null);
    if (overlayState == null) {
      debugPrint('⚠️ AlertService: OverlayState is null, cannot show payment notification');
      return;
    }

    _paymentOverlayEntry?.remove();
    _paymentOverlayEntry = null;

    final amountStr = (amount == amount.truncateToDouble())
        ? amount.toInt().toString()
        : amount.toStringAsFixed(2);
    final now = DateTime.now();
    final timeStr =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

    final entry = OverlayEntry(
      builder: (context) => Positioned(
        top: 32,
        right: 32,
        child: Material(
          color: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 400, minWidth: 320),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF15803D), Color(0xFF16A34A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black38,
                  blurRadius: 16,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.account_balance_wallet_rounded,
                      color: Colors.white, size: 30),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            sourceLabel,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            timeStr,
                            style: const TextStyle(
                              color: Colors.white60,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'ได้รับเงิน $amountStr บาท',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const Text(
                        'เรียบร้อยแล้วค่ะ',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    _paymentOverlayEntry = entry;
    overlayState.insert(entry);

    Future.delayed(duration, () {
      if (_paymentOverlayEntry == entry) {
        entry.remove();
        _paymentOverlayEntry = null;
      }
    });
  }


  static void show({
    BuildContext? context,
    required String message,
    required String type, // 'error', 'success', 'warning'
    Duration duration = const Duration(seconds: 3),
  }) {
    final ctx = context ?? navigatorKey.currentContext;
    final overlayState = (context != null ? Overlay.maybeOf(context) : null) ??
        navigatorKey.currentState?.overlay ??
        (ctx != null ? Overlay.maybeOf(ctx) : null);
    if (overlayState == null) {
      debugPrint(
          '⚠️ AlertService: OverlayState is null, cannot show toast: $message');
      return;
    }
    // Remove existing if any
    _overlayEntry?.remove();
    _overlayEntry = null;

    final entry = OverlayEntry(
      builder: (context) => Positioned(
        bottom: 20,
        left: 20,
        child: Material(
          color: Colors.transparent,
          child: _buildToast(message, type),
        ),
      ),
    );

    _overlayEntry = entry;
    overlayState.insert(entry);

    Future.delayed(duration, () {
      if (_overlayEntry == entry) {
        entry.remove();
        _overlayEntry = null;
      }
    });
  }

  static Widget _buildToast(String message, String type) {
    Color bg;
    IconData icon;
    Color textCol = Colors.white;

    switch (type) {
      case 'error':
        bg = Colors.red.shade600;
        icon = Icons.error_outline;
        break;
      case 'success':
        bg = Colors.green.shade600;
        icon = Icons.check_circle_outline;
        break;
      case 'warning':
        bg = Colors.amber.shade700;
        icon = Icons.warning_amber_rounded;
        break;
      default:
        bg = Colors.grey.shade800;
        icon = Icons.info_outline;
    }

    return Container(
      constraints: const BoxConstraints(
          maxWidth: 350), // Limit max width but allow undefined min width
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        boxShadow: const [
          BoxShadow(
            color: Colors.black26,
            blurRadius: 8,
            offset: Offset(0, 4),
          )
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: textCol, size: 24),
          const SizedBox(width: 12),
          Flexible(
            fit: FlexFit.loose,
            child: Text(
              message,
              style: TextStyle(color: textCol, fontSize: 14),
              softWrap: true,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          // Close button? strictly auto-dismiss for now
        ],
      ),
    );
  }
}
