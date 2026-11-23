import 'package:shelf/shelf.dart';

/// Strict CORS origin check and defensive response headers.
class CorsSecurity {
  const CorsSecurity._();

  static const Set<String> allowedOrigins = {
    'https://api.namecheap.work',
    'https://liff.line.me',
  };

  static final RegExp _localDevOrigin = RegExp(
    r'^http://(?:localhost|127\.0\.0\.1|192\.168\.1\.\d{1,3})(?::\d{1,5})?$',
  );

  static bool isAllowedOrigin(
    String? origin, {
    Set<String> extraAllowedOrigins = const {},
  }) {
    if (origin == null) return false;
    final clean = origin.trim();
    if (clean.isEmpty) return false;
    if (allowedOrigins.contains(clean) || extraAllowedOrigins.contains(clean)) {
      return true;
    }
    return _localDevOrigin.hasMatch(clean);
  }

  static Map<String, String> buildHeaders(
    String? requestOrigin, {
    Set<String> extraAllowedOrigins = const {},
    Map<String, String> existingHeaders = const {},
  }) {
    final headers = <String, String>{
      'Vary': 'Origin',
      'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'SAMEORIGIN',
      'Referrer-Policy': 'strict-origin-when-cross-origin',
      'Permissions-Policy': 'camera=(self), geolocation=(self), microphone=()',
      'X-Powered-By': 'S-Mart',
    };

    if (isAllowedOrigin(
      requestOrigin,
      extraAllowedOrigins: extraAllowedOrigins,
    )) {
      headers['Access-Control-Allow-Origin'] = requestOrigin!.trim();
      headers['Access-Control-Allow-Methods'] =
          'GET, POST, PUT, PATCH, DELETE, OPTIONS';
      headers['Access-Control-Allow-Headers'] =
          'Origin, Content-Type, Authorization, X-Requested-With, '
          'X-Internal-Secret, X-GPS-Device-Key, X-Payment-Webhook-Key';
    } else if (existingHeaders.containsKey('access-control-allow-origin')) {
      // Strip permissive wildcard headers from inner handlers when origin isn't allowlisted.
      headers['Access-Control-Allow-Origin'] = 'https://api.namecheap.work';
    }

    return headers;
  }
}

Middleware corsMiddleware({Set<String> extraAllowedOrigins = const {}}) {
  return (Handler innerHandler) {
    return (Request request) async {
      final response = await innerHandler(request);
      final origin = request.headers['origin'];
      return response.change(
        headers: CorsSecurity.buildHeaders(
          origin,
          extraAllowedOrigins: extraAllowedOrigins,
          existingHeaders: response.headers,
        ),
      );
    };
  };
}

// Handle OPTIONS preflight requests specifically.
Handler optionsHandler(
  Handler innerHandler, {
  Set<String> extraAllowedOrigins = const {},
}) {
  return (Request request) async {
    if (request.method == 'OPTIONS') {
      final origin = request.headers['origin'];
      if (origin != null &&
          origin.trim().isNotEmpty &&
          !CorsSecurity.isAllowedOrigin(
            origin,
            extraAllowedOrigins: extraAllowedOrigins,
          )) {
        return Response.forbidden(
          'Origin not allowed',
          headers: CorsSecurity.buildHeaders(
            origin,
            extraAllowedOrigins: extraAllowedOrigins,
          ),
        );
      }
      return Response.ok(
        '',
        headers: CorsSecurity.buildHeaders(
          origin,
          extraAllowedOrigins: extraAllowedOrigins,
        ),
      );
    }
    return innerHandler(request);
  };
}
