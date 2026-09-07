part of '../pos_state_manager.dart';

extension PosDeliveryExtension on PosStateNotifier {
  Future<void> sendToDeliveryFromHistory(int orderId,
      {String jobType = 'delivery'}) async {
    final data = await _salesRepo.getOrderForDelivery(orderId);
    if (data == null) throw Exception('บิล #$orderId ไม่พบข้อมูล');

    final orderData = data['orderData'] as Map<String, dynamic>;
    final itemsData = data['items'] as List<Map<String, dynamic>>;

    final customer = orderData['customerId'] != null
        ? Customer.fromJson({...orderData, 'id': orderData['customerId']})
        : Customer(
            id: 0, memberCode: 'GENERAL', currentPoints: 0,
            firstName: 'ลูกค้า', lastName: 'ทั่วไป (Walk-in)',
            phone: orderData['phone']?.toString() ?? '',
            address: orderData['address']?.toString() ?? '');

    final List<OrderItem> items =
        itemsData.map((row) => OrderItem.fromJson(row)).toList();

    final gTotal = double.tryParse(orderData['grandTotal'].toString()) ?? 0.0;
    final received = double.tryParse(orderData['received']?.toString() ?? '0') ?? 0.0;
    final String? pm = orderData['paymentMethod']?.toString();

    final bool isCredit = pm != null &&
        (pm.toUpperCase().contains('CREDIT') ||
            pm.contains('เงินเชื่อ') || pm.contains('ลงบัญชี'));

    final bool isPickup = jobType == 'customer_pickup' || jobType == 'pickup';
    final bool isPaid = !isCredit && (received >= gTotal - 0.01);

    String deliveryNote;
    if (isPickup) {
      deliveryNote = isCredit
          ? '📝 ลูกค้ารับเองที่ร้าน (ลงบัญชี)'
          : (isPaid
              ? '📦 ลูกค้ารับเองที่ร้าน (ชำระเงินแล้ว)'
              : '📦 ลูกค้ารับเองที่ร้าน (รอชำระเงิน)');
    } else {
      if (isPaid) {
        deliveryNote = '🟢 จัดส่งถึงที่ - ชำระเงินแล้ว (ไม่ต้องเก็บเงิน)';
      } else if (isCredit) {
        deliveryNote = '📝 จัดส่งถึงที่ - ลูกค้าลงบัญชี/เก็บปลายทาง (ยอด ฿${gTotal.toStringAsFixed(2)})';
      } else {
        deliveryNote = '🔴 จัดส่งถึงที่ - เก็บเงินปลายทาง (COD ฿${gTotal.toStringAsFixed(2)})';
      }
    }

    final billPdfData = await ReceiptService().generateDeliveryNoteData(
      orderId: orderId, items: items, customer: customer,
      discount: double.tryParse(orderData['discount']?.toString() ?? '0') ?? 0,
      vatAmount: double.tryParse(orderData['vatAmount']?.toString() ?? '0') ?? 0.0,
      grandTotalOverride: gTotal,
      remark: orderData['notes']?.toString() ?? orderData['note']?.toString(),
    );

    Customer effectiveCustomer = customer;
    if (jobType == 'pickup' || jobType == 'customer_pickup') {
      effectiveCustomer = Customer(
        id: customer.id, firstName: customer.firstName,
        lastName: customer.lastName, phone: customer.phone,
        currentPoints: customer.currentPoints, memberCode: customer.memberCode,
        address: '', shippingAddress: '',
        firebaseUid: customer.firebaseUid, lineUserId: customer.lineUserId,
      );
    }

    await _deliveryService.createDeliveryJob(
        orderId: orderId, customer: effectiveCustomer, items: items,
        grandTotal: gTotal, isManual: true, note: deliveryNote,
        billPdfData: billPdfData, jobType: jobType,
        paymentMethod: isPaid ? 'paid' : (isCredit ? 'credit' : 'cod'),
        vatAmount: double.tryParse(orderData['vatAmount']?.toString() ?? '0') ?? 0.0);
  }

  Future<void> _processDeliveryJobInBackground(
    int orderId, DeliveryType deliveryType, Customer? currentCust,
    List<OrderItem> currentItems, double grandTotal, double received,
    double discountAmount, double vatAmount, List<PaymentRecord> payments, {
    String? manualNote,
  }) async {
    try {
      Customer effectiveCustomer = currentCust ??
          Customer(id: 0, memberCode: 'GENERAL', currentPoints: 0,
              firstName: 'ลูกค้า', lastName: 'ทั่วไป (Walk-in)', phone: '');

      if (effectiveCustomer.id > 0) {
        try {
          final fresh = await _custRepo.getCustomerById(effectiveCustomer.id);
          if (fresh != null) effectiveCustomer = fresh;
        } catch (e) {
          debugPrint('⚠️ Failed to refresh customer: $e');
        }
      }

      final pdfData = await ReceiptService().generateDeliveryNoteData(
        orderId: orderId, items: currentItems, customer: effectiveCustomer,
        discount: discountAmount, vatAmount: vatAmount,
        grandTotalOverride: grandTotal,
        remark: manualNote,
        pageFormatOverride: PdfPageFormat(
            22.86 * PdfPageFormat.cm, 13.97 * PdfPageFormat.cm, marginAll: 0),
      );

      final bool isCredit = payments.any((p) =>
          p.method.toUpperCase().contains('CREDIT') ||
          p.method.contains('เงินเชื่อ') || p.method.contains('ลงบัญชี'));

      final bool isPickup = deliveryType == DeliveryType.pickup;
      final bool isPaid = !isCredit && (received >= grandTotal - 0.01);

      String note;
      if (isPickup) {
        note = isCredit
            ? '📝 ลูกค้ารับเองที่ร้าน (ลงบัญชี)'
            : (isPaid
                ? '📦 ลูกค้ารับเองที่ร้าน (ชำระเงินแล้ว)'
                : '📦 ลูกค้ารับเองที่ร้าน (รอชำระเงิน)');
      } else {
        if (isPaid) {
          note = '🟢 จัดส่งถึงที่ - ชำระเงินแล้ว (ไม่ต้องเก็บเงิน)';
        } else if (isCredit) {
          note = '📝 จัดส่งถึงที่ - ลูกค้าลงบัญชี/เก็บปลายทาง (ยอด ฿${grandTotal.toStringAsFixed(2)})';
        } else {
          note = '🔴 จัดส่งถึงที่ - เก็บเงินปลายทาง (COD ฿${grandTotal.toStringAsFixed(2)})';
        }
      }
      if (manualNote != null && manualNote.isNotEmpty) {
        note += '\nหมายเหตุ: $manualNote';
      }

      await _deliveryService.createDeliveryJob(
        orderId: orderId, customer: effectiveCustomer, items: currentItems,
        grandTotal: grandTotal, isManual: false, note: note,
        billPdfData: pdfData, vatAmount: vatAmount,
        paymentMethod: isPaid ? 'paid' : (isCredit ? 'credit' : 'cod'),
        jobType: deliveryType == DeliveryType.pickup ? 'pickup' : 'delivery',
      );
      debugPrint('✅ [Background] Delivery Job #$orderId created.');
    } catch (e) {
      debugPrint('⚠️ [Background] Delivery Job Failed: $e');
    }
  }
}
