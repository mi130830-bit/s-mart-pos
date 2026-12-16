import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A global singleton that allows payment_modal.dart to pass a "pending barcode",
/// shortcut key, or focus restoration signal back to the POS checkout screen
/// without needing a BuildContext bridge.
class PosReprintBarcodeRouter {
  PosReprintBarcodeRouter._();

  static final ValueNotifier<String?> instance = ValueNotifier<String?>(null);
  static final ValueNotifier<LogicalKeyboardKey?> shortcutInstance =
      ValueNotifier<LogicalKeyboardKey?>(null);
  static final ValueNotifier<int> focusTick = ValueNotifier<int>(0);

  /// Call this from payment_modal.dart after dialog closes with a scanned barcode.
  static void broadcast(String barcode) {
    debugPrint('📡 [PosReprintBarcodeRouter] broadcast: $barcode');
    instance.value = barcode;
  }

  /// Call this from pos_checkout_screen.dart after consuming the barcode.
  static void consume() {
    instance.value = null;
  }

  /// Call when a POS shortcut (F1-F9) is pressed while ReprintDialog is open.
  static void broadcastShortcut(LogicalKeyboardKey key) {
    shortcutInstance.value = key;
  }

  static void consumeShortcut() {
    shortcutInstance.value = null;
  }

  /// Request focus back to the POS barcode input after closing modal/dialogs.
  static void requestPosFocus() {
    focusTick.value++;
  }
}
