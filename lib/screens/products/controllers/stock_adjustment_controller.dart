import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/product.dart';
import '../../../repositories/product_repository.dart';
import '../../../repositories/stock_repository.dart';
import '../../../services/alert_service.dart';
import '../../../services/api_service.dart';
import '../../../services/logger_service.dart';
import '../../../services/settings_service.dart';
import '../../../services/telegram_service.dart';
import '../../../state/auth_provider.dart';
import '../../../state/pending_work_log_provider.dart';
import '../../../state/shortage_provider.dart';
import '../../../widgets/dialogs/admin_pin_dialog.dart';
import '../cloud_stock_import_dialog.dart';

class AdjustmentItem {
  final Product product;
  final double systemQty;
  final double countedQty;
  final String note;
  final Set<String> sourceWorkLogIds;
  final int sourceWorkLogItemCount;
  final int completedSourceWorkLogItemCount;
  final String? imagePath;
  final bool addMode; // true = นับเพิ่ม (+) บวกเข้ายอดเดิม
  final bool deductMode; // true = ตัดใช้วัสดุ (-) ลดจากยอดเดิม
  final String logType;

  AdjustmentItem({
    required this.product,
    required this.systemQty,
    required this.countedQty,
    this.note = '',
    this.sourceWorkLogIds = const {},
    this.sourceWorkLogItemCount = 0,
    this.completedSourceWorkLogItemCount = 0,
    this.imagePath,
    this.addMode = false,
    this.deductMode = false,
    this.logType = 'stock_check',
  });

  double get diff =>
      deductMode ? -countedQty : (addMode ? countedQty : countedQty - systemQty);
  double get resultQty =>
      deductMode ? systemQty - countedQty : (addMode ? systemQty + countedQty : countedQty);
  bool get wouldBeNegative => resultQty < -0.0001;
  String get transactionType =>
      logType == 'material_used' ? 'USE_INTERNAL' : 'ADJUST_FIX';

  String get type {
    if (diff > 0) return 'OVER';
    if (diff < 0) return 'SHORT';
    return 'MATCH';
  }

  AdjustmentItem copyWith({
    int? completedSourceWorkLogItemCount,
    String? imagePath,
    bool? addMode,
    bool? deductMode,
    String? logType,
  }) =>
      AdjustmentItem(
        addMode: addMode ?? this.addMode,
        deductMode: deductMode ?? this.deductMode,
        logType: logType ?? this.logType,
        product: product,
        systemQty: systemQty,
        countedQty: countedQty,
        note: note,
        sourceWorkLogIds: sourceWorkLogIds,
        sourceWorkLogItemCount: sourceWorkLogItemCount,
        completedSourceWorkLogItemCount: completedSourceWorkLogItemCount ??
            this.completedSourceWorkLogItemCount,
        imagePath: imagePath ?? this.imagePath,
      );
}

class StockAdjustmentState {
  final List<AdjustmentItem> pendingItems;

  StockAdjustmentState({this.pendingItems = const []});

  StockAdjustmentState copyWith({
    List<AdjustmentItem>? pendingItems,
  }) {
    return StockAdjustmentState(
      pendingItems: pendingItems ?? this.pendingItems,
    );
  }
}

final stockAdjustmentProvider = AutoDisposeNotifierProvider<
    StockAdjustmentController, StockAdjustmentState>(
  () => StockAdjustmentController(),
);

class StockAdjustmentController
    extends AutoDisposeNotifier<StockAdjustmentState> {
  final ProductRepository productRepo = ProductRepository();
  final StockRepository _stockRepo = StockRepository();
  bool _mounted = true;

  @override
  StockAdjustmentState build() {
    _mounted = true;
    ref.onDispose(() => _mounted = false);
    return StockAdjustmentState();
  }

  void addPendingItem(AdjustmentItem item) {
    if (!_mounted) return;
    state = state.copyWith(
      pendingItems: [...state.pendingItems, item],
    );
  }

  void removePendingItem(int index) {
    if (!_mounted) return;
    if (index >= 0 && index < state.pendingItems.length) {
      final newItems = List<AdjustmentItem>.from(state.pendingItems);
      newItems.removeAt(index);
      state = state.copyWith(pendingItems: newItems);
    }
  }

  void setItemImage(int index, String path) {
    if (!_mounted || index < 0 || index >= state.pendingItems.length) return;
    final items = List<AdjustmentItem>.from(state.pendingItems);
    items[index] = items[index].copyWith(imagePath: path);
    state = state.copyWith(pendingItems: items);
  }

  void toggleAddMode(int index) {
    if (!_mounted || index < 0 || index >= state.pendingItems.length) return;
    if (state.pendingItems[index].deductMode) return;
    final items = List<AdjustmentItem>.from(state.pendingItems);
    items[index] = items[index].copyWith(addMode: !items[index].addMode);
    state = state.copyWith(pendingItems: items);
  }

  Future<void> openCloudImportDialog(BuildContext context) async {
    final List<Map<String, dynamic>>? importedItems = await showDialog(
      context: context,
      builder: (context) => CloudStockImportDialog(
        pendingWorkLogIds:
            state.pendingItems.expand((item) => item.sourceWorkLogIds).toSet(),
        pendingProductIds:
            state.pendingItems.map((item) => item.product.id).toSet(),
      ),
    );

    if (importedItems != null && importedItems.isNotEmpty) {
      int addedCount = 0;
      final newItems = List<AdjustmentItem>.from(state.pendingItems);
      for (var item in importedItems) {
        try {
          final prodMap = item['product'] as Map<String, dynamic>;
          prodMap['stockQuantity'] =
              double.tryParse(prodMap['stockQuantity'].toString()) ?? 0.0;

          final product = Product.fromJson(prodMap);

          newItems.add(AdjustmentItem(
            product: product,
            systemQty: double.tryParse(item['systemQty'].toString()) ?? 0.0,
            countedQty: double.tryParse(item['actualQty'].toString()) ?? 0.0,
            note: item['note']?.toString() ?? 'Import from S-Link',
            addMode: item['addMode'] == true,
            deductMode: item['deductMode'] == true,
            logType: item['logType']?.toString() ?? 'stock_check',
            sourceWorkLogIds: Set<String>.from(
              item['sourceWorkLogIds'] as Set? ?? const <String>{},
            ),
            sourceWorkLogItemCount:
                int.tryParse(item['sourceWorkLogItemCount'].toString()) ?? 0,
          ));
          addedCount++;
        } catch (e, stackTrace) {
          LoggerService.error(
              'StockAdjust', 'Product Map Error: $e', e, stackTrace);
        }
      }

      if (addedCount > 0) {
        if (_mounted) {
          state = state.copyWith(pendingItems: newItems);
        }
        if (context.mounted) {
          AlertService.show(
              context: context,
              message: 'นำเข้า $addedCount รายการแล้ว กรุณากดบันทึกอีกครั้ง',
              type: 'info');
        }
      } else {
        if (context.mounted) {
          AlertService.show(
              context: context,
              message: 'เกิดข้อผิดพลาดในการโหลดข้อมูลสินค้า',
              type: 'error');
        }
      }
    }
  }

  Future<void> saveAllAdjustments(BuildContext context) async {
    LoggerService.info('StockAdjust', 'saveAllAdjustments called');
    if (state.pendingItems.isEmpty) return;

    final itemsToAdjust = List<AdjustmentItem>.from(state.pendingItems);
    final negativeItems =
        itemsToAdjust.where((i) => i.wouldBeNegative).toList();
    if (negativeItems.isNotEmpty) {
      final lines = negativeItems
          .map((i) =>
              '• ${i.product.name}: คงเหลือ ${i.systemQty.toStringAsFixed(0)}, หลังปรับจะเป็น ${i.resultQty.toStringAsFixed(0)}')
          .join('\n');
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.red),
              SizedBox(width: 8),
              Text('ห้ามสต๊อกติดลบ'),
            ],
          ),
          content: SingleChildScrollView(
            child: Text(
              'ห้ามสต๊อกติดลบ: กรุณารับเข้าหรือแก้ไขจำนวนก่อน\n\n$lines',
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันการปรับปรุงสต็อก'),
        content: Text(
            'คุณต้องการบันทึกการปรับปรุงสต็อกจำนวน ${itemsToAdjust.length} รายการ หรือไม่?\n\n'
            '⚠️ สต็อกสินค้าจะถูกเปลี่ยนแปลงตามยอดที่นับจริงทันที'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ยืนยัน'),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    if (!context.mounted) return;
    final importedItems = itemsToAdjust
        .where((item) => item.sourceWorkLogIds.isNotEmpty)
        .toList();
    final manualItems =
        itemsToAdjust.where((item) => item.sourceWorkLogIds.isEmpty).toList();

    // S-Link count sheets are already attributable to the driver and are
    // atomically protected against duplicate use.  The optional PIN remains
    // for ad-hoc/manual adjustments only.
    if (manualItems.isNotEmpty &&
        SettingsService().requireAdminForStockAdjust) {
      final authorized = await AdminPinDialog.show(
        context,
        title: 'ยืนยันสิทธิ์',
        message: 'กรุณากรอกรหัสแอดมินเพื่อปรับปรุงสต็อก',
      );
      if (!authorized) return;
    }

    if (!context.mounted) return;

    int successCount = 0;
    final successfulItems = <AdjustmentItem>{};

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );

    if (importedItems.isNotEmpty) {
      try {
        await _stockRepo.applySLinkStockCheckAdjustments(
          importedItems
              .map(
                (item) => SLinkStockCheckAdjustment(
                  productId: item.product.id,
                  countedQty: item.countedQty,
                  note:
                      item.note.isNotEmpty ? item.note : 'ผลตรวจนับจาก S-Link',
                  sourceWorkLogIds: item.sourceWorkLogIds,
                  addMode: item.addMode,
                  deductMode: item.deductMode,
                  transactionType: item.transactionType,
                ),
              )
              .toList(),
          checkedBy: ref.read(authProvider).currentUser?.id,
        );
        successCount += importedItems.length;
        successfulItems.addAll(importedItems);
      } catch (e, stackTrace) {
        LoggerService.error(
          'StockAdjust',
          'S-Link stock sheet was not applied',
          e,
          stackTrace,
        );
        if (context.mounted) {
          final msg = e is StateError
              ? e.message
              : 'ใบตรวจนับ S-Link ถูกใช้แล้วหรือบันทึกไม่สำเร็จ: ไม่มีรายการใดถูกปรับ';
          AlertService.show(
            context: context,
            message: msg,
            type: 'warning',
          );
        }
      }
    }

    for (final item in manualItems) {
      try {
        bool success = await _stockRepo.updateStockToExact(
          item.product.id,
          item.countedQty,
          addMode: item.addMode,
          note: item.note.isNotEmpty
              ? item.note
              : 'Stock Check${item.addMode ? " (นับเพิ่ม +)" : ""}: System=${item.systemQty.toStringAsFixed(0)}, Counted=${item.countedQty.toStringAsFixed(0)}',
        );

        if (success) {
          if (item.imagePath != null) {
            try {
              await ApiService().uploadProductImage(
                item.product.id,
                File(item.imagePath!),
              );
            } catch (e, stackTrace) {
              LoggerService.error(
                  'StockAdjust',
                  'Product image upload failed for ${item.product.name}',
                  e,
                  stackTrace);
            }
          }
          successCount++;
          successfulItems.add(item);
        } else {
          if (context.mounted) {
            AlertService.show(
                context: context,
                message: 'บันทึกสต็อก ${item.product.name} ไม่สำเร็จ',
                type: 'warning');
          }
        }
      } catch (e, stackTrace) {
        LoggerService.error('StockAdjust',
            'Failed to update stock for ${item.product.name}', e, stackTrace);
        if (context.mounted) {
          AlertService.show(
              context: context,
              message: 'เกิดข้อผิดพลาดในการอัปเดตสต็อก',
              type: 'error');
        }
      }
    }

    if (successfulItems.isNotEmpty) {
      final increased = successfulItems
          .where((item) =>
              item.diff > 0 && item.resultQty > (item.product.reorderPoint ?? 0))
          .toList();
      if (increased.isNotEmpty) {
        try {
          await ref.read(shortageProvider.notifier).autoMarkShortagesAsOrdered(
                increased.map((e) => e.product.name).toList(),
                productIds: increased.map((e) => e.product.id).toList(),
              );
        } catch (e) {
          LoggerService.error(
              'StockAdjust', 'Non-fatal auto-shortage error: $e', e);
        }
      }
    }

    if (!context.mounted) return;
    Navigator.pop(context); // close loading dialog

    if (!context.mounted) return;
    AlertService.show(
      context: context,
      message: 'บันทึกสำเร็จ $successCount รายการ',
      type: 'success',
    );

    try {
      if (successCount > 0 &&
          await TelegramService()
              .shouldNotify(TelegramService.keyNotifyStockAdjust)) {
        TelegramService().sendEvent(
          'stock_adjust',
          data: {
            'count': successCount,
            'reason': 'ตรวจนับสต็อก ($successCount รายการ)',
            'items': itemsToAdjust
                .take(5)
                .map((item) => {
                      'productName': item.product.name,
                      'systemQty': item.systemQty,
                      'countedQty': item.countedQty,
                      'diff': item.diff,
                    })
                .toList(),
          },
        );
      }
    } catch (e, stackTrace) {
      LoggerService.error(
          'StockAdjust', 'Telegram Stock Adjust Error: $e', e, stackTrace);
    }

    if (_mounted) {
      // Keep only failed rows on screen for a deliberate retry. An imported
      // sheet leaves the list only after stock and its closed status commit.
      state = state.copyWith(
        pendingItems: state.pendingItems
            .where((item) => !successfulItems.contains(item))
            .toList(),
      );
      // 🔄 อัปเดตสถานะงานค้างหลังบ้านทันที เพื่อเคลียร์แบนเนอร์แจ้งเตือน
      ref.read(pendingWorkLogProvider.notifier).refresh();
    }
  }
}
