import 'package:flutter/material.dart';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import '../../services/settings_service.dart';
import '../../services/alert_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../pos/pos_state_manager.dart';
import '../../widgets/common/custom_text_field.dart';
import '../../widgets/common/custom_buttons.dart';

class ShopInfoScreen extends ConsumerStatefulWidget {
  const ShopInfoScreen({super.key});

  @override
  ConsumerState<ShopInfoScreen> createState() => _ShopInfoScreenState();
}

class _ShopInfoScreenState extends ConsumerState<ShopInfoScreen> {
  final TextEditingController _shopNameController = TextEditingController();
  final TextEditingController _shopAddressController = TextEditingController();
  final TextEditingController _shopTaxIdController = TextEditingController();
  final TextEditingController _shopFooterController = TextEditingController();
  // 80mm Specific
  final TextEditingController _shopName80mmController = TextEditingController();
  final TextEditingController _shopAddress80mmController =
      TextEditingController();
  final TextEditingController _shopPhoneController = TextEditingController();

  String? _logoPath; // For holding the logo path
  Uint8List? _logoBytes; // Synced Base64 fallback when local file path isn't on this PC
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final settings = SettingsService();
    // ✅ Ensure fresh data from DB
    await settings.loadSettings();

    // Assuming settings are initialized
    if (!mounted) return;
    setState(() {
      _shopNameController.text = settings.shopName;
      _shopAddressController.text = settings.shopAddress;
      _shopTaxIdController.text = settings.shopTaxId;
      _shopFooterController.text = settings.shopFooter;

      _shopName80mmController.text = settings.shopShortName;
      _shopAddress80mmController.text = settings.shopShortAddress;
      _shopPhoneController.text = settings.shopPhone;
      _logoPath = settings.shopLogoPath;
      _logoBytes = _decodeLogoBytes(settings.shopLogoBase64);

      _isLoading = false;
    });
  }

  Uint8List? _decodeLogoBytes(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return base64Decode(raw.trim());
    } catch (_) {
      return null;
    }
  }

  ImageProvider? _resolveLogoImageProvider() {
    final path = _logoPath;
    if (path != null && path.isNotEmpty) {
      final file = File(path);
      if (file.existsSync()) {
        return FileImage(file);
      }
    }
    final bytes = _logoBytes;
    if (bytes != null && bytes.isNotEmpty) {
      return MemoryImage(bytes);
    }
    return null;
  }

  Future<void> _saveSettings() async {
    final settings = SettingsService();

    try {
      await settings.set('shop_name', _shopNameController.text);
      await settings.set('shop_address', _shopAddressController.text);
      await settings.set('shop_phone', _shopPhoneController.text);
      await settings.set('shop_tax_id', _shopTaxIdController.text);
      await settings.set('shop_footer', _shopFooterController.text);

      await settings.set('shop_short_name', _shopName80mmController.text);
      await settings.set('shop_short_address', _shopAddress80mmController.text);

      if (_logoPath != null) {
        await settings.set('shop_logo_path', _logoPath!);

        // ✅ Save as Base64 for syncing to other clients
        try {
          final file = File(_logoPath!);
          if (await file.exists()) {
            final bytes = await file.readAsBytes();
            _logoBytes = bytes;
            final base64String = base64Encode(bytes);
            await settings.set('shop_logo_base64', base64String);
          }
        } catch (e) {
          debugPrint('Error saving logo base64: $e');
        }
      }

      if (mounted) {
        // Refresh provider if needed (though SettingsService handles memory cache)
        ref.read(posProvider.notifier).refreshGeneralSettings();
      }

      if (!mounted) return;
      AlertService.show(
        context: context,
        message: 'บันทึกข้อมูลร้านค้าเรียบร้อย (Saved Globally)',
        type: 'success',
      );
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'บันทึกข้อมูลไม่สำเร็จ: $e',
          type: 'error',
        );
      }
    }
  }

  Future<void> _pickLogo() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );

      if (result != null && result.files.single.path != null) {
        setState(() {
          // ✅ Fix: Replace Backslash with Forward Slash to avoid MySQL escape issues
          _logoPath = result.files.single.path!.replaceAll(r'\', '/');
        });
      }
    } catch (e) {
      debugPrint('Error picking logo: $e');
    }
  }

  @override
  void dispose() {
    _shopNameController.dispose();
    _shopAddressController.dispose();
    _shopTaxIdController.dispose();
    _shopFooterController.dispose();
    _shopName80mmController.dispose();
    _shopAddress80mmController.dispose();
    _shopPhoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final logoProvider = _resolveLogoImageProvider();
    return Scaffold(
      appBar: AppBar(
        title: const Text('ข้อมูลร้านค้า (Shop Profile)'),
        actions: [
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: _saveSettings,
            tooltip: 'บันทึก',
          )
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Card(
                elevation: 2,
                child: Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    children: [
                      GestureDetector(
                        onTap: _pickLogo,
                        child: CircleAvatar(
                          radius: 40,
                          backgroundColor: Colors.grey[200],
                          backgroundImage: logoProvider,
                          onBackgroundImageError:
                              logoProvider != null ? (_, __) {} : null,
                          child: logoProvider == null
                              ? const Icon(Icons.add_a_photo,
                                  size: 30, color: Colors.grey)
                              : null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextButton(
                          onPressed: _pickLogo,
                          child: const Text('เปลี่ยนโลโก้ร้าน')),
                      const SizedBox(height: 20),
                      CustomTextField(
                        controller: _shopNameController,
                        label: 'ชื่อร้านค้า (Shop Name)',
                        prefixIcon: Icons.branding_watermark,
                      ),
                      const SizedBox(height: 20),
                      CustomTextField(
                        controller: _shopAddressController,
                        maxLines: 3,
                        label: 'ที่อยู่ร้านค้า (Address)',
                        prefixIcon: Icons.location_on,
                      ),
                      const SizedBox(height: 20),
                      CustomTextField(
                        controller: _shopTaxIdController,
                        keyboardType: TextInputType.number,
                        label: 'เลขประจำตัวผู้เสียภาษี (Tax ID)',
                        prefixIcon: Icons.confirmation_number,
                      ),
                      const SizedBox(height: 20),
                      CustomTextField(
                        controller: _shopFooterController,
                        label: 'ข้อความท้ายบิล (Footer Message)',
                        prefixIcon: Icons.message,
                        hint: 'เช่น ขอบคุณที่ใช้บริการ, สินค้ารับประกัน 7 วัน',
                      ),
                      const SizedBox(height: 20),
                      CustomTextField(
                        controller: _shopPhoneController,
                        label: 'เบอร์โทรศัพท์ร้าน (Shop Phone)',
                        prefixIcon: Icons.phone,
                      ),
                      const SizedBox(height: 30),
                      const Divider(),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          'สำหรับใบเสร็จอย่างย่อ 80mm (For 80mm Slip)',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.teal),
                        ),
                      ),
                      CustomTextField(
                        controller: _shopName80mmController,
                        label: 'ชื่อร้าน (80mm) - สั้นๆ',
                        prefixIcon: Icons.receipt,
                        hint: 'ใช้ชื่อปกติถ้าไม่ระบุ',
                      ),
                      const SizedBox(height: 20),
                      CustomTextField(
                        controller: _shopAddress80mmController,
                        maxLines: 2,
                        label: 'ที่อยู่ (80mm) - กระชับ',
                        prefixIcon: Icons.location_on_outlined,
                        hint: 'ใช้ที่อยู่ปกติถ้าไม่ระบุ',
                      ),
                      const SizedBox(height: 30),
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: CustomButton(
                          onPressed: _saveSettings,
                          icon: Icons.save,
                          label: 'บันทึกข้อมูล',
                          type: ButtonType.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
