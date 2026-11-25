import 'package:smartpos_core/smartpos_core.dart';

/// Thai Keyboard Layout Converter (Kedmanee — Windows).
class ThaiKeyboardConverter {
  ThaiKeyboardConverter._();

  static String convert(String input) =>
      KedmaneeKeyboard.convertEngToThai(input);

  static bool isLikelyWrongLang(String input) =>
      KedmaneeKeyboard.isLikelyWrongLang(input);
}
