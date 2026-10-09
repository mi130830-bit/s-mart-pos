import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import '../db_config.dart';
import '../env_config.dart';

class ChatPushService {
  static bool permits(String channel, String role) {
    final r = role.toUpperCase();
    if (!['general', 'logistics', 'storefront'].contains(channel)) return false;
    if (channel == 'general' || r == 'ADMIN' || r == 'HR') return true;
    return channel == 'logistics'
        ? r == 'DRIVER'
        : ['CASHIER', 'REQUESTER'].contains(r);
  }

  Future<void> send({
    required String channel,
    required String senderName,
    required String senderId,
    required String messageType,
    required String content,
    required int messageId,
  }) async {
    final endpoint = EnvConfig()['CHAT_PUSH_RELAY_URL'] ?? '';
    final secret = EnvConfig()['CHAT_PUSH_RELAY_SECRET'] ?? '';
    if (endpoint.isEmpty || secret.isEmpty) {
      stderr.writeln('Chat push is not configured');
      return;
    }
    try {
      // Complete DB work within the request scope; never leave an unawaited DB task.
      final conn = await DbConfig().connection;
      final rows = await conn.execute(
        '''SELECT id, role, fcm_token FROM user
        WHERE isActive = 1 AND id != :sender AND fcm_token IS NOT NULL AND fcm_token != '' ''',
        {'sender': senderId},
      );
      final tokens = rows.rows
          .map((r) => r.assoc())
          .where((r) => permits(channel, r['role'] ?? ''))
          .map((r) => r['fcm_token']!)
          .toSet()
          .toList();
      final label = switch (channel) {
        'logistics' => 'แชทหลังบ้าน',
        'storefront' => 'แชทหน้าบ้าน',
        _ => 'แชทรวม',
      };
      final preview = switch (messageType) {
        'image' => '📷 ส่งรูปภาพ',
        'leave_request' => '📝 ขอลางาน',
        _ => String.fromCharCodes(content.runes.take(80)),
      };
      for (var offset = 0; offset < tokens.length; offset += 100) {
        final batch = tokens.skip(offset).take(100).toList();
        final body = jsonEncode({
          'channel': channel,
          'senderId': senderId,
          'messageId': messageId,
          'title': String.fromCharCodes('$senderName • $label'.runes.take(100)),
          'body': preview,
          'tokens': batch,
        });
        final timestamp = DateTime.now().millisecondsSinceEpoch.toString();
        final signature = Hmac(
          sha256,
          utf8.encode(secret),
        ).convert(utf8.encode('$timestamp.$body')).toString();
        final response = await http
            .post(
              Uri.parse(endpoint),
              headers: {
                'content-type': 'application/json',
                'x-chat-timestamp': timestamp,
                'x-chat-signature': signature,
              },
              body: body,
            )
            .timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) {
          stderr.writeln('Chat push relay status ${response.statusCode}');
          continue;
        }
        final result = jsonDecode(response.body) as Map<String, dynamic>;
        for (final index in (result['invalidIndexes'] as List? ?? const [])) {
          if (index is! int || index < 0 || index >= batch.length) continue;
          // Exact token predicate cannot erase a newer registration.
          await conn.execute(
            'UPDATE user SET fcm_token = NULL WHERE fcm_token = :token',
            {'token': batch[index]},
          );
        }
        stdout.writeln(
          'Chat push $messageId: ${result['accepted']}/${batch.length} accepted',
        );
      }
    } catch (e) {
      stderr.writeln('Chat push failed (${e.runtimeType})');
    }
  }
}
