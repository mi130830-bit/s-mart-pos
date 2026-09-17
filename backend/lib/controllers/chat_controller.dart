import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import '../db_config.dart';
import '../env_config.dart';

class ChatController {
  static final StreamController<String> _chatSseController =
      StreamController<String>.broadcast();

  Router get router {
    final router = Router();
    router.get('/stream', _streamChat);
    router.get('/messages', _getMessages);
    router.post('/messages', _sendMessage);
    router.post('/messages/<id>/action-leave', _actionLeaveRequest);
    router.post('/upload-image', _uploadImage);
    return router;
  }

  // ── Helper: Extract & Verify User from Request ───────────────────────────
  Map<String, dynamic>? _authenticate(Request req) {
    try {
      String? token;
      final authHeader = req.headers['authorization'];
      if (authHeader != null && authHeader.startsWith('Bearer ')) {
        token = authHeader.substring(7);
      } else {
        token = req.url.queryParameters['token'];
      }
      if (token == null || token.isEmpty) return null;

      final secret = EnvConfig()['JWT_ACCESS_SECRET'] ?? '';
      if (secret.isEmpty) return null;

      final jwt = JWT.verify(token, SecretKey(secret));
      return jwt.payload as Map<String, dynamic>?;
    } catch (_) {
      return null;
    }
  }

  // ── 1. SSE Stream: GET /api/v1/chat/stream?channel=general&token=... ─────
  Future<Response> _streamChat(Request req) async {
    final channel = req.url.queryParameters['channel'] ?? 'all';

    req.hijack((streamChannel) {
      final sink = streamChannel.sink;
      sink.add(
        utf8.encode(
          "HTTP/1.1 200 OK\r\n"
          "Content-Type: text/event-stream\r\n"
          "Cache-Control: no-cache\r\n"
          "Connection: keep-alive\r\n"
          "Access-Control-Allow-Origin: *\r\n"
          "X-Accel-Buffering: no\r\n\r\n",
        ),
      );

      void sendEvent(String eventType, Map<String, dynamic> data) {
        final payload = jsonEncode({'type': eventType, ...data});
        sink.add(utf8.encode('data: $payload\n\n'));
      }

      // Initial connected event
      sendEvent('connected', {'channel': channel, 'serverTime': DateTime.now().toIso8601String()});

      // Keep-alive ping every 15 seconds
      final pingTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        sink.add(utf8.encode(': ping\n\n'));
      });

      final subscription = _chatSseController.stream.listen((rawPayload) {
        try {
          final data = jsonDecode(rawPayload) as Map<String, dynamic>;
          final msgChannel = data['channel_id'] ?? data['channel'] ?? 'general';
          if (channel == 'all' || msgChannel == channel) {
            sink.add(utf8.encode('data: $rawPayload\n\n'));
          }
        } catch (_) {
          sink.add(utf8.encode('data: $rawPayload\n\n'));
        }
      });

      streamChannel.stream.listen(
        (_) {},
        onDone: () {
          pingTimer.cancel();
          subscription.cancel();
          sink.close();
        },
        onError: (_) {
          pingTimer.cancel();
          subscription.cancel();
          sink.close();
        },
      );
    });
  }

  // ── 2. Get Message History: GET /api/v1/chat/messages ────────────────────
  Future<Response> _getMessages(Request req) async {
    try {
      final params = req.url.queryParameters;
      final channel = params['channel'] ?? 'general';
      final limit = int.tryParse(params['limit'] ?? '50') ?? 50;
      final beforeId = int.tryParse(params['before_id'] ?? '');

      final conn = await DbConfig().connection;

      String sql;
      Map<String, dynamic> queryParams = {'channel': channel, 'limit': limit};

      if (beforeId != null) {
        sql = '''
          SELECT id, channel_id, sender_id, sender_name, sender_role,
                 message_type, content, metadata, created_at
          FROM chat_messages
          WHERE channel_id = :channel AND id < :before_id
          ORDER BY id DESC
          LIMIT :limit
        ''';
        queryParams['before_id'] = beforeId;
      } else {
        sql = '''
          SELECT id, channel_id, sender_id, sender_name, sender_role,
                 message_type, content, metadata, created_at
          FROM chat_messages
          WHERE channel_id = :channel
          ORDER BY id DESC
          LIMIT :limit
        ''';
      }

      final res = await conn.execute(sql, queryParams);

      final messages = res.rows.map((row) {
        dynamic meta;
        final rawMeta = row.colByName('metadata');
        if (rawMeta != null && rawMeta.isNotEmpty) {
          try {
            meta = jsonDecode(rawMeta);
          } catch (_) {
            meta = rawMeta;
          }
        }

        return {
          'id': int.tryParse(row.colByName('id') ?? '0') ?? 0,
          'channel_id': row.colByName('channel_id') ?? 'general',
          'sender_id': row.colByName('sender_id') ?? '',
          'sender_name': row.colByName('sender_name') ?? '',
          'sender_role': row.colByName('sender_role') ?? 'employee',
          'message_type': row.colByName('message_type') ?? 'text',
          'content': row.colByName('content') ?? '',
          'metadata': meta,
          'created_at': row.colByName('created_at') ?? '',
        };
      }).toList();

      // Return in ascending order (oldest to newest)
      final ordered = messages.reversed.toList();

      return Response.ok(
        jsonEncode({'success': true, 'messages': ordered}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln('❌ [ChatController/getMessages] Error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'message': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ── 3. Send Message: POST /api/v1/chat/messages ──────────────────────────
  Future<Response> _sendMessage(Request req) async {
    try {
      final authUser = _authenticate(req);
      final bodyStr = await req.readAsString();
      final Map<String, dynamic> data = jsonDecode(bodyStr);

      final channel = (data['channel_id'] ?? 'general').toString();
      String senderId = (data['sender_id'] ?? '').toString();
      String senderName = (data['sender_name'] ?? '').toString();
      String senderRole = (data['sender_role'] ?? '').toString();

      if (authUser != null) {
        if (senderId.isEmpty) senderId = authUser['sub']?.toString() ?? authUser['id']?.toString() ?? '';
        if (senderName.isEmpty) senderName = authUser['name']?.toString() ?? 'พนักงาน';
        if (senderRole.isEmpty) senderRole = authUser['role']?.toString() ?? 'employee';
      }
      if (senderName.isEmpty) senderName = 'พนักงาน';
      if (senderRole.isEmpty) senderRole = 'employee';
      final messageType = (data['message_type'] ?? 'text').toString();
      final content = (data['content'] ?? '').toString();
      Map<String, dynamic>? metadata = data['metadata'] != null
          ? Map<String, dynamic>.from(data['metadata'] as Map)
          : null;

      if (content.trim().isEmpty && messageType == 'text') {
        return Response.badRequest(
          body: jsonEncode({'success': false, 'message': 'Content cannot be empty'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final conn = await DbConfig().connection;

      // Special handling: if message is leave_request, record to leave_request table
      if (messageType == 'leave_request' && metadata != null) {
        try {
          // Resolve employee_id
          int? employeeId;
          final empRes = await conn.execute(
            '''
            SELECT id FROM employee_profile 
            WHERE user_id = :uid 
               OR id = :uid 
               OR firebase_uid = :uid 
               OR display_name = :name 
            ORDER BY 
              is_active DESC,
              (user_id = :uid) DESC,
              (id = :uid) DESC,
              (display_name = :name) DESC,
              id DESC
            LIMIT 1
            ''',
            {'uid': senderId, 'name': senderName},
          );
          if (empRes.rows.isNotEmpty) {
            employeeId = int.tryParse(empRes.rows.first.colByName('id') ?? '');
          }

          if (employeeId != null) {
            final format = metadata['leave_format']?.toString().toUpperCase() ?? 'FULL_DAY';
            final startStr = metadata['start_date']?.toString();
            final endStr = metadata['end_date']?.toString();
            double days = (metadata['total_days'] as num?)?.toDouble() ?? 1.0;

            if (format == 'HALF_DAY_MORNING' || format == 'HALF_DAY_AFTERNOON' || format == 'HALF_MORNING' || format == 'HALF_AFTERNOON') {
              days = 0.5;
            } else if (format == 'FULL_DAY' && startStr != null && endStr != null) {
              try {
                final s = DateTime.parse(startStr);
                final e = DateTime.parse(endStr);
                final sDate = DateTime(s.year, s.month, s.day);
                final eDate = DateTime(e.year, e.month, e.day);
                final diff = eDate.difference(sDate).inDays;
                days = (diff >= 0 ? diff + 1 : 1).toDouble();
              } catch (_) {}
            }
            metadata['total_days'] = days;

            final leaveInsertRes = await conn.execute(
              '''
              INSERT INTO leave_request
                (employee_id, leave_type, leave_format, start_date, end_date, total_days, reason, status)
              VALUES
                (:empId, :type, :format, :start, :end, :days, :reason, 'PENDING')
              ''',
              {
                'empId': employeeId,
                'type': metadata['leave_type'] ?? 'PERSONAL',
                'format': format,
                'start': metadata['start_date'],
                'end': metadata['end_date'],
                'days': days,
                'reason': metadata['reason'] ?? '',
              },
            );
            metadata['leave_id'] = leaveInsertRes.lastInsertID.toInt();
            metadata['status'] = 'PENDING';
          }
        } catch (leaveErr) {
          stderr.writeln('⚠️ [ChatController] Error syncing leave_request: $leaveErr');
        }
      }

      final metaJsonStr = metadata != null ? jsonEncode(metadata) : null;

      final insertRes = await conn.execute(
        '''
        INSERT INTO chat_messages
          (channel_id, sender_id, sender_name, sender_role, message_type, content, metadata, created_at)
        VALUES
          (:channel, :senderId, :senderName, :senderRole, :msgType, :content, :metadata, NOW())
        ''',
        {
          'channel': channel,
          'senderId': senderId,
          'senderName': senderName,
          'senderRole': senderRole,
          'msgType': messageType,
          'content': content,
          'metadata': metaJsonStr,
        },
      );

      final newId = insertRes.lastInsertID.toInt();
      final nowStr = DateTime.now().toIso8601String();

      final messageObj = {
        'id': newId,
        'channel_id': channel,
        'sender_id': senderId,
        'sender_name': senderName,
        'sender_role': senderRole,
        'message_type': messageType,
        'content': content,
        'metadata': metadata,
        'created_at': nowStr,
      };

      // Broadcast to all SSE listeners
      _chatSseController.add(
        jsonEncode({
          'type': 'new_message',
          'channel_id': channel,
          'message': messageObj,
        }),
      );

      // Push FCM notification ไปยังพนักงานคนอื่น (fire-and-forget ไม่บล็อก response)
      _sendFcmToChannel(
        channel: channel,
        senderName: senderName,
        senderId: senderId,
        messageType: messageType,
        content: content,
      );

      // ส่งแจ้งเตือน Telegram (POS notfy) ทันทีหากเป็นคำขอลางาน
      if (messageType == 'leave_request' && metadata != null) {
        _notifyLeaveRequestSubmitted(
          senderName: senderName,
          senderRole: senderRole,
          metadata: metadata,
        );
      }

      return Response.ok(
        jsonEncode({'success': true, 'message': messageObj}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln('❌ [ChatController/sendMessage] Error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'message': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ── 4. Action Leave: POST /api/v1/chat/messages/<id>/action-leave ────────
  Future<Response> _actionLeaveRequest(Request req, String idStr) async {
    try {
      final messageId = int.tryParse(idStr);
      if (messageId == null) {
        return Response.badRequest(body: jsonEncode({'success': false, 'message': 'Invalid id'}));
      }

      final bodyStr = await req.readAsString();
      final Map<String, dynamic> data = jsonDecode(bodyStr);
      final action = (data['action'] ?? '').toString().toUpperCase(); // APPROVED or REJECTED
      final approverName = (data['approver_name'] ?? 'Admin').toString();
      final approverIdStr = data['approver_id']?.toString() ?? '';

      if (action != 'APPROVED' && action != 'REJECTED') {
        return Response.badRequest(
          body: jsonEncode({'success': false, 'message': 'Action must be APPROVED or REJECTED'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final conn = await DbConfig().connection;

      // 1. Fetch current chat message
      final msgRes = await conn.execute(
        'SELECT channel_id, metadata, sender_name FROM chat_messages WHERE id = :id LIMIT 1',
        {'id': messageId},
      );
      if (msgRes.rows.isEmpty) {
        return Response.notFound(jsonEncode({'success': false, 'message': 'Message not found'}));
      }

      final row = msgRes.rows.first;
      final channel = row.colByName('channel_id') ?? 'general';
      final senderName = row.colByName('sender_name') ?? 'พนักงาน';
      final rawMeta = row.colByName('metadata');
      Map<String, dynamic> metadata = {};
      if (rawMeta != null && rawMeta.isNotEmpty) {
        try {
          metadata = Map<String, dynamic>.from(jsonDecode(rawMeta));
        } catch (_) {}
      }

      final leaveId = metadata['leave_id'];

      // 2. Update leave_request in MySQL
      if (leaveId != null) {
        int? approverUserId;
        if (approverIdStr.isNotEmpty) {
          final userRes = await conn.execute(
            '''
            SELECT user_id FROM employee_profile 
            WHERE user_id = :uid 
               OR id = :uid 
               OR firebase_uid = :uid 
               OR display_name = :name 
            ORDER BY 
              is_active DESC,
              (user_id = :uid) DESC,
              (id = :uid) DESC,
              (display_name = :name) DESC,
              id DESC
            LIMIT 1
            ''',
            {'uid': approverIdStr, 'name': approverName},
          );
          if (userRes.rows.isNotEmpty) {
            approverUserId = int.tryParse(userRes.rows.first.colByName('user_id') ?? '');
          }
        }

        await conn.execute(
          '''
          UPDATE leave_request
          SET status = :status,
              approved_by = :approver,
              approved_at = IF(:status = 'APPROVED', NOW(), approved_at)
          WHERE id = :leaveId
          ''',
          {
            'status': action,
            'approver': approverUserId,
            'leaveId': leaveId,
          },
        );
      }

      // 3. Update chat_messages metadata
      metadata['status'] = action;
      metadata['approved_by_name'] = approverName;
      metadata['action_at'] = DateTime.now().toIso8601String();

      await conn.execute(
        'UPDATE chat_messages SET metadata = :meta WHERE id = :id',
        {'meta': jsonEncode(metadata), 'id': messageId},
      );

      // 4. Broadcast SSE event
      _chatSseController.add(
        jsonEncode({
          'type': 'leave_status_changed',
          'channel_id': channel,
          'message_id': messageId,
          'status': action,
          'approved_by_name': approverName,
          'metadata': metadata,
        }),
      );

      // ส่งแจ้งเตือนอัปเดตผลการพิจารณาใบลาเข้า Telegram
      _notifyLeaveStatusChanged(
        senderName: senderName,
        action: action,
        approverName: approverName,
        metadata: metadata,
      );

      return Response.ok(
        jsonEncode({'success': true, 'status': action, 'metadata': metadata}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln('❌ [ChatController/actionLeaveRequest] Error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'message': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ── 5. Upload Chat Photo: POST /api/v1/chat/upload-image ─────────────────
  Future<Response> _uploadImage(Request req) async {
    try {
      final bodyStr = await req.readAsString();
      final Map<String, dynamic> data = jsonDecode(bodyStr);
      final String imageBase64 = data['image']?.toString() ?? '';
      if (imageBase64.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({'success': false, 'message': 'No image data'}),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final bytes = base64Decode(imageBase64);
      final proofsDir = Directory('${EnvConfig().writableDir}/bills/proofs');
      if (!proofsDir.existsSync()) {
        proofsDir.createSync(recursive: true);
      }

      final fileName = 'chat_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(9999)}.jpg';
      final file = File('${proofsDir.path}/$fileName');
      await file.writeAsBytes(bytes);

      final relativeUrl = '/public/bills/proofs/$fileName';

      return Response.ok(
        jsonEncode({
          'success': true,
          'url': relativeUrl,
          'filename': fileName,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln('❌ [ChatController/uploadImage] Error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'message': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ── 6. Send FCM Push Notification to Channel Members ────────────────────
  Future<void> _sendFcmToChannel({
    required String channel,
    required String senderName,
    required String senderId,
    required String messageType,
    required String content,
  }) async {
    try {
      final fcmServerKey = EnvConfig()['FCM_SERVER_KEY'] ?? '';
      if (fcmServerKey.isEmpty) {
        stderr.writeln('⚠️ [ChatController/FCM] FCM_SERVER_KEY not set — skipping push');
        return;
      }

      final conn = await DbConfig().connection;

      // Query fcm_token ของ users ทุกคน (ยกเว้นผู้ส่งเอง)
      final tokenRes = await conn.execute(
        '''
        SELECT id, fcm_token FROM user
        WHERE fcm_token IS NOT NULL
          AND fcm_token != ''
          AND id != :senderId
        ''',
        {'senderId': senderId},
      );

      if (tokenRes.rows.isEmpty) return;

      // สร้าง notification body จาก messageType
      final String notifBody = switch (messageType) {
        'image' => '📷 ส่งรูปภาพ',
        'leave_request' => '📝 ขอลางาน',
        _ => content.length > 80 ? '${content.substring(0, 80)}...' : content,
      };

      // ชื่อ channel ภาษาไทย
      final String channelLabel = switch (channel) {
        'logistics' => 'แชทหลังบ้าน',
        'storefront' => 'แชทหน้าบ้าน',
        _ => 'แชทรวม',
      };

      // ยิง FCM แบบ Legacy HTTP ไปหาแต่ละ token
      for (final row in tokenRes.rows) {
        final token = row.colByName('fcm_token') ?? '';
        if (token.isEmpty) continue;

        final body = jsonEncode({
          'to': token,
          'priority': 'high',
          'data': {
            'type': 'chat_message',
            'channel': channel,
            'title': '$senderName • $channelLabel',
            'body': notifBody,
          },
          'notification': {
            'title': '$senderName • $channelLabel',
            'body': notifBody,
            'sound': 'default',
          },
          'android': {
            'priority': 'high',
            'notification': {
              'channel_id': 'slink_notify_default',
              'sound': 'default',
            },
          },
        });

        try {
          final response = await http.post(
            Uri.parse('https://fcm.googleapis.com/fcm/send'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'key=$fcmServerKey',
            },
            body: body,
          ).timeout(const Duration(seconds: 5));

          if (response.statusCode != 200) {
            stderr.writeln('⚠️ [ChatController/FCM] Push failed (${response.statusCode}): ${response.body}');
          }
        } catch (e) {
          stderr.writeln('⚠️ [ChatController/FCM] Push error for token $token: $e');
        }
      }
    } catch (e) {
      stderr.writeln('⚠️ [ChatController/FCM] Outer error: $e');
    }
  }

  // ── 7. Send Telegram Notification (POS notfy) ───────────────────────────
  Future<void> _sendTelegramNotification(String message) async {
    try {
      final token = EnvConfig().telegramNotifyToken;
      final chatId = EnvConfig().telegramNotifyChatId;
      if (token.isEmpty || chatId.isEmpty) {
        stderr.writeln('⚠️ [ChatController/Telegram] Token or Chat ID is empty');
        return;
      }

      final url = Uri.parse('https://api.telegram.org/bot$token/sendMessage');
      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'chat_id': chatId,
          'text': message,
          'parse_mode': 'HTML',
        }),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) {
        stderr.writeln('⚠️ [ChatController/Telegram] Send failed (${response.statusCode}): ${response.body}');
      }
    } catch (e) {
      stderr.writeln('⚠️ [ChatController/Telegram] Send error: $e');
    }
  }

  void _notifyLeaveRequestSubmitted({
    required String senderName,
    required String senderRole,
    required Map<String, dynamic> metadata,
  }) {
    final leaveType = switch (metadata['leave_type']?.toString().toUpperCase()) {
      'SICK' => 'ลาป่วย 🤒',
      'BUSINESS' || 'PERSONAL' => 'ลากิจ 💼',
      'ANNUAL' || 'VACATION' => 'ลาพักร้อน 🌴',
      _ => metadata['leave_type']?.toString() ?? 'ลางาน',
    };

    final leaveFormat = switch (metadata['leave_format']?.toString().toUpperCase()) {
      'HALF_DAY_MORNING' => 'ครึ่งวันเช้า',
      'HALF_DAY_AFTERNOON' => 'ครึ่งวันบ่าย',
      _ => 'เต็มวัน',
    };

    final start = metadata['start_date'] ?? '-';
    final end = metadata['end_date'] ?? start;
    final totalDays = metadata['total_days'] ?? 1.0;
    final reason = metadata['reason']?.toString().trim();
    final cleanReason = (reason != null && reason.isNotEmpty) ? reason : '-';

    final text = '📝 <b>มีคำขอลางานใหม่! (S-Link)</b>\n\n'
        '👤 <b>พนักงาน:</b> $senderName ($senderRole)\n'
        '🏷️ <b>ประเภท:</b> $leaveType ($leaveFormat)\n'
        '📅 <b>วันที่:</b> $start ถึง $end\n'
        '⏳ <b>รวม:</b> $totalDays วัน\n'
        '💬 <b>เหตุผล:</b> $cleanReason\n\n'
        '👉 <i>ตรวจสอบและกดอนุมัติได้ในห้องแชท S-Link</i>';

    _sendTelegramNotification(text);
  }

  void _notifyLeaveStatusChanged({
    required String senderName,
    required String action,
    required String approverName,
    required Map<String, dynamic> metadata,
  }) {
    final statusText = action == 'APPROVED' ? '✅ อนุมัติเรียบร้อย' : '❌ ปฏิเสธคำขอ';
    final leaveType = switch (metadata['leave_type']?.toString().toUpperCase()) {
      'SICK' => 'ลาป่วย',
      'BUSINESS' || 'PERSONAL' => 'ลากิจ',
      'ANNUAL' || 'VACATION' => 'ลาพักร้อน',
      _ => metadata['leave_type']?.toString() ?? 'ลางาน',
    };
    final start = metadata['start_date'] ?? '-';
    final end = metadata['end_date'] ?? start;

    final text = '📋 <b>อัปเดตผลการพิจารณาคำขอลางาน</b>\n\n'
        '👤 <b>พนักงาน:</b> $senderName\n'
        '🏷️ <b>ประเภท:</b> $leaveType ($start ถึง $end)\n'
        '📌 <b>ผลการพิจารณา:</b> <b>$statusText</b>\n'
        '✍️ <b>ผู้ดำเนินการ:</b> $approverName\n\n'
        '<i>ระบบลงเวลาและห้องแชทอัปเดตสถานะเรียบร้อยแล้ว</i>';

    _sendTelegramNotification(text);
  }
}

