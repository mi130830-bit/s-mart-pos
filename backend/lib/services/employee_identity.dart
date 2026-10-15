/// Explicit HR references cannot collide with account IDs or Firebase UIDs.
Future<int?> resolveExplicitEmployee(dynamic conn, String reference) async {
  if (!reference.startsWith('employee:')) return null;
  final id = int.tryParse(reference.substring('employee:'.length));
  if (id == null || id <= 0) return null;
  final result = await conn.execute(
    'SELECT id FROM employee_profile WHERE id = :id AND is_active = 1',
    {'id': id},
  );
  return result.rows.isEmpty ? null : id;
}
