import 'dart:convert';

import 'package:shelf/shelf.dart';

import '../env_config.dart';
import '../services/member_session_service.dart';
import '../services/line_identity_service.dart';

const lineIdentityContextKey = 'lineIdentity';

Middleware liffAuthMiddleware({
  LineIdentityService? verifier,
  bool allowMemberSession = false,
}) {
  final identityVerifier =
      verifier ??
      LineIdentityService(channelId: EnvConfig().lineLoginChannelId);

  return (Handler innerHandler) {
    return (Request request) async {
      final token = bearerToken(request.headers['authorization']);
      if (token == null) return _unauthorized('LIFF authentication required');

      return _authenticated(
        request,
        innerHandler,
        identityVerifier,
        token,
        allowMemberSession,
      );
    };
  };
}

/// Guest requests continue without identity. If a Bearer value is present it
/// must verify; an invalid token never silently downgrades to a guest.
Middleware optionalLiffAuthMiddleware({
  LineIdentityService? verifier,
  bool allowMemberSession = true,
}) {
  final identityVerifier =
      verifier ??
      LineIdentityService(channelId: EnvConfig().lineLoginChannelId);
  return (Handler innerHandler) {
    return (Request request) async {
      final header = request.headers['authorization'];
      if (header == null || header.trim().isEmpty) return innerHandler(request);
      final token = bearerToken(header);
      if (token == null) return _unauthorized('Invalid LIFF authentication');
      return _authenticated(
        request,
        innerHandler,
        identityVerifier,
        token,
        allowMemberSession,
      );
    };
  };
}

Future<Response> _authenticated(
  Request request,
  Handler inner,
  LineIdentityService verifier,
  String token,
  bool allowMemberSession,
) async {
  late final LineIdentity identity;
  try {
    if (token.startsWith('sm_')) {
      if (!allowMemberSession) {
        return _unauthorized('LINE authentication required');
      }
      identity = await MemberSessionService().verify(token);
    } else {
      identity = await verifier.verify(token);
    }
  } catch (_) {
    return _unauthorized('Invalid member authentication');
  }
  final response = await inner(
    request.change(
      context: {...request.context, lineIdentityContextKey: identity},
    ),
  );
  return response.change(headers: {'cache-control': 'private, no-store'});
}

String? bearerToken(String? header) {
  if (header == null) return null;
  final match = RegExp(
    r'^Bearer\s+([^\s]+)$',
    caseSensitive: false,
  ).firstMatch(header.trim());
  return match?.group(1);
}

Response _unauthorized(String message) => Response.unauthorized(
  jsonEncode({'error': message}),
  headers: {'content-type': 'application/json'},
);
