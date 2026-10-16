/// Resolve delivery customers without treating a Firebase document ID as SQL ID.
Future<int?> resolveDeliveryCustomer(dynamic conn, {int? orderId, String? firebaseUid}) async {
  final dynamic result;
  if (orderId != null) {
    if (orderId <= 0) return null;
    result = await conn.execute('''
      SELECT c.id FROM `order` o
      JOIN customer c ON c.id = o.customerId
      WHERE o.id = :orderId AND c.isDeleted = 0
      LIMIT 2
    ''', {'orderId': orderId});
  } else {
    if (firebaseUid == null || firebaseUid.trim().isEmpty) return null;
    result = await conn.execute('''
      SELECT id FROM customer
      WHERE firebaseUid = :firebaseUid AND isDeleted = 0 LIMIT 2
    ''', {'firebaseUid': firebaseUid});
  }
  if (result.rows.length != 1) return null;
  return int.tryParse(result.rows.first.colByName('id').toString());
}
