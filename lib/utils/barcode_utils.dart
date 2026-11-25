import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smartpos_core/smartpos_core.dart';

class BarcodeUtils {
  static const String _prefKeyEnabled = 'barcode_fix_enabled';
  static const String _prefKeyMapping = 'barcode_custom_mapping';

  static Map<String, String> _activeMapping = {};
  static bool _isEnabled = true;
  static String _scannerSuffix = 'Enter';

  static bool get isEnabled => _isEnabled;
  static String get scannerSuffix => _scannerSuffix;

  /// Initialize and load settings from SharedPreferences.
  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _isEnabled = prefs.getBool(_prefKeyEnabled) ?? true;
    _scannerSuffix = prefs.getString('scanner_suffix') ?? 'Enter';

    final jsonString = prefs.getString(_prefKeyMapping);
    if (jsonString != null && jsonString.isNotEmpty) {
      try {
        final Map<String, dynamic> decoded = jsonDecode(jsonString);
        _activeMapping = Map<String, String>.from(decoded);
      } catch (_) {
        _activeMapping = Map.from(KedmaneeKeyboard.thaiToEng);
      }
    } else {
      _activeMapping = Map.from(KedmaneeKeyboard.thaiToEng);
    }
  }

  /// Save current mapping to SharedPreferences.
  static Future<void> saveSettings({
    required bool enabled,
    required Map<String, String> mapping,
    String suffix = 'Enter',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKeyEnabled, enabled);
    await prefs.setString(_prefKeyMapping, jsonEncode(mapping));
    await prefs.setString('scanner_suffix', suffix);

    _isEnabled = enabled;
    _activeMapping = Map.from(mapping);
    _scannerSuffix = suffix;
  }

  /// Reset to default Kedmanee mapping.
  static Future<void> resetToDefault() async {
    await saveSettings(
      enabled: _isEnabled,
      mapping: KedmaneeKeyboard.thaiToEng,
      suffix: _scannerSuffix,
    );
  }

  static Map<String, String> getCurrentMapping() =>
      Map.unmodifiable(_activeMapping);

  /// Convert Thai input string to English based on active mapping.
  static String fixThaiInput(String input) {
    if (!_isEnabled) return input;
    if (!isThaiInput(input)) return input;

    final map =
        _activeMapping.isNotEmpty ? _activeMapping : KedmaneeKeyboard.thaiToEng;
    return KedmaneeKeyboard.convertThaiToEng(input, customMapping: map);
  }

  /// Check if string contains Thai characters.
  static bool isThaiInput(String input) => RegExp(r'[\u0E00-\u0E7F]').hasMatch(input);
}
