class VerificationService {
  static String get apiKey =>
      const String.fromEnvironment('EASYSLIP_API_KEY', defaultValue: '').trim();
  static const String apiUrl = 'https://developer.easyslip.com/api/v1/verify';

  Future<Map<String, dynamic>> verifySlip({
    required String fileBase64,
    required double amount,
  }) async {
    // Fail-closed unless a real verification provider API key is configured.
    if (apiKey.isEmpty || apiKey == 'YOUR_API_KEY') {
      return {
        'status': 501,
        'error': 'ยังไม่ได้ตั้งค่าระบบตรวจสลิปอัตโนมัติ (กรุณาตรวจสอบสลิปด้วยตนเอง)',
      };
    }
    return {
      'status': 501,
      'error': 'Slip verification provider call is not enabled',
    };
  }
}
