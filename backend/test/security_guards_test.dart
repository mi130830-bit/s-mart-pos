import 'dart:convert';
import 'dart:io';

import 'package:backend/api_router.dart';
import 'package:backend/middlewares/role_middleware.dart';
import 'package:backend/middlewares/jwt_middleware.dart';
import 'package:backend/middlewares/internal_service_auth_middleware.dart';
import 'package:backend/middlewares/lan_or_staff_auth_middleware.dart';
import 'package:backend/middlewares/ip_rate_limiter.dart';
import 'package:backend/middlewares/cors_middleware.dart';
import 'package:backend/controllers/payment_controller.dart';
import 'package:backend/services/line_webhook_signature_verifier.dart';
import 'package:crypto/crypto.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

class _TestConnectionInfo implements HttpConnectionInfo {
  _TestConnectionInfo(this.remoteAddress);

  @override
  final InternetAddress remoteAddress;

  @override
  int get localPort => 8080;

  @override
  int get remotePort => 443;
}

void main() {
  test('role guard permits only configured staff roles', () async {
    final handler = requireRoles({'admin', 'cashier'})(
      (_) => Response.ok('allowed'),
    );

    final denied = await handler(
      Request(
        'GET',
        Uri.parse('http://local/admin'),
        context: {
          'user': {'role': 'driver'},
        },
      ),
    );
    final allowed = await handler(
      Request(
        'GET',
        Uri.parse('http://local/admin'),
        context: {
          'user': {'role': 'CASHIER'},
        },
      ),
    );

    expect(denied.statusCode, 403);
    expect(allowed.statusCode, 200);
  });

  group('JWT access guard', () {
    const secret = 'test-access-secret';

    String token({required String type, required String issuer}) => JWT({
      'id': '1',
      'role': 'ADMIN',
      'type': type,
    }, issuer: issuer).sign(SecretKey(secret));

    final handler = jwtMiddleware(accessSecret: secret)((request) {
      final user = request.context['user'] as Map<String, dynamic>;
      return Response.ok(user['id'].toString());
    });

    test('accepts POS-issued access token', () async {
      final response = await handler(
        Request(
          'GET',
          Uri.parse('http://local/orders'),
          headers: {
            'authorization':
                'Bearer ${token(type: 'access', issuer: 'https://s-link-pos.com')}',
          },
        ),
      );
      expect(response.statusCode, 200);
      expect(await response.readAsString(), '1');
    });

    test('rejects refresh token and wrong issuer generically', () async {
      for (final invalid in [
        token(type: 'refresh', issuer: 'https://s-link-pos.com'),
        token(type: 'access', issuer: 'https://attacker.invalid'),
      ]) {
        final response = await handler(
          Request(
            'GET',
            Uri.parse('http://local/orders'),
            headers: {'authorization': 'Bearer $invalid'},
          ),
        );
        expect(response.statusCode, 401);
        expect(
          await response.readAsString(),
          jsonEncode({'error': 'Token rejected'}),
        );
      }
    });
  });

  group('internal service guard', () {
    final handler = internalServiceAuthMiddleware(
      internalSecret: 'internal-test-secret',
      jwtAccessSecret: 'jwt-test-secret',
      maxBodyBytes: 32,
    )((_) => Response.ok('allowed'));

    test('accepts configured secret and rejects missing credentials', () async {
      final allowed = await handler(
        Request(
          'POST',
          Uri.parse('http://local/line-internal/push-message'),
          headers: {'x-internal-secret': 'internal-test-secret'},
        ),
      );
      final denied = await handler(
        Request('POST', Uri.parse('http://local/line-internal/push-message')),
      );
      expect(allowed.statusCode, 200);
      expect(denied.statusCode, 401);
    });

    test('configured secret rejects a loopback request without it', () async {
      final response = await handler(
        Request(
          'POST',
          Uri.parse('http://local/line-internal/push-message'),
          context: {
            'shelf.io.connection_info': _TestConnectionInfo(
              InternetAddress.loopbackIPv4,
            ),
          },
        ),
      );
      expect(response.statusCode, 401);
    });

    test('loopback remains available for local dev without a secret', () async {
      final localHandler = internalServiceAuthMiddleware(
        internalSecret: '',
        jwtAccessSecret: 'jwt-test-secret',
      )((_) => Response.ok('allowed'));
      final response = await localHandler(
        Request(
          'POST',
          Uri.parse('http://local/line-internal/push-message'),
          context: {
            'shelf.io.connection_info': _TestConnectionInfo(
              InternetAddress.loopbackIPv4,
            ),
          },
        ),
      );
      expect(response.statusCode, 200);
    });

    test(
      'rejects declared oversized bodies before controller parsing',
      () async {
        final response = await handler(
          Request(
            'POST',
            Uri.parse('http://local/line-internal/push-receipt-image'),
            headers: {
              'x-internal-secret': 'internal-test-secret',
              'content-length': '33',
            },
          ),
        );
        expect(response.statusCode, 413);
      },
    );

    test('secret comparison handles different lengths safely', () {
      expect(InternalServiceAuth.constantTimeEquals('same', 'same'), isTrue);
      expect(
        InternalServiceAuth.constantTimeEquals('short', 'longer'),
        isFalse,
      );
    });
  });

  test('LINE webhook signature verifies the exact raw UTF-8 body', () {
    const body = '{"events":[{"type":"follow"}]}';
    const secret = 'channel-secret';
    final signature = base64Encode(
      Hmac(sha256, utf8.encode(secret)).convert(utf8.encode(body)).bytes,
    );
    const verifier = LineWebhookSignatureVerifier();

    expect(
      verifier.verify(
        rawBody: body,
        signature: signature,
        channelSecret: secret,
      ),
      isTrue,
    );
    expect(
      verifier.verify(
        rawBody: '$body ',
        signature: signature,
        channelSecret: secret,
      ),
      isFalse,
    );
    expect(
      verifier.verify(rawBody: body, signature: signature, channelSecret: ''),
      isFalse,
    );
  });

  group('lanOrStaffAuthMiddleware', () {
    const jwtSecret = 'lan-guard-jwt-secret';
    const internalSecret = 'lan-guard-internal-secret';
    final guard = lanOrStaffAuthMiddleware(
      internalSecret: internalSecret,
      jwtAccessSecret: jwtSecret,
    )((_) => Response.ok('secret-data'));

    String staffToken() => JWT({
      'id': '99',
      'role': 'ADMIN',
      'type': 'access',
    }, issuer: 'https://s-link-pos.com').sign(SecretKey(jwtSecret));

    test('permits direct LAN IPv4 and ::ffff:-mapped IPv4 without proxy headers', () async {
      for (final ip in ['192.168.1.50', '::ffff:192.168.1.50', '127.0.0.1']) {
        final res = await guard(
          Request(
            'GET',
            Uri.parse('http://local/api/v1/cashier-feed/status'),
            context: {
              'shelf.io.connection_info': _TestConnectionInfo(
                InternetAddress(ip),
              ),
            },
          ),
        );
        expect(res.statusCode, 200);
      }
    });

    test('blocks Cloudflare Tunnel container (including ::ffff:192.168.1.203) without auth', () async {
      for (final ip in ['192.168.1.203', '::ffff:192.168.1.203']) {
        final res = await guard(
          Request(
            'GET',
            Uri.parse('http://local/api/v1/gps'),
            context: {
              'shelf.io.connection_info': _TestConnectionInfo(
                InternetAddress(ip),
              ),
            },
          ),
        );
        expect(res.statusCode, 401);
      }
    });

    test('blocks LAN IP when Cloudflare/proxy headers are present', () async {
      for (final hdr in [
        {'cf-ray': '1234-BKK'},
        {'cf-connecting-ip': '203.0.113.10'},
        {'x-forwarded-for': '203.0.113.10'},
      ]) {
        final res = await guard(
          Request(
            'GET',
            Uri.parse('http://local/gps.html'),
            headers: hdr,
            context: {
              'shelf.io.connection_info': _TestConnectionInfo(
                InternetAddress('192.168.1.50'),
              ),
            },
          ),
        );
        expect(res.statusCode, 401);
      }
    });

    test('rejects unauthenticated public IP but accepts Staff JWT or X-Internal-Secret', () async {
      final publicAddr = InternetAddress('203.0.113.45');
      final denied = await guard(
        Request(
          'GET',
          Uri.parse('http://local/api/v1/gps'),
          context: {'shelf.io.connection_info': _TestConnectionInfo(publicAddr)},
        ),
      );
      expect(denied.statusCode, 401);

      final viaJwt = await guard(
        Request(
          'GET',
          Uri.parse('http://local/api/v1/gps'),
          headers: {'authorization': 'Bearer ${staffToken()}'},
          context: {'shelf.io.connection_info': _TestConnectionInfo(publicAddr)},
        ),
      );
      expect(viaJwt.statusCode, 200);

      final viaSecret = await guard(
        Request(
          'POST',
          Uri.parse('http://local/api/v1/cashier-feed/confirm-payment'),
          headers: {'x-internal-secret': internalSecret},
          context: {'shelf.io.connection_info': _TestConnectionInfo(publicAddr)},
        ),
      );
      expect(viaSecret.statusCode, 200);
    });
  });

  group('ipRateLimitMiddleware', () {
    test('throttles bursts to 429 and ignores spoofed headers from untrusted peers', () async {
      final limiter = IpRateLimiter(
        maxRequests: 2,
        window: const Duration(minutes: 1),
      );
      final limited = ipRateLimitMiddleware(
        maxRequests: 2,
        window: const Duration(minutes: 1),
        limiter: limiter,
      )((_) => Response.ok('ok'));

      Request spoofedPublic(String fakeCf) => Request(
        'POST',
        Uri.parse('http://local/api/v1/shop/phone-login'),
        headers: {'cf-connecting-ip': fakeCf},
        context: {
          'shelf.io.connection_info': _TestConnectionInfo(
            InternetAddress('198.51.100.7'),
          ),
        },
      );

      expect((await limited(spoofedPublic('1.1.1.1'))).statusCode, 200);
      expect((await limited(spoofedPublic('2.2.2.2'))).statusCode, 200);
      final blocked = await limited(spoofedPublic('3.3.3.3'));
      expect(blocked.statusCode, 429);
      expect(blocked.headers['retry-after'], isNotNull);

      // Trusted Cloudflare Tunnel peer honours cf-connecting-ip per real visitor.
      Request viaTunnel(String visitorIp) => Request(
        'POST',
        Uri.parse('http://local/api/v1/shop/phone-login'),
        headers: {'cf-connecting-ip': visitorIp},
        context: {
          'shelf.io.connection_info': _TestConnectionInfo(
            InternetAddress('::ffff:192.168.1.203'),
          ),
        },
      );
      expect((await limited(viaTunnel('203.0.113.99'))).statusCode, 200);
      expect((await limited(viaTunnel('203.0.113.100'))).statusCode, 200);
    });
  });

  group('corsMiddleware & security headers', () {
    final handler = corsMiddleware()(
      optionsHandler((_) => Response.ok('{"ok":true}')),
    );

    test('echoes allowlisted Origin, strips wildcard, and blocks unknown preflight', () async {
      final allowedRes = await handler(
        Request(
          'GET',
          Uri.parse('http://local/api/v1/shop/info'),
          headers: {'origin': 'https://liff.line.me'},
        ),
      );
      expect(
        allowedRes.headers['access-control-allow-origin'],
        'https://liff.line.me',
      );
      expect(allowedRes.headers['x-content-type-options'], 'nosniff');
      expect(
        allowedRes.headers['referrer-policy'],
        'strict-origin-when-cross-origin',
      );

      final untrustedGet = await handler(
        Request(
          'GET',
          Uri.parse('http://local/api/v1/shop/info'),
          headers: {'origin': 'https://evil.example'},
        ),
      );
      expect(untrustedGet.headers['access-control-allow-origin'], isNull);

      final untrustedOptions = await handler(
        Request(
          'OPTIONS',
          Uri.parse('http://local/api/v1/shop/info'),
          headers: {'origin': 'https://evil.example'},
        ),
      );
      expect(untrustedOptions.statusCode, 403);
    });
  });

  group('PaymentWebhookAuth', () {
    test('accepts primary or legacy secret header and rejects missing/wrong secrets', () {
      const primary = 'random-64-hex-primary-secret-key';
      const legacy = 'SmartPOS-Payment-2026';

      expect(
        PaymentWebhookAuth.isAuthorized(
          headers: {'X-Payment-Webhook-Key': primary},
          primarySecret: primary,
          legacySecret: legacy,
        ),
        isTrue,
      );
      expect(
        PaymentWebhookAuth.isAuthorized(
          headers: {'X-Payment-Secret': primary},
          primarySecret: primary,
          legacySecret: '',
        ),
        isTrue,
      );
      expect(
        PaymentWebhookAuth.isAuthorized(
          headers: {'x-payment-secret': legacy},
          primarySecret: primary,
          legacySecret: legacy,
        ),
        isTrue,
      );
      expect(
        PaymentWebhookAuth.isAuthorized(
          headers: {},
          primarySecret: primary,
          legacySecret: legacy,
        ),
        isFalse,
      );
      expect(
        PaymentWebhookAuth.isAuthorized(
          headers: {'x-payment-webhook-key': 'wrong-key'},
          primarySecret: primary,
          legacySecret: legacy,
        ),
        isFalse,
      );
      expect(
        PaymentWebhookAuth.isAuthorized(
          headers: {'x-payment-webhook-key': ''},
          primarySecret: '',
          legacySecret: '',
        ),
        isFalse,
        reason: 'Must fail closed when no webhook secrets are configured',
      );
    });
  });

  group('RBAC unification & group-3 hardening', () {
    test('normalizeStaffRole maps requester alias to cashier', () async {
      expect(normalizeStaffRole('REQUESTER'), 'cashier');
      expect(normalizeStaffRole('requester'), 'cashier');
      expect(normalizeStaffRole(' CASHIER '), 'cashier');
      expect(normalizeStaffRole('GAS_STATION'), 'gas_station');

      final guard = requireRoles({'admin', 'cashier'})((_) => Response.ok('ok'));
      final res = await guard(
        Request(
          'GET',
          Uri.parse('http://local/test'),
          context: {
            'user': {'role': 'REQUESTER'},
          },
        ),
      );
      expect(res.statusCode, 200);
    });

    test('ApiRouter blocks GAS_STATION from store/logistics and locks CASHIER vs DRIVER boundaries', () async {
      const testSecret = 'test-access-secret-for-rbac';
      final router = ApiRouter(jwtAccessSecret: testSecret).router;
      String accessJwt(String role, {int empId = 10}) => JWT({
        'id': '99',
        'username': 'test_$role',
        'role': role,
        'employee_id': empId,
        'type': 'access',
      }, issuer: 'https://s-link-pos.com').sign(
        SecretKey(testSecret),
      );

      final gasToken = accessJwt('GAS_STATION');
      for (final path in [
        '/products/search',
        '/orders',
        '/suppliers',
        '/jobs/list',
        '/shortages',
        '/stock-audit/summary',
        '/vehicles',
        '/hr/worklogs',
        '/customers/search',
      ]) {
        final res = await router.call(
          Request(
            'GET',
            Uri.parse('http://local$path'),
            headers: {'authorization': 'Bearer $gasToken'},
          ),
        );
        expect(res.statusCode, 403, reason: 'GAS_STATION must be forbidden on $path');
      }

      // DRIVER cannot access orders, suppliers, stock adjustment, product price edit, stock-audit approve, or chat leave action
      final driverToken = accessJwt('DRIVER');
      for (final reqSpec in [
        ('GET', '/orders', '{}'),
        ('GET', '/suppliers', ''),
        ('POST', '/stock/adjust', '{}'),
        ('PUT', '/products/1/price', '{}'),
        ('POST', '/stock-audit/approve', '{}'),
        ('POST', '/chat/messages/1/action-leave', '{"action":"APPROVED"}'),
      ]) {
        final res = await router.call(
          Request(
            reqSpec.$1,
            Uri.parse('http://local${reqSpec.$2}'),
            headers: {'authorization': 'Bearer $driverToken'},
            body: reqSpec.$3,
          ),
        );
        expect(
          res.statusCode,
          403,
          reason: 'DRIVER must be forbidden on ${reqSpec.$1} ${reqSpec.$2}',
        );
      }

      // CASHIER is blocked from chat leave approval (HR/ADMIN only),
      // while CASHIER passes stock-audit/approve role middleware (invalid JSON -> 400/500, not 403).
      final cashierToken = accessJwt('CASHIER');
      final cashierLeaveAction = await router.call(
        Request(
          'POST',
          Uri.parse('http://local/chat/messages/1/action-leave'),
          headers: {'authorization': 'Bearer $cashierToken'},
          body: jsonEncode({'action': 'APPROVED'}),
        ),
      );
      expect(cashierLeaveAction.statusCode, 403);

      final cashierAuditApprove = await router.call(
        Request(
          'POST',
          Uri.parse('http://local/stock-audit/approve'),
          headers: {'authorization': 'Bearer $cashierToken'},
          body: 'not-json',
        ),
      );
      expect(cashierAuditApprove.statusCode, isNot(403));
    });
  });
}
