import 'package:flutter/material.dart';

/// โทนสีหลักของโปรแกรมทั้งหมด (คลุมหน้าจอหลัก + หน้าต่างลูกค้าจอที่ 2)
enum AppColorTheme {
  classicBlue,
  emeraldGold;

  String get storageKey {
    switch (this) {
      case AppColorTheme.classicBlue:
        return 'classic_blue';
      case AppColorTheme.emeraldGold:
        return 'emerald_gold';
    }
  }

  String get label {
    switch (this) {
      case AppColorTheme.classicBlue:
        return 'น้ำเงิน-ฟ้า เดิม (Classic Blue)';
      case AppColorTheme.emeraldGold:
        return 'เขียว-เหลือง ใหม่ (Emerald Gold)';
    }
  }

  String get subtitle {
    switch (this) {
      case AppColorTheme.classicBlue:
        return 'โทนฟ้า-น้ำเงินมาตรฐานดั้งเดิม (ค่าเริ่มต้น)';
      case AppColorTheme.emeraldGold:
        return 'โทนเขียวเข้มมรกต ตัดเน้นสีเหลืองทอง';
    }
  }

  Color get previewPrimary {
    switch (this) {
      case AppColorTheme.classicBlue:
        return const Color(0xFF1565C0);
      case AppColorTheme.emeraldGold:
        return const Color(0xFF047857);
    }
  }

  Color get previewAccent {
    switch (this) {
      case AppColorTheme.classicBlue:
        return const Color(0xFF64B5F6);
      case AppColorTheme.emeraldGold:
        return const Color(0xFFFBBF24);
    }
  }

  static AppColorTheme fromKey(String? key) {
    if (key == 'emerald_gold') return AppColorTheme.emeraldGold;
    return AppColorTheme.classicBlue;
  }
}

/// ชุดสีสำหรับหน้าต่างฝั่งลูกค้า (Customer Display) ทั้งโหมดยิงสินค้าและโหมดคิดเงินสไตล์ CJ
@immutable
class CustomerDisplayPalette {
  final Color idleCircleBg;
  final Color idleIconColor;
  final Color idleTitleColor;

  final List<Color> topBannerGradient;
  final Color topBannerIconBg;
  final Color topBannerIconColor;
  final Color topBannerTitleColor;
  final Color topBannerSubtitleColor;

  final Color promoBadgeBg;
  final Color promoBadgeBorder;
  final Color promoBadgeIcon;
  final Color promoBadgeText;

  final List<Color> tableHeaderGradient;
  final Color tableHeaderBottomBorder;
  final Color tableAltRowBg;
  final Color tableRowBorder;
  final Color tableTextDark;
  final Color tableTotalColor;

  final List<Color> summaryGradient;
  final Color summaryBottomBorder;
  final Color summaryTotalText;

  final Color rightPanelBg;
  final Color bankNameColor;

  // สำหรับหน้าคิดเงินสไตล์ CJ (CjCheckoutView)
  final Color cjSidebarBg;
  final Color cjSidebarBorder;
  final List<Color> cjStoreCardGradient;
  final Color cjStoreCardBorder;
  final Color cjStoreIconBg;
  final Color cjStoreIconColor;
  final Color cjStoreTitleColor;
  final Color cjNoticeBg;
  final Color cjNoticeBorder;
  final Color cjNoticeText;

  final List<Color> cjHeaderGradient;
  final Color cjHeaderBottomBorder;
  final Color cjHeaderAmountText;

  final Color cjInfoBorder;
  final Color cjDiscountHighlight;
  final Color cjPointsHighlight;

  final Color cjShopNameColor;
  final Color cjBankFallbackBg;
  final Color cjBankFallbackBorder;
  final Color cjBankFallbackIcon;

  final Color cjChangePillBg;
  final Color cjChangePillBorder;
  final Color cjChangePillText;

  const CustomerDisplayPalette({
    required this.idleCircleBg,
    required this.idleIconColor,
    required this.idleTitleColor,
    required this.topBannerGradient,
    required this.topBannerIconBg,
    required this.topBannerIconColor,
    required this.topBannerTitleColor,
    required this.topBannerSubtitleColor,
    required this.promoBadgeBg,
    required this.promoBadgeBorder,
    required this.promoBadgeIcon,
    required this.promoBadgeText,
    required this.tableHeaderGradient,
    required this.tableHeaderBottomBorder,
    required this.tableAltRowBg,
    required this.tableRowBorder,
    required this.tableTextDark,
    required this.tableTotalColor,
    required this.summaryGradient,
    required this.summaryBottomBorder,
    required this.summaryTotalText,
    required this.rightPanelBg,
    required this.bankNameColor,
    required this.cjSidebarBg,
    required this.cjSidebarBorder,
    required this.cjStoreCardGradient,
    required this.cjStoreCardBorder,
    required this.cjStoreIconBg,
    required this.cjStoreIconColor,
    required this.cjStoreTitleColor,
    required this.cjNoticeBg,
    required this.cjNoticeBorder,
    required this.cjNoticeText,
    required this.cjHeaderGradient,
    required this.cjHeaderBottomBorder,
    required this.cjHeaderAmountText,
    required this.cjInfoBorder,
    required this.cjDiscountHighlight,
    required this.cjPointsHighlight,
    required this.cjShopNameColor,
    required this.cjBankFallbackBg,
    required this.cjBankFallbackBorder,
    required this.cjBankFallbackIcon,
    required this.cjChangePillBg,
    required this.cjChangePillBorder,
    required this.cjChangePillText,
  });

  factory CustomerDisplayPalette.of(AppColorTheme theme) {
    switch (theme) {
      case AppColorTheme.emeraldGold:
        return const CustomerDisplayPalette(
          idleCircleBg: Color(0x1A047857),
          idleIconColor: Color(0xB3047857),
          idleTitleColor: Color(0xFF065F46),
          topBannerGradient: [Color(0xFFECFDF5), Color(0xFFD1FAE5)],
          topBannerIconBg: Color(0xFF047857),
          topBannerIconColor: Color(0xFFFDE047),
          topBannerTitleColor: Color(0xFF064E3B),
          topBannerSubtitleColor: Color(0xFF047857),
          promoBadgeBg: Color(0xFFFEF9C3),
          promoBadgeBorder: Color(0xFFFBBF24),
          promoBadgeIcon: Color(0xFFD97706),
          promoBadgeText: Color(0xFF92400E),
          tableHeaderGradient: [Color(0xFF065F46), Color(0xFF047857)],
          tableHeaderBottomBorder: Color(0xFFFBBF24),
          tableAltRowBg: Color(0xFFF0FDF4),
          tableRowBorder: Color(0xFFD1FAE5),
          tableTextDark: Color(0xFF064E3B),
          tableTotalColor: Color(0xFF047857),
          summaryGradient: [
            Color(0xFF064E3B),
            Color(0xFF047857),
            Color(0xFF059669),
          ],
          summaryBottomBorder: Color(0xFFFBBF24),
          summaryTotalText: Color(0xFFFDE047),
          rightPanelBg: Color(0xFFECFDF5),
          bankNameColor: Color(0xFF065F46),
          cjSidebarBg: Color(0xFFECFDF5),
          cjSidebarBorder: Color(0xFFA7F3D0),
          cjStoreCardGradient: [Color(0xFFFEFCE8), Color(0xFFECFDF5)],
          cjStoreCardBorder: Color(0xFFFCD34D),
          cjStoreIconBg: Color(0xFF047857),
          cjStoreIconColor: Color(0xFFFDE047),
          cjStoreTitleColor: Color(0xFF065F46),
          cjNoticeBg: Color(0xFFFEF3C7),
          cjNoticeBorder: Color(0xFFFBBF24),
          cjNoticeText: Color(0xFF92400E),
          cjHeaderGradient: [
            Color(0xFF064E3B),
            Color(0xFF047857),
            Color(0xFF059669),
          ],
          cjHeaderBottomBorder: Color(0xFFFBBF24),
          cjHeaderAmountText: Color(0xFFFDE047),
          cjInfoBorder: Color(0xFFD1FAE5),
          cjDiscountHighlight: Color(0xFF047857),
          cjPointsHighlight: Color(0xFFB45309),
          cjShopNameColor: Color(0xFF065F46),
          cjBankFallbackBg: Color(0xFFECFDF5),
          cjBankFallbackBorder: Color(0xFFA7F3D0),
          cjBankFallbackIcon: Color(0xFF047857),
          cjChangePillBg: Color(0xFFFEF9C3),
          cjChangePillBorder: Color(0xFFF59E0B),
          cjChangePillText: Color(0xFF065F46),
        );

      case AppColorTheme.classicBlue:
        return const CustomerDisplayPalette(
          idleCircleBg: Color(0x141565C0),
          idleIconColor: Color(0x801565C0),
          idleTitleColor: Color(0xFF1565C0),
          topBannerGradient: [Color(0xFFE3F2FD), Color(0xFFBBDEFB)],
          topBannerIconBg: Colors.white,
          topBannerIconColor: Color(0xFF1565C0),
          topBannerTitleColor: Color(0xFF0D47A1),
          topBannerSubtitleColor: Color(0xFF1565C0),
          promoBadgeBg: Color(0xFFFFF3E0),
          promoBadgeBorder: Color(0xFFFFB74D),
          promoBadgeIcon: Colors.orange,
          promoBadgeText: Colors.deepOrange,
          tableHeaderGradient: [Color(0xFF1565C0), Color(0xFF1976D2)],
          tableHeaderBottomBorder: Color(0xFF64B5F6),
          tableAltRowBg: Color(0xFFF5F8FF),
          tableRowBorder: Color(0xFFE3EAF5),
          tableTextDark: Color(0xFF1A237E),
          tableTotalColor: Color(0xFF1565C0),
          summaryGradient: [Color(0xFF0D47A1), Color(0xFF1565C0)],
          summaryBottomBorder: Color(0xFF64B5F6),
          summaryTotalText: Colors.white,
          rightPanelBg: Color(0xFFECEFF1),
          bankNameColor: Color(0xFF1565C0),
          cjSidebarBg: Color(0xFFF1F5F9),
          cjSidebarBorder: Color(0xFFCBD5E1),
          cjStoreCardGradient: [Color(0xFFEFF6FF), Color(0xFFF8FAFC)],
          cjStoreCardBorder: Color(0xFF93C5FD),
          cjStoreIconBg: Color(0xFF1565C0),
          cjStoreIconColor: Colors.white,
          cjStoreTitleColor: Color(0xFF0D47A1),
          cjNoticeBg: Color(0xFFE3F2FD),
          cjNoticeBorder: Color(0xFF90CAF9),
          cjNoticeText: Color(0xFF0D47A1),
          cjHeaderGradient: [
            Color(0xFF0D47A1),
            Color(0xFF1565C0),
            Color(0xFF1976D2),
          ],
          cjHeaderBottomBorder: Color(0xFF64B5F6),
          cjHeaderAmountText: Colors.white,
          cjInfoBorder: Color(0xFFDBEAFE),
          cjDiscountHighlight: Color(0xFF1565C0),
          cjPointsHighlight: Color(0xFF1D4ED8),
          cjShopNameColor: Color(0xFF0D47A1),
          cjBankFallbackBg: Color(0xFFE3F2FD),
          cjBankFallbackBorder: Color(0xFF90CAF9),
          cjBankFallbackIcon: Color(0xFF1565C0),
          cjChangePillBg: Color(0xFFE3F2FD),
          cjChangePillBorder: Color(0xFF42A5F5),
          cjChangePillText: Color(0xFF0D47A1),
        );
    }
  }
}

class AppTheme {
  // Default Primary Colors (Backward Compatibility)
  static const Color primaryColor = Colors.indigo;
  static const Color secondaryColor = Colors.teal;
  static const Color errorColor = Colors.red;

  static ThemeData get lightTheme => lightThemeFor(AppColorTheme.classicBlue);
  static ThemeData get darkTheme => darkThemeFor(AppColorTheme.classicBlue);

  static ThemeData lightThemeFor(AppColorTheme colorTheme) {
    final bool isEmerald = colorTheme == AppColorTheme.emeraldGold;
    final Color primary =
        isEmerald ? const Color(0xFF047857) : primaryColor;
    final Color appBarBg =
        isEmerald ? const Color(0xFF065F46) : primaryColor;
    final Color secondary =
        isEmerald ? const Color(0xFFD97706) : secondaryColor;
    final Color scaffoldBg =
        isEmerald ? const Color(0xFFF6FAF7) : Colors.grey.shade50;

    final colorScheme = ColorScheme.fromSeed(
      seedColor: primary,
      primary: primary,
      secondary: secondary,
      error: errorColor,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: scaffoldBg,
      appBarTheme: AppBarTheme(
        backgroundColor: appBarBg,
        foregroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
      ),
      navigationRailTheme: NavigationRailThemeData(
        indicatorColor: isEmerald
            ? const Color(0xFFFEF08A)
            : primary.withValues(alpha: 0.14),
        selectedIconTheme: IconThemeData(color: primary),
        selectedLabelTextStyle: TextStyle(
          color: primary,
          fontWeight: FontWeight.bold,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: primary,
        indicatorColor: isEmerald ? const Color(0xFFD97706) : primary,
        unselectedLabelColor: Colors.grey.shade600,
      ),
      cardTheme: CardThemeData(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 0),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: isEmerald ? const Color(0xFF047857) : primary,
        foregroundColor: isEmerald ? const Color(0xFFFDE047) : Colors.white,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: primary, width: 2),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 6,
      ),
    );
  }

  static ThemeData darkThemeFor(AppColorTheme colorTheme) {
    final bool isEmerald = colorTheme == AppColorTheme.emeraldGold;
    final Color primary =
        isEmerald ? const Color(0xFF10B981) : primaryColor;
    final Color secondary =
        isEmerald ? const Color(0xFFFBBF24) : secondaryColor;

    final colorScheme = ColorScheme.fromSeed(
      seedColor: primary,
      primary: primary,
      secondary: secondary,
      error: errorColor,
      brightness: Brightness.dark,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      appBarTheme: AppBarTheme(
        backgroundColor: isEmerald ? const Color(0xFF064E3B) : null,
        foregroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
      ),
      navigationRailTheme: NavigationRailThemeData(
        indicatorColor: isEmerald
            ? const Color(0xFF065F46)
            : primary.withValues(alpha: 0.25),
        selectedIconTheme: IconThemeData(
          color: isEmerald ? const Color(0xFFFDE047) : primary,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: isEmerald ? const Color(0xFFFDE047) : primary,
        indicatorColor: isEmerald ? const Color(0xFFFBBF24) : primary,
      ),
      cardTheme: CardThemeData(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 0),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: isEmerald ? const Color(0xFF047857) : primary,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.grey.shade800,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey.shade600),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: Colors.grey.shade600),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: primary, width: 2),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        elevation: 6,
      ),
    );
  }
}
