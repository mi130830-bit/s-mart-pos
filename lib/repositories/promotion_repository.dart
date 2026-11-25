import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/promotion.dart';
import '../services/mysql_service.dart';

/// Incremented whenever promotions are created/updated/toggled/deleted so active POS carts reload immediately.
class PromotionSyncNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void notifyChanged() => state++;
}

final promotionSyncProvider =
    NotifierProvider<PromotionSyncNotifier, int>(PromotionSyncNotifier.new);

class PromotionRepository {
  final MySQLService _dbService = MySQLService();

  Future<void> initTable() async {
    const sql = '''
      CREATE TABLE IF NOT EXISTS promotion (
        id INT AUTO_INCREMENT PRIMARY KEY,
        name VARCHAR(255) NOT NULL,
        type VARCHAR(50) DEFAULT 'simple',
        startDate DATETIME,
        endDate DATETIME,
        start_time VARCHAR(10) NULL,
        end_time VARCHAR(10) NULL,
        days_of_week VARCHAR(20) NULL,
        member_only TINYINT(1) DEFAULT 0,
        priority INT DEFAULT 0,
        isActive BOOLEAN DEFAULT 1,
        conditions JSON NULL,
        rewards JSON NULL,
        conditionType VARCHAR(50) NOT NULL DEFAULT '',
        conditionValue DOUBLE NOT NULL DEFAULT 0.0,
        actionType VARCHAR(50) NOT NULL DEFAULT '',
        actionValue DOUBLE NOT NULL DEFAULT 0.0,
        eligibleProductIds TEXT
      );
    ''';
    await _dbService.execute(sql);
  }

  Future<List<Promotion>> getAllPromotions({bool activeOnly = false}) async {
    try {
      if (!_dbService.isConnected()) {
        if (!await _dbService.hasConfig()) return [];
        await _dbService.connect();
      }

      String sql = 'SELECT * FROM promotion';
      if (activeOnly) {
        sql += ' WHERE isActive = 1';
      }
      sql += ' ORDER BY priority DESC, id DESC';

      final results = await _dbService.query(sql);
      return results.map((r) => Promotion.fromJson(r)).toList();
    } catch (e) {
      debugPrint('Error loading promotions: $e');
      return [];
    }
  }

  /// Derives legacy NOT NULL summary columns from JSON rules for compatibility with MySQL strict schemas.
  Map<String, dynamic> _legacyColumns(Promotion promo) {
    String condType = 'json';
    double condVal = 0.0;
    String eligibleIds = '';

    if (promo.conditions.containsKey('buy_items')) {
      condType = 'buy_items';
      final buyList = promo.conditions['buy_items'];
      if (buyList is List && buyList.isNotEmpty && buyList.first is Map) {
        final first = buyList.first as Map;
        condVal = double.tryParse(first['qty']?.toString() ?? '1') ?? 1.0;
        if (first['product_ids'] is List) {
          eligibleIds = (first['product_ids'] as List).join(',');
        }
      }
    } else if (promo.conditions.containsKey('nth_item')) {
      condType = 'nth_item';
      final nth = promo.conditions['nth_item'];
      if (nth is Map) {
        condVal = double.tryParse(nth['buy_qty']?.toString() ?? '2') ?? 2.0;
        if (nth['product_ids'] is List) {
          eligibleIds = (nth['product_ids'] as List).join(',');
        }
      }
    } else if (promo.conditions.containsKey('target_products')) {
      condType = 'target_products';
      condVal =
          double.tryParse(promo.conditions['min_spend']?.toString() ?? '0') ??
              0.0;
      if (promo.conditions['target_products'] is List) {
        eligibleIds = (promo.conditions['target_products'] as List).join(',');
      }
    } else if (promo.conditions.containsKey('min_spend')) {
      condType = 'totalSpend';
      condVal =
          double.tryParse(promo.conditions['min_spend']?.toString() ?? '0') ??
              0.0;
    }

    String actType = promo.rewards['type']?.toString() ?? 'discount_amount';
    double actVal = 0.0;
    if (actType == 'discount_amount') {
      actType = 'discountAmount';
      actVal =
          double.tryParse(promo.rewards['discount_amount']?.toString() ?? '0') ??
              0.0;
    } else if (actType == 'discount_percent') {
      actType = 'discountPercent';
      actVal = double.tryParse(
              promo.rewards['discount_percent']?.toString() ?? '0') ??
          0.0;
    } else if (actType == 'special_price') {
      actVal =
          double.tryParse(promo.rewards['special_price']?.toString() ?? '0') ??
              0.0;
    } else if (actType == 'get_items') {
      actVal =
          double.tryParse(promo.rewards['gift_qty']?.toString() ?? '1') ?? 1.0;
    }

    return {
      'condType': condType,
      'condVal': condVal,
      'actType': actType,
      'actVal': actVal,
      'eligibleIds': eligibleIds,
    };
  }

  Future<bool> savePromotion(Promotion promo) async {
    try {
      if (!_dbService.isConnected()) {
        if (!await _dbService.hasConfig()) return false;
        await _dbService.connect();
      }
      final data = promo.toJson();
      final legacy = _legacyColumns(promo);

      final Map<String, dynamic> bindings = {
        'name': promo.name,
        'type': promo.type,
        'start': promo.startDate?.toIso8601String(),
        'end': promo.endDate?.toIso8601String(),
        'startTime': promo.startTime,
        'endTime': promo.endTime,
        'days': promo.daysOfWeek.join(','),
        'member': promo.memberOnly ? 1 : 0,
        'priority': promo.priority,
        'active': promo.isActive ? 1 : 0,
        'conds': data['conditions'],
        'rewards': data['rewards'],
        'condType': legacy['condType'],
        'condVal': legacy['condVal'],
        'actType': legacy['actType'],
        'actVal': legacy['actVal'],
        'eligibleIds': legacy['eligibleIds'],
      };

      if (promo.id == 0) {
        const sql = '''
          INSERT INTO promotion 
            (name, type, startDate, endDate, start_time, end_time, days_of_week, member_only, priority, isActive, conditions, rewards, conditionType, conditionValue, actionType, actionValue, eligibleProductIds)
          VALUES 
            (:name, :type, :start, :end, :startTime, :endTime, :days, :member, :priority, :active, :conds, :rewards, :condType, :condVal, :actType, :actVal, :eligibleIds)
        ''';
        await _dbService.execute(sql, bindings);
      } else {
        bindings['id'] = promo.id;
        const sql = '''
          UPDATE promotion SET 
            name=:name, type=:type, startDate=:start, endDate=:end, 
            start_time=:startTime, end_time=:endTime, days_of_week=:days, 
            member_only=:member, priority=:priority, isActive=:active, 
            conditions=:conds, rewards=:rewards,
            conditionType=:condType, conditionValue=:condVal,
            actionType=:actType, actionValue=:actVal,
            eligibleProductIds=:eligibleIds
          WHERE id=:id
        ''';
        await _dbService.execute(sql, bindings);
      }
      return true;
    } catch (e) {
      debugPrint('Error saving promotion: $e');
      return false;
    }
  }

  Future<bool> deletePromotion(int id) async {
    try {
      if (!_dbService.isConnected()) {
        if (!await _dbService.hasConfig()) return false;
        await _dbService.connect();
      }
      await _dbService
          .execute('DELETE FROM promotion WHERE id = :id', {'id': id});
      return true;
    } catch (e) {
      debugPrint('Error deleting promotion: $e');
      return false;
    }
  }
}
