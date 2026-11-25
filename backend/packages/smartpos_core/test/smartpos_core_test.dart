import 'package:smartpos_core/smartpos_core.dart';
import 'package:test/test.dart';

void main() {
  group('PromptPayPayloadHelper', () {
    test('encodes dynamic tag 01=12 when amount > 0 and static tag 01=11 when omitted', () {
      final dynamicQr = PromptPayPayloadHelper.generatePayload(
        '0812345678',
        amount: 250.5,
        strictPhoneValidation: true,
      );
      expect(dynamicQr, contains('010212'));
      expect(dynamicQr, contains('5406250.50'));
      expect(dynamicQr.length, greaterThan(40));

      final staticQr = PromptPayPayloadHelper.generatePayload(
        '0812345678',
        strictPhoneValidation: true,
      );
      expect(staticQr, contains('010211'));
      expect(staticQr, isNot(contains('5406')));
    });

    test('supports 13-digit Tax ID', () {
      final payload = PromptPayPayloadHelper.generatePayload('0105560012345');
      expect(payload, contains('02130105560012345'));
    });
  });

  group('KedmaneeKeyboard', () {
    test('converts Thai-layout barcode scan only when pure numeric barcode', () {
      expect(KedmaneeKeyboard.fixThaiBarcodeIfNumeric('จจจจๅ'), '00001');
      expect(KedmaneeKeyboard.fixThaiBarcodeIfNumeric('ปูนซีเมนต์'), isNull);
    });

    test('converts wrong-language English typing back to Thai', () {
      expect(KedmaneeKeyboard.isLikelyWrongLang("x^o=hk'"), isTrue);
      expect(KedmaneeKeyboard.convertEngToThai("x^o=hk'"), 'ปูนช้าง');
    });
  });

  group('LoyaltyAwardPolicyCore', () {
    test('computes base and multiplier points cleanly', () {
      expect(
        LoyaltyAwardPolicyCore.awardedPoints(
          paidAmount: 550,
          bahtPerPoint: 50,
          multiplier: 2.0,
        ),
        22,
      );
      expect(
        LoyaltyAwardPolicyCore.birthdayMultiplier(
          DateTime(1990, 5, 10),
          DateTime(2026, 5, 10),
        ),
        2.5,
      );
    });
  });
}
