import 'package:smartpos_core/smartpos_core.dart';

class LoyaltyAwardRules {
  const LoyaltyAwardRules._();

  static int nextCycleNumber({
    required int? currentCycleNumber,
    required bool currentAwardReversed,
  }) =>
      LoyaltyAwardPolicyCore.nextCycleNumber(
        currentCycleNumber: currentCycleNumber,
        currentAwardReversed: currentAwardReversed,
      );

  static bool isExactUnusedAwardLot({
    required int pointsEarned,
    required int pointsUsed,
    required int awardedPoints,
  }) =>
      LoyaltyAwardPolicyCore.isExactUnusedAwardLot(
        pointsEarned: pointsEarned,
        pointsUsed: pointsUsed,
        awardedPoints: awardedPoints,
      );

  static bool priorPaidSpendQualifies({
    required bool enabled,
    required double priorPaidSpend,
    required double threshold,
  }) =>
      LoyaltyAwardPolicyCore.priorPaidSpendQualifies(
        enabled: enabled,
        priorPaidSpend: priorPaidSpend,
        threshold: threshold,
      );

  static double highestMultiplier(Iterable<double> candidates) =>
      LoyaltyAwardPolicyCore.highestMultiplier(candidates);

  static int awardedPoints({
    required double paidAmount,
    required double bahtPerPoint,
    required double multiplier,
    int bonusPoints = 0,
  }) =>
      LoyaltyAwardPolicyCore.awardedPoints(
        paidAmount: paidAmount,
        bahtPerPoint: bahtPerPoint,
        multiplier: multiplier,
        bonusPoints: bonusPoints,
      );
}
