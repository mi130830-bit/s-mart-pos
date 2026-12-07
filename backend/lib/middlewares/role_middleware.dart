import 'dart:convert';

import 'package:shelf/shelf.dart';

String normalizeStaffRole(Object? rawRole) {
  final normalized = rawRole?.toString().trim().toLowerCase() ?? '';
  if (normalized == 'requester' || normalized == 'office') return 'cashier';
  return normalized;
}

Middleware requireRoles(Set<String> allowedRoles) {
  final normalized = allowedRoles.map(normalizeStaffRole).toSet();
  return (Handler innerHandler) {
    return (Request request) {
      final user = request.context['user'];
      final role = user is Map ? normalizeStaffRole(user['role']) : '';
      if (role.isEmpty || !normalized.contains(role)) {
        return Response.forbidden(
          jsonEncode({'error': 'Insufficient role'}),
          headers: {'content-type': 'application/json'},
        );
      }
      return innerHandler(request);
    };
  };
}
