part of 'chat_controller.dart';

extension _ChatLeaveHandlers on ChatController {
  // ── 4. Action Leave: POST /api/v1/chat/messages/<id>/action-leave ────────
  Future<Response> _actionLeaveRequest(Request req, String idStr) async {
    try {
      final authUser = req.context['user'];
      final role = authUser is Map ? normalizeStaffRole(authUser['role']) : '';
      if (!{'admin', 'hr', 'owner', 'manager'}.contains(role)) {
        return Response.forbidden(
          jsonEncode({
            'success': false,
            'message': 'HR or ADMIN role required',
          }),
          headers: {'Content-Type': 'application/json'},
        );
      }

      final messageId = int.tryParse(idStr);
      if (messageId == null) {
        return Response.badRequest(
          body: jsonEncode({'success': false, 'message': 'Invalid id'}),
        );
      }

      final bodyStr = await req.readAsString();
      final Map<String, dynamic> data = jsonDecode(bodyStr);
      final action = (data['action'] ?? '')
          .toString()
          .toUpperCase(); // APPROVED or REJECTED
      final approverName = (data['approver_name'] ??
              (authUser is Map
                  ? (authUser['employee_name'] ?? authUser['username'])
                  : null) ??
              'Admin')
          .toString();
      final approverIdStr =
          (data['approver_id'] ?? (authUser is Map ? authUser['id'] : null))
                  ?.toString() ??
              '';

      if (action != 'APPROVED' && action != 'REJECTED') {
        return Response.badRequest(
          body: jsonEncode({
            'success': false,
            'message': 'Action must be APPROVED or REJECTED',
          }),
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
        return Response.notFound(
          jsonEncode({'success': false, 'message': 'Message not found'}),
        );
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
            approverUserId = int.tryParse(
              userRes.rows.first.colByName('user_id') ?? '',
            );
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
          {'status': action, 'approver': approverUserId, 'leaveId': leaveId},
        );

        if (action == 'APPROVED') {
          final appliedClockOut =
              await LeaveClockOutHelper.applyApprovedLeaveClockOut(
            conn,
            leaveId,
          );
          if (appliedClockOut != null) {
            metadata['applied_clock_out'] = appliedClockOut;
          }
        }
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
      ChatController._chatSseController.add(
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
      final fileName =
          'chat_${DateTime.now().millisecondsSinceEpoch}_${ImageStorageService.randomSuffix()}.jpg';
      final saved = await ImageStorageService.saveBase64Image(
        rawEncoded: imageBase64,
        subDir: 'bills/proofs',
        fileName: fileName,
      );

      return Response.ok(
        jsonEncode({
          'success': true,
          'url': saved.relativeUrl,
          'filename': saved.fileName,
        }),
        headers: {'Content-Type': 'application/json'},
      );
    } on ImageUploadException catch (e) {
      return Response(
        e.statusCode,
        body: jsonEncode({'success': false, 'message': e.message}),
        headers: {'Content-Type': 'application/json'},
      );
    } catch (e, st) {
      stderr.writeln('❌ [ChatController/uploadImage] Error: $e\n$st');
      return Response.internalServerError(
        body: jsonEncode({'success': false, 'message': 'Image upload failed'}),
        headers: {'Content-Type': 'application/json'},
      );
    }
  }

  // ── 6. Send FCM Push Notification to Channel Members ────────────────────
  // ── 7. Send Telegram Notification (POS notfy) ───────────────────────────
  Future<void> _sendTelegramNotification(String message) async {
    try {
      final token = EnvConfig().telegramNotifyToken;
      final chatId = EnvConfig().telegramNotifyChatId;
      if (token.isEmpty || chatId.isEmpty) {
        stderr.writeln(
          '⚠️ [ChatController/Telegram] Token or Chat ID is empty',
        );
        return;
      }

      final url = Uri.parse('https://api.telegram.org/bot$token/sendMessage');
      final response = await http
          .post(
            url,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'chat_id': chatId,
              'text': message,
              'parse_mode': 'HTML',
            }),
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode != 200) {
        stderr.writeln(
          '⚠️ [ChatController/Telegram] Send failed (${response.statusCode}): ${response.body}',
        );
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
    final leaveType = switch (metadata['leave_type']
        ?.toString()
        .toUpperCase()) {
      'SICK' => 'ลาป่วย 🤒',
      'BUSINESS' || 'PERSONAL' => 'ลากิจ 💼',
      'ANNUAL' || 'VACATION' => 'ลาพักร้อน 🌴',
      _ => metadata['leave_type']?.toString() ?? 'ลางาน',
    };

    final leaveFormat = switch (metadata['leave_format']
        ?.toString()
        .toUpperCase()) {
      'HALF_DAY_MORNING' => 'ครึ่งวันเช้า',
      'HALF_DAY_AFTERNOON' => 'ครึ่งวันบ่าย',
      _ => 'เต็มวัน',
    };

    final start = metadata['start_date'] ?? '-';
    final end = metadata['end_date'] ?? start;
    final totalDays = metadata['total_days'] ?? 1.0;
    final reason = metadata['reason']?.toString().trim();
    final cleanReason = (reason != null && reason.isNotEmpty) ? reason : '-';

    final text =
        '📝 <b>มีคำขอลางานใหม่! (S-Link)</b>\n\n'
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
    final statusText = action == 'APPROVED'
        ? '✅ อนุมัติเรียบร้อย'
        : '❌ ปฏิเสธคำขอ';
    final leaveType = switch (metadata['leave_type']
        ?.toString()
        .toUpperCase()) {
      'SICK' => 'ลาป่วย',
      'BUSINESS' || 'PERSONAL' => 'ลากิจ',
      'ANNUAL' || 'VACATION' => 'ลาพักร้อน',
      _ => metadata['leave_type']?.toString() ?? 'ลางาน',
    };
    final start = metadata['start_date'] ?? '-';
    final end = metadata['end_date'] ?? start;

    final text =
        '📋 <b>อัปเดตผลการพิจารณาคำขอลางาน</b>\n\n'
        '👤 <b>พนักงาน:</b> $senderName\n'
        '🏷️ <b>ประเภท:</b> $leaveType ($start ถึง $end)\n'
        '📌 <b>ผลการพิจารณา:</b> <b>$statusText</b>\n'
        '✍️ <b>ผู้ดำเนินการ:</b> $approverName\n\n'
        '<i>ระบบลงเวลาและห้องแชทอัปเดตสถานะเรียบร้อยแล้ว</i>';

    _sendTelegramNotification(text);
  }
}
