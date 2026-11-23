import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';

import 'lan_or_staff_auth_middleware.dart';

/// Sliding-window per-IP rate limiter to curb credential stuffing, PIN brute
/// forcing, and unauthenticated flood traffic.
class IpRateLimiter {
  IpRateLimiter({
    required this.maxRequests,
    required this.window,
    DateTime Function()? nowFn,
    Set<String> trustedProxyIps = defaultTrustedProxyIps,
  }) : _nowFn = nowFn ?? DateTime.now,
       _trustedProxyIps = trustedProxyIps.map(LanSecurity.normalizeIp).toSet();

  static const Set<String> defaultTrustedProxyIps = {
    '192.168.1.203',
    '127.0.0.1',
    '::1',
  };

  final int maxRequests;
  final Duration window;
  final DateTime Function() _nowFn;
  final Set<String> _trustedProxyIps;
  final Map<String, List<DateTime>> _buckets = {};

  /// Resolves the caller's IP address, trusting proxy headers only when the
  /// immediate peer socket is an authorized local proxy (Cloudflare Tunnel).
  String resolveClientIp(Request request) {
    final connInfo = request.context['shelf.io.connection_info'];
    final peerIp = connInfo is HttpConnectionInfo
        ? LanSecurity.normalizeIp(connInfo.remoteAddress.address)
        : '';

    if (peerIp.isNotEmpty && _trustedProxyIps.contains(peerIp)) {
      final cfIp = LanSecurity.normalizeIp(
        request.headers['cf-connecting-ip'] ?? '',
      );
      if (cfIp.isNotEmpty) return cfIp;

      final xff = request.headers['x-forwarded-for'] ?? '';
      if (xff.trim().isNotEmpty) {
        final first = LanSecurity.normalizeIp(xff.split(',').first);
        if (first.isNotEmpty) return first;
      }
    }

    return peerIp.isNotEmpty ? peerIp : 'unknown';
  }

  /// Records a hit for [clientKey] and returns the `Retry-After` seconds if
  /// the rate limit is exceeded, or `null` when allowed.
  int? checkAndRecord(String clientKey) {
    final now = _nowFn();
    final cutoff = now.subtract(window);

    if (_buckets.length > 500) {
      _buckets.removeWhere(
        (_, timestamps) =>
            timestamps.isEmpty || !timestamps.last.isAfter(cutoff),
      );
    }

    final bucket = _buckets.putIfAbsent(clientKey, () => <DateTime>[]);
    bucket.removeWhere((ts) => !ts.isAfter(cutoff));

    if (bucket.length >= maxRequests) {
      final wait = bucket.first.add(window).difference(now);
      final retryAfterSeconds = wait.inSeconds > 0 ? wait.inSeconds : 1;
      return retryAfterSeconds;
    }

    bucket.add(now);
    return null;
  }
}

/// Applies per-IP rate limiting to a Shelf route handler.
Middleware ipRateLimitMiddleware({
  required int maxRequests,
  required Duration window,
  IpRateLimiter? limiter,
  Set<String> trustedProxyIps = IpRateLimiter.defaultTrustedProxyIps,
}) {
  final rateLimiter =
      limiter ??
      IpRateLimiter(
        maxRequests: maxRequests,
        window: window,
        trustedProxyIps: trustedProxyIps,
      );

  return (Handler innerHandler) {
    return (Request request) async {
      final clientIp = rateLimiter.resolveClientIp(request);
      final retryAfter = rateLimiter.checkAndRecord(clientIp);
      if (retryAfter != null) {
        return Response(
          429,
          body: jsonEncode({
            'status': 'error',
            'code': 'RATE_LIMITED',
            'message': 'ส่งคำขอถี่เกินไป กรุณารอสักครู่แล้วลองใหม่อีกครั้ง',
          }),
          headers: {
            'content-type': 'application/json',
            'retry-after': '$retryAfter',
            'cache-control': 'no-store',
          },
        );
      }
      return innerHandler(request);
    };
  };
}
