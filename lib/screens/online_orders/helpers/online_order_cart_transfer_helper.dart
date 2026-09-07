import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../models/online_order_model.dart';
import '../../../models/customer.dart';
import '../../../repositories/product_repository.dart';
import '../../../repositories/customer_repository.dart';
import '../../../repositories/reward_repository.dart';
import '../../../services/sales/coupon_eligibility_rules.dart';
import '../../../services/alert_service.dart';
import '../../../state/navigation_provider.dart';
import '../../pos/pos_state_manager.dart';

class OnlineOrderCartTransferHelper {
  static Future<void> transferToPosCart({
    required BuildContext context,
    required WidgetRef ref,
    required OnlineOrder order,
  }) async {
    try {
      if (order.posOrderId != null) {
        throw StateError('ออเดอร์ออนไลน์นี้ถูกขายเข้า POS แล้ว');
      }
      final posNotifier = ref.read(posProvider.notifier);
      final productRepo = ProductRepository();

      // Clear existing cart
      await posNotifier.clearCart();

      // Load products and add to cart
      for (final item in order.items) {
        final product = await productRepo.getProductById(item.productId);
        if (product != null) {
          await posNotifier.addProductToCart(product, quantity: item.quantity);
        }
      }

      // Attach the canonical customer before applying any member benefit.
      Customer? matchedCustomer;
      final customerRepo = CustomerRepository();
      if (order.customerId != null && order.customerId! > 0) {
        matchedCustomer = await customerRepo.getCustomerById(order.customerId!);
      }
      if (matchedCustomer == null && order.customerPhone.isNotEmpty) {
        matchedCustomer =
            await customerRepo.getCustomerByPhone(order.customerPhone);
      }
      // If customer is not in database, create guest representation with order details
      matchedCustomer ??= Customer(
        id: 0,
        memberCode: 'ONLINE',
        firstName: order.customerName.isNotEmpty
            ? order.customerName
            : 'ลูกค้าออนไลน์',
        phone: order.customerPhone,
        address: order.deliveryAddress,
        shippingAddress: order.deliveryAddress,
        currentPoints: 0,
        lineUserId: order.lineUserId.isNotEmpty ? order.lineUserId : null,
        lineDisplayName:
            order.lineDisplayName.isNotEmpty ? order.lineDisplayName : null,
      );

      posNotifier.selectCustomer(matchedCustomer);

      String? couponWarning;
      final couponCode = order.couponCode?.trim().toUpperCase();
      if (couponCode != null && couponCode.isNotEmpty) {
        final customer = posNotifier.currentCustomer;
        if (customer == null || customer.id != order.customerId) {
          couponWarning =
              'ไม่ได้ใช้คูปองที่จองไว้ เพราะไม่พบสมาชิกเจ้าของคูปอง กรุณาตรวจสอบก่อนชำระเงิน';
          await posNotifier.attachOnlineOrderSource(order.id);
        } else {
          final validation = await RewardRepository().validateCoupon(
            couponCode,
            customerId: customer.id,
            sourceOnlineOrderId: order.id,
          );
          final discount = validation.discountValue ?? 0;
          final reservationMatches = validation.isValid &&
              validation.status == 'RESERVED' &&
              validation.reservedOnlineOrderId == order.id &&
              CouponEligibilityRules.discountMatches(
                  order.couponDiscount, discount);
          if (reservationMatches) {
            await posNotifier.attachOnlineOrderSource(
              order.id,
              reservedCouponCode: couponCode,
              reservedCouponDiscount: discount,
            );
          } else {
            couponWarning =
                'โหลดสินค้าแล้ว แต่ไม่ได้ใช้ส่วนลดคูปอง: ${validation.error ?? "ข้อมูลการจองไม่ตรงกับออเดอร์"}';
            await posNotifier.attachOnlineOrderSource(order.id);
          }
        }
      } else {
        await posNotifier.attachOnlineOrderSource(order.id);
      }

      // Navigate to POS Cashier Screen (Index 0)
      ref.read(mainNavigationProvider.notifier).state = 0;
      if (context.mounted && Navigator.canPop(context)) {
        Navigator.pop(context);
      }

      if (context.mounted) {
        AlertService.show(
          context: context,
          message: couponWarning ??
              'ดึงรายการออเดอร์ ${order.orderNumber} เข้าตะกร้า POS เรียบร้อยแล้ว',
          type: couponWarning == null ? 'success' : 'warning',
        );
      }
    } catch (e) {
      if (context.mounted) {
        AlertService.show(
          context: context,
          message: 'เกิดข้อผิดพลาดในการดึงรายการ: $e',
          type: 'error',
        );
      }
    }
  }
}
