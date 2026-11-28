import '../services/chat_push_service.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import '../db_config.dart';
import '../env_config.dart';
import '../middlewares/role_middleware.dart';
import '../services/image_storage_service.dart';
import '../services/leave_clockout_helper.dart';

part 'chat_leave_handlers.dart';

class ChatController {
  static final StreamController<String> _chatSseController =
      StreamController<String>.broadcast();

  Router get router {
    final router = Router();
    router.get('/stream', _streamChat);
    router.get('/messages', _getMessages);
    router.post('/messages', _sendMessage);
    router.post('/messages/<id>/action-leave', (Request r, String id) => _actionLeaveRequest(r, id));
    router.post('/upload-image', (Request r) => _uploadImage(r));
    return router;
  }

  /// Internal server-to-server router protected by `internalServiceAuthMiddleware`.
  /// Used by scheduled LXC cron reminders so they never depend on user passwords.
  Router get internalRouter {
    final router = Router();
    router.post('/system-alert', _sendSystemAlert);
    return router;
  }

  // ── 0. Internal System Alert: POST /api/v1/chat-internal/system-alert ───
  Future<Response> _sendSystemAlert(Request req) async {
    try {
      final bodyStr = await req.readAsString();
      final Map<String, dynamic> data = jsonDecode(bodyStr);

      final channel = (data['channel_id'] ?? 'general').toString().trim();
      const allowedChannels = {'general', 'logistics', 'storefront'};
      if (!allowedChannels.contains(channel)) {
        return Response.badRequest(
          body: jsonEncode({
            'success': false,
            'message': 'Invalid channel_id',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final content = (data['content'] ?? '').toString().trim();
      if (content.isEmpty) {
        return Response.badRequest(
          body: jsonEncode({
            'success': false,
            'message': 'Content cannot be empty',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final senderId = (data['sender_id'] ?? '0').toString().trim();
      final senderName = (data['sender_name'] ?? 'ระบบแจ้งเตือน').toString().trim();
      final senderRole = (data['sender_role'] ?? 'system').toString().trim();
      final messageType = (data['message_type'] ?? 'text').toString().trim();
      final dryRun = data['dry_run'] == true;
      final metadata = data['metadata'] is Map
          ? Map<String, dynamic>.from(data['metadata'] as Map)
          : null;
      final onlyClockedInToday =
          data['only_clocked_in_today'] == true ||
          metadata?['only_clocked_in_today'] == true;
      final effectiveMetadata = onlyClockedInToday
          ? <String, dynamic>{...?metadata, 'only_clocked_in_today': true}
          : metadata;

      final conn = await DbConfig().connection;
      if (dryRun) {
        await conn.execute('SELECT 1');
        return Response.ok(
          jsonEncode({
            'success': true,
            'dry_run': true,
            'channel_id': channel,
            'sender_name': senderName,
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final metaJsonStr = effectiveMetadata != null ? jsonEncode(effectiveMetadata) : null;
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
        'metadata': effectiveMetadata,
        'created_at': nowStr,
      };

      _chatSseController.add(
        jsonEncode({
          'type': 'new_message',
          'channel_id': channel,
          'message': messageObj,
        }),
      );

      unawaited(
        DbConfig.backgroundTask(
          () => ChatPushService().send(
            channel: channel,
            senderName: senderName,
            senderId: senderId,
            messageType: messageType,
            content: content,
            messageId: newId,
            onlyClockedInToday: onlyClockedInToday,
          ),
        ),
      );

      return Response.ok(
        jsonEncode({'success': true, 'message': messageObj}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln('❌ [ChatController/sendSystemAlert] Error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'message': e.toString()}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ── 1. SSE Stream: GET /api/v1/chat/stream?channel=general&token=... ─────
  Future<Response> _streamChat(Request req) async {
    final channel = req.url.queryParameters['channel'] ?? 'all';
    final user = req.context['user'] as Map<String, dynamic>?;
    if (user == null) return Response.unauthorized('Authentication required');
    final role = user['role']?.toString() ?? '';
    if (channel != 'all' && !ChatPushService.permits(channel, role)) {
      return Response.forbidden('Channel not permitted');
    }

    req.hijack((streamChannel) {
      final sink = streamChannel.sink;
      sink.add(
        utf8.encode(
          "HTTP/1.1 200 OK\r\n"
          "Content-Type: text/event-stream\r\n"
          "Cache-Control: no-cache\r\n"
          "Connection: keep-alive\r\n"
          "X-Accel-Buffering: no\r\n\r\n",
        ),
      );

      void sendEvent(String eventType, Map<String, dynamic> data) {
        final payload = jsonEncode({'type': eventType, ...data});
        sink.add(utf8.encode('data: $payload\n\n'));
      }

      // Initial connected event
      sendEvent('connected', {
        'channel': channel,
        'serverTime': DateTime.now().toIso8601String(),
      });

      // Keep-alive ping every 15 seconds
      final pingTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        sink.add(utf8.encode(': ping\n\n'));
      });

      final subscription = _chatSseController.stream.listen((rawPayload) {
        try {
          final data = jsonDecode(rawPayload) as Map<String, dynamic>;
          final msgChannel = data['channel_id'] ?? data['channel'] ?? 'general';
          if (ChatPushService.permits(msgChannel.toString(), role) &&
              (channel == 'all' || msgChannel == channel)) {
            sink.add(utf8.encode('data: $rawPayload\n\n'));
          }
        } catch (_) {
          /* Invalid events must not bypass channel authorization. */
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
      final user = req.context['user'] as Map<String, dynamic>?;
      if (user == null ||
          !ChatPushService.permits(channel, user['role']?.toString() ?? '')) {
        return Response.forbidden('Channel not permitted');
      }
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
      final authUser = req.context['user'] as Map<String, dynamic>?;
      if (authUser == null) {
        return Response.unauthorized('Authentication required');
      }
      final bodyStr = await req.readAsString();
      final Map<String, dynamic> data = jsonDecode(bodyStr);

      final channel = (data['channel_id'] ?? 'general').toString();
      final senderId = (authUser['id'] ?? authUser['sub'] ?? '').toString();
      var senderName =
          (authUser['employee_name'] ??
                  authUser['displayName'] ??
                  authUser['username'] ??
                  'พนักงาน')
              .toString();
      final senderRole = (authUser['role'] ?? '').toString();
      if (senderId.isEmpty || !ChatPushService.permits(channel, senderRole)) {
        return Response.forbidden('Channel not permitted');
      }
      final messageType = (data['message_type'] ?? 'text').toString();
      final content = (data['content'] ?? '').toString();
      Map<String, dynamic>? metadata = data['metadata'] != null
          ? Map<String, dynamic>.from(data['metadata'] as Map)
          : null;

      if (content.trim().isEmpty && messageType == 'text') {
        return Response.badRequest(
          body: jsonEncode({
            'success': false,
            'message': 'Content cannot be empty',
          }),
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
            final format =
                metadata['leave_format']?.toString().toUpperCase() ??
                'FULL_DAY';
            final startStr = metadata['start_date']?.toString();
            final endStr = metadata['end_date']?.toString();
            double days = (metadata['total_days'] as num?)?.toDouble() ?? 1.0;

            if (format == 'HALF_DAY_MORNING' ||
                format == 'HALF_DAY_AFTERNOON' ||
                format == 'HALF_MORNING' ||
                format == 'HALF_AFTERNOON') {
              days = 0.5;
            } else if (format == 'FULL_DAY' &&
                startStr != null &&
                endStr != null) {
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

            final parsedStart = DateTime.tryParse(startStr ?? '');
            final parsedEnd = DateTime.tryParse(endStr ?? '');
            String? requestedClockOut;
            if (parsedStart != null && parsedEnd != null) {
              requestedClockOut =
                  await LeaveClockOutHelper.resolveRequestedClockOut(
                conn,
                employeeId: employeeId,
                leaveFormat: format,
                startDate: parsedStart,
                endDate: parsedEnd,
                rawRequestedClockOut: metadata['requested_clock_out'],
              );
              if (requestedClockOut != null) {
                metadata['requested_clock_out'] = requestedClockOut;
              }
            }

            final leaveInsertRes = await conn.execute(
              '''
              INSERT INTO leave_request
                (employee_id, leave_type, leave_format, start_date, end_date, total_days, reason, status, requested_clock_out)
              VALUES
                (:empId, :type, :format, :start, :end, :days, :reason, 'PENDING', :requestedClockOut)
              ''',
              {
                'empId': employeeId,
                'type': metadata['leave_type'] ?? 'PERSONAL',
                'format': format,
                'start': metadata['start_date'],
                'end': metadata['end_date'],
                'days': days,
                'reason': metadata['reason'] ?? '',
                'requestedClockOut': requestedClockOut,
              },
            );
            metadata['leave_id'] = leaveInsertRes.lastInsertID.toInt();
            metadata['status'] = 'PENDING';
          }
        } catch (leaveErr) {
          stderr.writeln(
            '⚠️ [ChatController] Error syncing leave_request: $leaveErr',
          );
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

      // Push must not delay chat acknowledgement; isolate its DB connection.
      unawaited(
        DbConfig.backgroundTask(
          () => ChatPushService().send(
            channel: channel,
            senderName: senderName,
            senderId: senderId,
            messageType: messageType,
            content: content,
            messageId: newId,
          ),
        ),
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
}
