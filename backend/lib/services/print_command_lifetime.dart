/// Returns the original command age, or null if it cannot safely be executed.
int? executablePrintCommandAge(dynamic createdAt, DateTime now) {
  final created = createdAt is DateTime
      ? createdAt : DateTime.tryParse(createdAt?.toString() ?? '');
  if (created == null) return null;
  final age = now.toUtc().difference(created.toUtc());
  if (age.isNegative || age >= const Duration(hours: 1)) return null;
  return age.inSeconds;
}
