import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'screens/home_screen.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // กำหนด SQLite FFI หากรันบนเครื่อง Windows หรือ Linux desktop
  if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  runApp(const CheckRakhaApp());
}

class CheckRakhaApp extends StatelessWidget {
  const CheckRakhaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ช่วยกันเช็คราคา',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const HomeScreen(),
    );
  }
}
