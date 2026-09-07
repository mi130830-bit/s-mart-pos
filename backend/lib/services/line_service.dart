import 'dart:convert';
import 'package:http/http.dart' as http;
import 'dart:io';
import '../db_config.dart';
import '../env_config.dart';

class LineService {
  // Fallback token if not set in DB or env — kept for reference only
  static const String defaultChannelAccessToken =
      'rbwbRRNy8wjP2GDiKog0TlimQwr7WZ0FIXrQu0FjzApCF4Qfu3zBB5Pm+lMLiUgoJFUdgrHJMZCq0wznkxCosr3B6QUHIvKuPSIO/BFVzs7lLcfHNwjQ0vDdre+VJ/eB1nysWDpSbVprK9PwZhlpkQdB04t89/1O/w1cDnyilFU==';

  static const String n8nWebhookUrl = 'http://192.168.1.205:5678/webhook/pos-notify';

  // Load token from DB first, then fallback to EnvConfig/env
  Future<String> getAccessToken() async {
    try {
      // 1. Try Database (system_settings) first
      final conn = await DbConfig().connection;
      final results = await conn.execute(
        "SELECT setting_value FROM system_settings WHERE setting_key = 'line_channel_access_token'",
      );

      if (results.numOfRows > 0) {
        final dbToken = results.rows.first.colAt(0)?.toString().trim();
        if (dbToken != null && dbToken.isNotEmpty) {
          return dbToken;
        }
      }

      // 2. Try EnvConfig (from .env file)
      final envCfgToken = EnvConfig().lineChannelToken.trim();
      if (envCfgToken.isNotEmpty) {
        return envCfgToken;
      }

      // 3. Try OS Environment Variable
      final envToken = Platform.environment['LINE_CHANNEL_TOKEN']?.trim();
      if (envToken != null && envToken.isNotEmpty) {
        return envToken;
      }
    } catch (e) {
      stderr.writeln('Error loading Line Token: $e');
    }

    return defaultChannelAccessToken;
  }

  // Future<void> setAccessToken(String token) async {
  //   _channelAccessToken = token;
  // }

  /// Push text message to LINE user (dispatches to n8n Hub on LXC 105 with fallback)
  Future<bool> pushMessage(String userId, String text) async {
    final token = await getAccessToken();

    // 1. Try dispatching via n8n Automation Hub (LXC 105)
    try {
      final n8nUri = Uri.parse(n8nWebhookUrl);
      final res = await http
          .post(
            n8nUri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event': 'line_push_message',
              'to': userId,
              'text': text,
              'lineToken': token,
            }),
          )
          .timeout(const Duration(seconds: 3));

      if (res.statusCode == 200) {
        stdout.writeln('✅ [LINE via n8n Hub] Push Message OK → $userId');
        return true;
      }
      stderr.writeln('⚠️ [LINE via n8n Hub] HTTP ${res.statusCode}, falling back to direct LINE API');
    } catch (e) {
      stderr.writeln('⚠️ [LINE via n8n Hub] Dispatch failed ($e), falling back to direct LINE API');
    }

    // 2. Direct Fallback to LINE Messaging API
    return _pushMessageDirect(userId, text, token: token);
  }

  Future<bool> _pushMessageDirect(String userId, String text, {String? token}) async {
    final authToken = token ?? await getAccessToken();
    if (authToken.isEmpty) {
      stderr.writeln('⚠️ Line Token not configured — skipping push.');
      return false;
    }

    final url = Uri.parse('https://api.line.me/v2/bot/message/push');
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $authToken',
    };
    final body = jsonEncode({
      'to': userId,
      'messages': [
        {'type': 'text', 'text': text},
      ],
    });

    try {
      final response = await http.post(url, headers: headers, body: body);
      if (response.statusCode != 200) {
        stderr.writeln('❌ [LINE Direct] Push Message Failed: HTTP ${response.statusCode}');
        stderr.writeln('❌ [LINE Direct] Response Body: ${response.body}');
      } else {
        stdout.writeln('✅ [LINE Direct] Push Message OK → $userId');
      }
      return response.statusCode == 200;
    } catch (e) {
      stderr.writeln('Line Push Error: $e');
      return false;
    }
  }

  /// Push image to LINE user (dispatches to n8n Hub on LXC 105 with fallback)
  Future<bool> pushImage(
    String userId,
    String imageUrl, {
    String? previewUrl,
  }) async {
    final token = await getAccessToken();

    // 1. Try dispatching via n8n Automation Hub (LXC 105)
    try {
      final n8nUri = Uri.parse(n8nWebhookUrl);
      final res = await http
          .post(
            n8nUri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event': 'line_push_image',
              'to': userId,
              'imageUrl': imageUrl,
              'previewUrl': previewUrl ?? imageUrl,
              'lineToken': token,
            }),
          )
          .timeout(const Duration(seconds: 3));

      if (res.statusCode == 200) {
        stdout.writeln('✅ [LINE via n8n Hub] Push Image OK → $userId');
        return true;
      }
      stderr.writeln('⚠️ [LINE via n8n Hub] HTTP ${res.statusCode}, falling back to direct LINE API');
    } catch (e) {
      stderr.writeln('⚠️ [LINE via n8n Hub] Dispatch failed ($e), falling back to direct LINE API');
    }

    // 2. Direct Fallback to LINE Messaging API
    return _pushImageDirect(userId, imageUrl, previewUrl: previewUrl, token: token);
  }

  Future<bool> _pushImageDirect(
    String userId,
    String imageUrl, {
    String? previewUrl,
    String? token,
  }) async {
    final authToken = token ?? await getAccessToken();
    if (authToken.isEmpty) return false;

    final url = Uri.parse('https://api.line.me/v2/bot/message/push');
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $authToken',
    };
    final body = jsonEncode({
      'to': userId,
      'messages': [
        {
          'type': 'image',
          'originalContentUrl': imageUrl,
          'previewImageUrl': previewUrl ?? imageUrl,
        },
      ],
    });

    try {
      final response = await http.post(url, headers: headers, body: body);
      if (response.statusCode != 200) {
        stderr.writeln('❌ [LINE Direct] Push Image Failed: HTTP ${response.statusCode}');
        stderr.writeln('❌ [LINE Direct] Response Body: ${response.body}');
      } else {
        stdout.writeln('✅ [LINE Direct] Push Image OK → $userId ($imageUrl)');
      }
      return response.statusCode == 200;
    } catch (e) {
      stderr.writeln('Line Push Image Error: $e');
      return false;
    }
  }

  /// Send a rich interactive Flex Message (dispatches to n8n Hub on LXC 105 with fallback)
  Future<bool> pushFlexMessage(
    String userId,
    String altText,
    Map<String, dynamic> contents,
  ) async {
    final token = await getAccessToken();

    // 1. Try dispatching via n8n Automation Hub (LXC 105)
    try {
      final n8nUri = Uri.parse(n8nWebhookUrl);
      final res = await http
          .post(
            n8nUri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event': 'line_push_flex',
              'to': userId,
              'altText': altText,
              'contents': contents,
              'lineToken': token,
            }),
          )
          .timeout(const Duration(seconds: 3));

      if (res.statusCode == 200) {
        stdout.writeln('✅ [LINE via n8n Hub] Push Flex OK → $userId');
        return true;
      }
      stderr.writeln('⚠️ [LINE via n8n Hub] HTTP ${res.statusCode}, falling back to direct LINE API');
    } catch (e) {
      stderr.writeln('⚠️ [LINE via n8n Hub] Dispatch failed ($e), falling back to direct LINE API');
    }

    // 2. Direct Fallback to LINE Messaging API
    return _pushFlexMessageDirect(userId, altText, contents, token: token);
  }

  Future<bool> _pushFlexMessageDirect(
    String userId,
    String altText,
    Map<String, dynamic> contents, {
    String? token,
  }) async {
    final authToken = token ?? await getAccessToken();
    if (authToken.isEmpty) return false;

    final url = Uri.parse('https://api.line.me/v2/bot/message/push');
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $authToken',
    };
    final body = jsonEncode({
      'to': userId,
      'messages': [
        {
          'type': 'flex',
          'altText': altText,
          'contents': contents,
        },
      ],
    });

    try {
      final response = await http.post(url, headers: headers, body: body);
      if (response.statusCode != 200) {
        stderr.writeln('❌ [LINE Direct] Push Flex Failed: HTTP ${response.statusCode}');
        stderr.writeln('❌ [LINE Direct] Response Body: ${response.body}');
      } else {
        stdout.writeln('✅ [LINE Direct] Push Flex Message OK → $userId');
      }
      return response.statusCode == 200;
    } catch (e) {
      stderr.writeln('Line Push Flex Error: $e');
      return false;
    }
  }

  // Reply Message (Generalized)
  Future<bool> reply(
    String replyToken,
    List<Map<String, dynamic>> messages,
  ) async {
    final token = await getAccessToken();
    if (token == defaultChannelAccessToken) {
      return false;
    }

    final url = Uri.parse('https://api.line.me/v2/bot/message/reply');
    final headers = {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };

    final body = jsonEncode({'replyToken': replyToken, 'messages': messages});

    try {
      final response = await http.post(url, headers: headers, body: body);
      if (response.statusCode != 200) {
        stderr.writeln('Line Reply Failed: ${response.body}');
      }
      return response.statusCode == 200;
    } catch (e) {
      stderr.writeln('Line Reply Error: $e');
      return false;
    }
  }

  // Legacy Text Reply Helper
  Future<bool> replyMessage(String replyToken, String text) async {
    return reply(replyToken, [
      {'type': 'text', 'text': text},
    ]);
  }

  // Helper for Image Reply (using public URL)
  Future<bool> replyImage(String replyToken, String imageUrl) async {
    return reply(replyToken, [
      {
        'type': 'image',
        'originalContentUrl': imageUrl,
        'previewImageUrl': imageUrl,
      },
    ]);
  }
}
