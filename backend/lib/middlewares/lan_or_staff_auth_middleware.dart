import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import '../env_config.dart';
import 'internal_service_auth_middleware.dart';
import 'jwt_middleware.dart';

/// Helpers for verifying whether an HTTP request came directly from the local
/// store LAN rather than through a reverse proxy or public tunnel.
class LanSecurity {
  const LanSecurity._();

  static const Set<String> defaultBlockedProxyIps = {'192.168.1.203'};

  /// Normalizes IP literals, stripping IPv4-mapped IPv6 prefixes (`::ffff:`)
  /// and zone identifiers before private/blocked IP checks.
  static String normalizeIp(String raw) {
    var ip = raw.trim().toLowerCase();
    if (ip.isEmpty) return '';
    if (ip.startsWith('[') && ip.endsWith(']')) {
      ip = ip.substring(1, ip.length - 1);
    }
    final zoneIdx = ip.indexOf('%');
    if (zoneIdx != -1) {
      ip = ip.substring(0, zoneIdx);
    }
    if (ip.startsWith('::ffff:')) {
      ip = ip.substring(7);
    }
    return ip;
  }

  /// Returns true only for loopback or RFC1918/link-local LAN addresses.
  static bool isPrivateLanIp(String rawIp) {
    final ip = normalizeIp(rawIp);
    if (ip.isEmpty) return false;
    if (ip == '::1' || ip.startsWith('127.')) return true;
    if (ip.startsWith('10.') || ip.startsWith('192.168.')) return true;

    final octets = ip.split('.');
    if (octets.length == 4 && octets[0] == '172') {
      final second = int.tryParse(octets[1]);
      if (second != null && second >= 16 && second <= 31) {
        return true;
      }
    }

    if (ip.startsWith('fe80:') ||
        ip.startsWith('fc') ||
        ip.startsWith('fd')) {
      return true;
    }
    return false;
  }

  /// Detects Cloudflare / reverse-proxy headers so tunneled external traffic
  /// is never mistaken for a direct LAN device.
  static bool hasProxyHeaders(Request request) {
    const proxyHeaders = [
      'cf-connecting-ip',
      'cf-ray',
      'x-forwarded-for',
      'true-client-ip',
      'forwarded',
    ];
    for (final header in proxyHeaders) {
      final value = request.headers[header];
      if (value != null && value.trim().isNotEmpty) {
        return true;
      }
    }
    return false;
  }

  /// Returns true only when the TCP peer is on a private LAN IP, is NOT the
  /// Cloudflare Tunnel container (`192.168.1.203` by default), and carries no
  /// reverse-proxy forwarding headers.
  static bool isTrustedDirectLanRequest(
    Request request, {
    Set<String> blockedProxyIps = defaultBlockedProxyIps,
  }) {
    final connInfo = request.context['shelf.io.connection_info'];
    if (connInfo is! HttpConnectionInfo) return false;

    final normalizedPeer = normalizeIp(connInfo.remoteAddress.address);
    if (normalizedPeer.isEmpty) return false;

    final blocked = blockedProxyIps.map(normalizeIp).toSet();
    if (blocked.contains(normalizedPeer)) return false;
    if (hasProxyHeaders(request)) return false;

    return isPrivateLanIp(normalizedPeer);
  }
}

/// Restricts internal/LAN-facing routes (cashier feed, live GPS dashboard,
/// invoice downloads) to either:
/// 1) valid `X-Internal-Secret` (`INTERNAL_API_SECRET`),
/// 2) valid POS staff `Bearer` access JWT, or
/// 3) direct un-proxied local LAN / loopback requests.
Middleware lanOrStaffAuthMiddleware({
  String? internalSecret,
  String? jwtAccessSecret,
  Set<String> blockedProxyIps = LanSecurity.defaultBlockedProxyIps,
}) {
  final expectedSecret =
      (internalSecret ?? (EnvConfig()['INTERNAL_API_SECRET'] ?? '')).trim();
  final jwtGuard = jwtMiddleware(accessSecret: jwtAccessSecret);

  return (Handler innerHandler) {
    final jwtWrapped = jwtGuard(innerHandler);
    return (Request request) async {
      final providedSecret = request.headers['x-internal-secret'] ?? '';
      if (expectedSecret.isNotEmpty &&
          InternalServiceAuth.constantTimeEquals(
            providedSecret,
            expectedSecret,
          )) {
        return innerHandler(request);
      }

      final authHeader =
          request.headers[HttpHeaders.authorizationHeader]?.trim() ?? '';
      if (authHeader.toLowerCase().startsWith('bearer ')) {
        return jwtWrapped(request);
      }

      // Support ?token=<jwt> for browser EventSource (SSE) which cannot set custom headers
      final queryToken = request.method.toUpperCase() == 'GET'
          ? (request.url.queryParameters['token']?.trim() ?? '')
          : '';
      if (queryToken.isNotEmpty) {
        final authedReq = request.change(
          headers: {HttpHeaders.authorizationHeader: 'Bearer $queryToken'},
        );
        return jwtWrapped(authedReq);
      }

      if (LanSecurity.isTrustedDirectLanRequest(
        request,
        blockedProxyIps: blockedProxyIps,
      )) {
        return innerHandler(request);
      }

      return Response.unauthorized(
        jsonEncode({
          'status': 'error',
          'error': 'Staff or LAN authentication required',
        }),
        headers: {
          'content-type': 'application/json',
          'cache-control': 'no-store',
        },
      );
    };
  };
}
