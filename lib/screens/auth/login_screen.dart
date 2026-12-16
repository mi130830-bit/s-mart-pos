import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/auth_provider.dart';
import '../../state/theme_provider.dart';
import '../../theme/app_theme.dart';
import '../settings/initial_setup_screen.dart';
import '../../services/alert_service.dart';
import '../pos/pos_state_manager.dart';
import '../../widgets/common/custom_text_field.dart';
import '../../widgets/common/custom_buttons.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isObscure = true;
  bool _rememberMe = false;

  @override
  void initState() {
    super.initState();
    debugPrint('🔐 [LoginScreen] initState Called');
    _loadCredentials();
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCredentials() async {
    final creds = await ref.read(authProvider.notifier).loadSavedCredentials();
    if (!mounted) return;
    if (creds['username']!.isNotEmpty) {
      setState(() {
        _usernameCtrl.text = creds['username']!;
        _passwordCtrl.text = creds['password']!;
        _rememberMe = true;
      });
    }
  }

  void _handleLogin() async {
    if (_formKey.currentState!.validate()) {
      final success = await ref.read(authProvider.notifier).login(
        _usernameCtrl.text.trim(),
        _passwordCtrl.text.trim(),
        rememberMe: _rememberMe,
      );
      if (!success) {
        if (!mounted) return;
        AlertService.show(
          context: context,
          message: 'ชื่อผู้ใช้หรือรหัสผ่านไม่ถูกต้อง',
          type: 'error',
        );
      } else {
        if (!mounted) return;
        AlertService.show(
          context: context,
          message: 'เข้าสู่ระบบสำเร็จ',
          type: 'success',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final posState = ref.watch(posProvider);
    final themeState = ref.watch(themeProvider);
    final primaryColor = Theme.of(context).colorScheme.primary;
    final bool isEmerald = themeState.colorTheme == AppColorTheme.emeraldGold;
    debugPrint('🔐 [LoginScreen] Building UI...');

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isEmerald
                ? const [Color(0xFF064E3B), Color(0xFF059669)]
                : [Colors.indigo.shade800, Colors.indigo.shade400],
          ),
        ),
        child: Center(
          child: Card(
            elevation: 10,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Container(
              width: 400,
              padding: const EdgeInsets.all(40),
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.store, size: 80, color: primaryColor),
                    const SizedBox(height: 20),
                    Text(
                      'S_MartPOS',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        color: primaryColor,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'เข้าสู่ระบบ ${posState.shopName}',
                      style: TextStyle(
                        fontSize: 16,
                        color: primaryColor,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'เข้าสู่ระบบเพื่อใช้งาน',
                      style: TextStyle(color: Colors.grey),
                    ),
                    const SizedBox(height: 30),
                    CustomTextField(
                      controller: _usernameCtrl,
                      label: 'ชื่อผู้ใช้',
                      prefixIcon: Icons.person,
                      validator: (v) =>
                          v!.isEmpty ? 'กรุณากรอกชื่อผู้ใช้' : null,
                      onSubmitted: (_) => _handleLogin(),
                    ),
                    const SizedBox(height: 20),
                    CustomTextField(
                      controller: _passwordCtrl,
                      label: 'รหัสผ่าน',
                      obscureText: _isObscure,
                      prefixIcon: Icons.lock,
                      suffixIcon: IconButton(
                        icon: Icon(
                          _isObscure
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                        onPressed: () =>
                            setState(() => _isObscure = !_isObscure),
                      ),
                      validator: (v) =>
                          v!.isEmpty ? 'กรุณากรอกรหัสผ่าน' : null,
                      onSubmitted: (_) => _handleLogin(),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Checkbox(
                          value: _rememberMe,
                          onChanged: (val) {
                            setState(() {
                              _rememberMe = val ?? false;
                            });
                          },
                          activeColor: primaryColor,
                        ),
                        const Text('จดจำรหัสผ่าน'),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: CustomButton(
                        label: 'เข้าสู่ระบบ',
                        onPressed: authState.isLoading ? null : _handleLogin,
                        isLoading: authState.isLoading,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const InitialSetupScreen(),
                          ),
                        );
                      },
                      icon: const Icon(
                        Icons.settings,
                        size: 16,
                        color: Colors.grey,
                      ),
                      label: const Text(
                        'ตั้งค่าการเชื่อมต่อ / แก้ไข IP (Connection Setup)',
                        style: TextStyle(
                          color: Colors.redAccent,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          decoration: TextDecoration.underline,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
