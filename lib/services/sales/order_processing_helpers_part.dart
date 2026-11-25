part of 'order_processing_service.dart';

extension _OrderProcessingHelpers on OrderProcessingService {
  Future<void> _ensureCheckoutColumns() async {
    // DDL must finish before START TRANSACTION, otherwise MySQL commits the bill.
    for (final column in [
      ('`order`', 'note', 'TEXT NULL'),
      ('`order`', 'sales_channel', "VARCHAR(30) DEFAULT 'POS'"),
      ('`order`', 'return_reference_order_id', 'INT NULL'),
      ('`order`', 'bill_entity', "VARCHAR(20) NOT NULL DEFAULT 'PERSONAL_OLD'"),
      ('customer', 'lastActivity', 'DATETIME NULL'),
      ('orderitem', 'original_order_item_id', 'INT NULL'),
      ('orderitem', 'original_order_id', 'INT NULL'),
      ('orderitem', 'original_order_number', 'VARCHAR(50) NULL'),
      ('orderitem', 'return_reason', 'TEXT NULL'),
      ('orderitem', 'return_approved_by', 'INT NULL'),
      ('orderitem', 'allocated_bill_discount', 'DECIMAL(15,4) DEFAULT 0.0000'),
    ]) {
      final found = await _dbService
          .query("SHOW COLUMNS FROM ${column.$1} LIKE '${column.$2}'");
      if (found.isEmpty) {
        try {
          await _dbService.execute(
              'ALTER TABLE ${column.$1} ADD COLUMN ${column.$2} ${column.$3}');
        } catch (_) {
          // A second cashier may have completed the same migration first.
          if ((await _dbService
                  .query("SHOW COLUMNS FROM ${column.$1} LIKE '${column.$2}'"))
              .isEmpty) {
            rethrow;
          }
        }
      }
    }
  }

  Future<({int finalEarnedPoints, int newTotalPoints})>
      _processCustomerLoyaltyAndPoints({
    required int orderId,
    required String operationKey,
    required Customer? currentCustomer,
    required double grandTotal,
    required bool fullyPaid,
    required int pointsUsed,
    MemberTier? currentTier,
    List<Promotion>? activePromotions,
  }) async {
    int finalEarnedPoints = 0;
    int newTotalPoints = currentCustomer?.currentPoints ?? 0;

    if (currentCustomer != null && currentCustomer.id > 0) {
      final lockedCustomer = await _dbService.query(
        '''SELECT c.id,
                  COALESCE(t.loyaltySegment, 'CUSTOMER') AS loyaltySegment
           FROM customer c
           LEFT JOIN member_tier t ON t.id = c.tierId
           WHERE c.id = :cid LIMIT 1 FOR UPDATE''',
        {'cid': currentCustomer.id},
      );
      final isContractor = lockedCustomer.isNotEmpty &&
          lockedCustomer.first['loyaltySegment']?.toString() == 'CONTRACTOR';
      double rate = _settings.pointPriceRate;
      if (rate <= 0) rate = 100.0; // Prevent division by zero

      // ✅ Check if Point System is Enabled (คำนวณแต้มเฉพาะเมื่อมียอดบิลบวก)
      final bool isPointEnabled = _settings.pointEnabled;
      int pointsEarned = isPointEnabled && fullyPaid && grandTotal > 0
          ? (grandTotal / rate).floor()
          : 0;

      double monthlyThreshold = 0;
      double monthlyMultiplier = 1;
      int tierSettingsVersion = 0;
      double appliedMultiplier = 1;
      int appliedBonusPoints = 0;

      if (isPointEnabled && fullyPaid) {
        int bonusPoints = 0;
        double multiplier = 1.0;

        final tierSettings = await _dbService.query('''
          SELECT enabled, monthly_threshold, points_multiplier,
                 contractor_threshold_1, contractor_multiplier_1,
                 contractor_threshold_2, contractor_multiplier_2,
                 settings_version, program_started_at
          FROM loyalty_tier_settings WHERE id = 1 LIMIT 1
        ''');
        if (tierSettings.isNotEmpty &&
            tierSettings.first['enabled']?.toString() == '1') {
          monthlyThreshold = double.tryParse(
                  tierSettings.first['monthly_threshold']?.toString() ?? '0') ??
              0;
          monthlyMultiplier = double.tryParse(
                  tierSettings.first['points_multiplier']?.toString() ?? '1') ??
              1;
          final contractorThreshold1 = double.tryParse(
                  tierSettings.first['contractor_threshold_1']?.toString() ??
                      '20000') ??
              20000;
          final contractorMultiplier1 = double.tryParse(
                  tierSettings.first['contractor_multiplier_1']?.toString() ??
                      '2.5') ??
              2.5;
          final contractorThreshold2 = double.tryParse(
                  tierSettings.first['contractor_threshold_2']?.toString() ??
                      '50000') ??
              50000;
          final contractorMultiplier2 = double.tryParse(
                  tierSettings.first['contractor_multiplier_2']?.toString() ??
                      '3') ??
              3;
          tierSettingsVersion = int.tryParse(
                  tierSettings.first['settings_version']?.toString() ?? '0') ??
              0;
          final priorSpendRows = await _dbService.query('''
            SELECT COALESCE(SUM(grandTotal), 0) AS monthlySpend
            FROM `order`
            WHERE customerId = :cid AND id <> :orderId
              AND status = 'COMPLETED'
              AND COALESCE(loyaltyPaidAt, createdAt) >=
                  DATE_FORMAT(NOW(), '%Y-%m-01 00:00:00')
              AND COALESCE(loyaltyPaidAt, createdAt) >=
                  COALESCE(:programStartedAt, '1000-01-01 00:00:00')
              AND COALESCE(loyaltyPaidAt, createdAt) <
                  DATE_ADD(DATE_FORMAT(NOW(), '%Y-%m-01 00:00:00'),
                           INTERVAL 1 MONTH)
          ''', {
            'cid': currentCustomer.id,
            'orderId': orderId,
            'programStartedAt': tierSettings.first['program_started_at'],
          });
          final priorSpend = double.tryParse(
                  priorSpendRows.first['monthlySpend']?.toString() ?? '0') ??
              0;
          if (isContractor) {
            if (priorSpend > contractorThreshold2) {
              monthlyThreshold = contractorThreshold2;
              monthlyMultiplier = contractorMultiplier2;
            } else if (priorSpend > contractorThreshold1) {
              monthlyThreshold = contractorThreshold1;
              monthlyMultiplier = contractorMultiplier1;
            } else {
              monthlyThreshold = contractorThreshold1;
              monthlyMultiplier = 2;
            }
          }
          if ((isContractor ||
                  LoyaltyAwardRules.priorPaidSpendQualifies(
                    enabled: true,
                    priorPaidSpend: priorSpend,
                    threshold: monthlyThreshold,
                  )) &&
              monthlyMultiplier > multiplier) {
            multiplier = monthlyMultiplier;
          }
        }

        // 1. Tier Multiplier
        if (currentTier != null && currentTier.pointsMultiplier > 1.0) {
          if (currentTier.pointsMultiplier > multiplier) {
            multiplier = currentTier.pointsMultiplier;
          }
        }

        // 2. Birthday & Birth Month Multiplier
        if (currentCustomer.dateOfBirth != null) {
          final now = DateTime.now();
          final dob = currentCustomer.dateOfBirth!;
          if (now.month == dob.month) {
            if (now.day == dob.day) {
              // ตรงวันเกิดได้ x2.5
              if (2.5 > multiplier) multiplier = 2.5;
            } else {
              // ตรงเดือนเกิด แต่ไม่ใช่วันเกิดได้ x1.25
              if (1.25 > multiplier) multiplier = 1.25;
            }
          }
        }

        // 3. Campaign (Active Promotions) Multiplier & Bonus
        if (activePromotions != null) {
          for (var promo in activePromotions) {
            final conditions = promo.conditions;
            final minSpend =
                double.tryParse(conditions['min_spend']?.toString() ?? '0') ??
                    0.0;

            if (grandTotal >= minSpend) {
              final rewards = promo.rewards;
              final b =
                  int.tryParse(rewards['bonus_points']?.toString() ?? '0') ?? 0;
              bonusPoints += b;

              final m = double.tryParse(
                      rewards['points_multiplier']?.toString() ?? '1.0') ??
                  1.0;
              if (m > multiplier) multiplier = m; // Take the highest
            }
          }
        }

        if (pointsEarned > 0 || bonusPoints > 0) {
          appliedMultiplier = multiplier;
          appliedBonusPoints = bonusPoints;
          pointsEarned = LoyaltyAwardRules.awardedPoints(
            paidAmount: grandTotal,
            bahtPerPoint: rate,
            multiplier: multiplier,
            bonusPoints: bonusPoints,
          );
        }
      }

      finalEarnedPoints = pointsEarned;
      int? loyaltyPaymentEventId;

      if (fullyPaid) {
        await _dbService.execute('''
          UPDATE `order` SET loyaltyPaidAt = COALESCE(loyaltyPaidAt, NOW())
          WHERE id = :orderId
        ''', {'orderId': orderId});
        final paymentEvent = await _dbService.execute('''
          INSERT INTO loyalty_payment_event
            (idempotency_key, customer_id, order_id, amount, paid_at, source)
          VALUES (:key, :cid, :orderId, :amount, NOW(), 'POS_SALE')
        ''', {
          'key': '$operationKey:sale',
          'cid': currentCustomer.id,
          'orderId': orderId,
          'amount': grandTotal,
        });
        loyaltyPaymentEventId = paymentEvent.lastInsertID.toInt();
      }
      await _dbService.execute(
        '''
        UPDATE customer 
        SET 
          totalSpending = COALESCE(totalSpending, 0) + :spending,
          lastActivity = NOW()
        WHERE id = :cid
      ''',
        {
          'spending': fullyPaid ? grandTotal : 0,
          'cid': currentCustomer.id,
        },
      );
      // Redeem the balance that existed before this sale earns new points.
      // This avoids letting a customer spend points that this same bill has
      // only just generated.
      if (pointsUsed > 0) {
        await _customerRepo.redeemPoints(currentCustomer.id, pointsUsed,
            useTransaction: false, orderId: orderId);
        debugPrint('✅ [Points] Redeemed $pointsUsed pts for order #$orderId');
      }
      if (pointsEarned > 0) {
        final now = DateTime.now();
        final expiry = now.month <= 6
            ? '${now.year + 1}-06-30 23:59:59'
            : '${now.year + 1}-12-31 23:59:59';
        final awardInsert = await _dbService.execute('''
          INSERT INTO loyalty_order_award
            (order_id, customer_id, paid_at, qualifying_month,
             base_amount, base_points, multiplier, bonus_points,
             awarded_points, monthly_threshold, settings_version,
             source, cycle_number, current_payment_event_id)
          VALUES (:orderId, :cid, NOW(),
                  DATE_FORMAT(NOW(), '%Y-%m-01'), :amount, :basePoints,
                  :multiplier, :bonus, :awarded, :threshold,
                  :settingsVersion, 'POS_SALE', 1, :paymentEventId)
        ''', {
          'orderId': orderId,
          'cid': currentCustomer.id,
          'amount': grandTotal,
          'basePoints': (grandTotal / rate).floor(),
          'multiplier': appliedMultiplier,
          'bonus': appliedBonusPoints,
          'awarded': pointsEarned,
          'threshold': monthlyThreshold,
          'settingsVersion': tierSettingsVersion,
          'paymentEventId': loyaltyPaymentEventId,
        });
        final ledgerInsert = await _dbService.execute('''
          INSERT INTO point_ledger
            (customer_id, points_earned, order_id, expires_at)
          VALUES (:cid, :points, :orderId, :expiry)
        ''', {
          'cid': currentCustomer.id,
          'points': pointsEarned,
          'orderId': orderId,
          'expiry': expiry,
        });
        await _dbService.execute('''
          UPDATE loyalty_order_award SET point_ledger_id = :ledgerId
          WHERE id = :awardId
        ''', {
          'ledgerId': ledgerInsert.lastInsertID.toInt(),
          'awardId': awardInsert.lastInsertID.toInt(),
        });
        await _dbService.execute('''
          UPDATE customer SET currentPoints = (
            SELECT COALESCE(SUM(points_earned - points_used), 0)
            FROM point_ledger WHERE customer_id = :cid
              AND (expires_at IS NULL OR expires_at > NOW())
          ) WHERE id = :cid
        ''', {'cid': currentCustomer.id});
      }

      newTotalPoints =
          (currentCustomer.currentPoints + finalEarnedPoints) - pointsUsed;
    }

    return (
      finalEarnedPoints: finalEarnedPoints,
      newTotalPoints: newTotalPoints,
    );
  }

  void _dispatchSaleNotifications({
    required int orderId,
    required double grandTotal,
    required double received,
    required String paymentMethodStr,
    required DeliveryType deliveryType,
    required double debtAmt,
    required double? updatedDebtBalance,
    required bool hasCreditPayment,
    required Customer? currentCustomer,
    required List<OrderItem> filteredCart,
    required int finalEarnedPoints,
    required int newTotalPoints,
  }) {
    // ✅ แยก Scenario ตามวิธีชำระและประเภทการส่ง
    final bool isDelivery = deliveryType != DeliveryType.none;
    final bool isCreditSale = (debtAmt > 0.01 || hasCreditPayment) &&
        currentCustomer != null &&
        currentCustomer.id != 0;

    if (isCreditSale) {
      // Case 3 (เงินเชื่อ/จ่ายผสม) หรือ Case 4 (เงินเชื่อ/จ่ายผสม+ส่งของ)
      final totalDebt = updatedDebtBalance ?? debtAmt;
      _notificationService.sendCreditSaleNotification(
        orderId: orderId,
        grandTotal: grandTotal,
        received: received,
        items: filteredCart,
        customer: currentCustomer,
        debtAmount: debtAmt,
        totalDebt: totalDebt,
        isDelivery: isDelivery, // ✅ Scenario 3 vs 4
        pointsEarned: finalEarnedPoints,
        totalPoints: newTotalPoints,
      );
    } else {
      // Case 1 (เงินสด) หรือ Case 2 (เงินสด+ส่งของ)
      _notificationService.sendSaleNotification(
        orderId: orderId,
        grandTotal: grandTotal,
        received: received,
        paymentMethodStr: paymentMethodStr,
        customer: currentCustomer,
        items: filteredCart,
        isDelivery: isDelivery, // ✅ Scenario 1 vs 2
        pointsEarned: finalEarnedPoints,
        totalPoints: newTotalPoints,
      );
    }
  }

  Future<Map<String, dynamic>?> _lockSourceOnlineOrder(int sourceId) async {
    try {
      final rows = await _dbService.query('''
        SELECT id, customerId, status, couponCode, couponDiscount, posOrderId
        FROM online_orders WHERE id = :id LIMIT 1 FOR UPDATE
      ''', {'id': sourceId});
      return rows.isEmpty ? null : rows.first;
    } catch (_) {
      final rows = await _dbService.query('''
        SELECT id, customerId, status,
               NULL AS couponCode, NULL AS couponDiscount, NULL AS posOrderId
        FROM online_orders WHERE id = :id LIMIT 1 FOR UPDATE
      ''', {'id': sourceId});
      return rows.isEmpty ? null : rows.first;
    }
  }

  Future<Map<String, dynamic>?> _lockCoupon(String code) async {
    try {
      final rows = await _dbService.query('''
        SELECT id, coupon_code, customer_id, discount_value, expires_at, status,
               reserved_online_order_id, reserved_until
        FROM reward_coupon WHERE coupon_code = :code LIMIT 1 FOR UPDATE
      ''', {'code': code.toUpperCase()});
      return rows.isEmpty
          ? null
          : {...rows.first, '_supportsReservation': true};
    } catch (_) {
      final rows = await _dbService.query('''
        SELECT id, coupon_code, customer_id, discount_value, expires_at, status,
               NULL AS reserved_online_order_id, NULL AS reserved_until
        FROM reward_coupon WHERE coupon_code = :code LIMIT 1 FOR UPDATE
      ''', {'code': code.toUpperCase()});
      return rows.isEmpty
          ? null
          : {...rows.first, '_supportsReservation': false};
    }
  }
}
