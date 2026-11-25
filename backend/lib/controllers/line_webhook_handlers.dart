part of 'line_controller.dart';

extension _LineWebhookHandlers on LineController {
  Future<Response> _handleWebhook(Request request) async {
    try {
      final payload = await request.readAsString();
      final signature = request.headers['x-line-signature'];
      final secret = EnvConfig().lineChannelSecret.trim();
      if (secret.isEmpty ||
          !_webhookSignatureVerifier.verify(
            rawBody: payload,
            signature: signature,
            channelSecret: secret,
          )) {
        stderr.writeln('❌ Missing secret or invalid LINE webhook signature');
        return Response.forbidden('Invalid LINE webhook signature');
      }
      final body = jsonDecode(payload);

      final events = body['events'] as List<dynamic>;

      for (var event in events) {
        final type = event['type'];
        final userId = event['source']['userId'];

        // replyToken might be null
        final replyToken = event['replyToken'];

        stdout.writeln(
          '📩 Line Webhook: Type=$type, UserId=$userId, Text=${event['message']?['text']}',
        );

        // 🟢 Handle Follow
        if (type == 'follow') {
          await _lineService.replyMessage(
            replyToken,
            'สวัสดีครับ! ยินดีต้อนรับสู่ระบบสมาชิก ร้านส.บริการ ท่าข้าม\n\nแตะเมนูสมาชิกใน LINE เพื่อสมัครหรือเชื่อมบัญชีอย่างปลอดภัยครับ',
          );
          continue;
        }

        // 🟡 Handle Message & Postback
        String? commandText;
        if (type == 'message' && event['message']['type'] == 'text') {
          commandText = (event['message']['text'] as String).trim();
        } else if (type == 'postback') {
          commandText = event['postback']['data'].toString().trim();
          stdout.writeln('📩 Postback Data: $commandText');
        }

        if (commandText != null) {
          final cmd = commandText;

          // 1. Is it Unregister?
          if (cmd == 'ยกเลิกสมาชิก' || cmd.toUpperCase() == 'UNREGISTER') {
            await _handleUnregister(userId, replyToken);
            continue;
          }

          // 2. Check Member Status First (ALWAYS AVAILABLE 24/7)
          var linkedData = await _getLinkedMemberData(userId);

          // Phone-only linking is deliberately disabled. A phone number is an
          // unverified contact, never proof that the LINE user owns a member.
          if (linkedData == null && RegExp(r'^[0-9]{10}$').hasMatch(cmd)) {
            await _lineService.replyMessage(
              replyToken,
              'เพื่อความปลอดภัย ระบบไม่ผูกสมาชิกด้วยเบอร์โทรอย่างเดียวครับ กรุณาแตะเมนูสมาชิกเพื่อส่งคำขอ หรือสแกน QR จากพนักงานที่ร้าน',
            );
            continue;
          }

          // 3. Main Commands (Register/Member/Catalog)
          if (cmd.toLowerCase().contains('register') ||
              cmd.contains('สมัคร') ||
              cmd.contains('สมาชิก') ||
              cmd.contains('QR')) {
            if (linkedData != null) {
              final liffId = '2009815377-VjmykeWs'; // ✅ Corrected LIFF ID
              final memberCode = linkedData['memberCode'];
              final name = linkedData['firstName'];
              final points = linkedData['currentPoints'] ?? 0;

              // Generate QR Code URL
              final qrUrl =
                  'https://api.qrserver.com/v1/create-qr-code/?size=300x300&data=$memberCode';

              // Construct Flex Message
              final flexMessage = {
                'type': 'flex',
                'altText': 'บัตรสมาชิก S-Link',
                'contents': {
                  'type': 'bubble',
                  'header': {
                    'type': 'box',
                    'layout': 'vertical',
                    'contents': [
                      {
                        'type': 'text',
                        'text': 'MEMBERSHIP CARD',
                        'weight': 'bold',
                        'color': '#1DB446',
                        'size': 'sm',
                      },
                      {
                        'type': 'text',
                        'text': 'ร้านส.บริการ ท่าข้าม',
                        'weight': 'bold',
                        'size': 'xl',
                        'margin': 'md',
                      },
                    ],
                  },
                  'hero': {
                    'type': 'image',
                    'url': qrUrl,
                    'size': 'xl',
                    'aspectRatio': '1:1',
                    'aspectMode': 'cover',
                    'action': {'type': 'uri', 'uri': qrUrl},
                  },
                  'body': {
                    'type': 'box',
                    'layout': 'vertical',
                    'contents': [
                      {
                        'type': 'text',
                        'text': name,
                        'weight': 'bold',
                        'size': 'xl',
                        'align': 'center',
                      },
                      {
                        'type': 'text',
                        'text': 'Member: $memberCode',
                        'size': 'xs',
                        'color': '#aaaaaa',
                        'wrap': true,
                        'align': 'center',
                        'margin': 'xs',
                      },
                      {'type': 'separator', 'margin': 'xl'},
                      {
                        'type': 'box',
                        'layout': 'horizontal',
                        'margin': 'xl',
                        'contents': [
                          {
                            'type': 'text',
                            'text': 'P O I N T S',
                            'size': 'sm',
                            'color': '#555555',
                            'flex': 0,
                          },
                          {
                            'type': 'text',
                            'text': '$points',
                            'size': 'xl',
                            'weight': 'bold',
                            'align': 'end',
                            'color': '#111111',
                          },
                        ],
                      },
                    ],
                  },
                  'footer': {
                    'type': 'box',
                    'layout': 'vertical',
                    'spacing': 'sm',
                    'contents': [
                      {
                        'type': 'button',
                        'style': 'primary',
                        'color': '#1DB446',
                        'action': {
                          'type': 'uri',
                          'label': '🎟️ แลกรางวัล / ดูคูปอง',
                          'uri': 'https://liff.line.me/$liffId',
                        },
                      },
                    ],
                  },
                },
              };

              await _lineService.reply(replyToken, [flexMessage]);
            } else {
              await _lineService.replyMessage(
                replyToken,
                'กรุณาแตะเมนูสมาชิกใน LINE เพื่อสมัครด้วยบัญชี LINE ที่ยืนยันแล้วครับ หากมีเบอร์เดิม ระบบจะส่งคำขอให้พนักงานตรวจสอบโดยไม่เขียนทับบัญชีเดิม',
              );
            }
            continue;
          }

          // 7. Other Command Logic
          if (cmd.toUpperCase().startsWith('REF-ID:')) {
            await _lineService.replyMessage(
              replyToken,
              'ยกเลิกการผูกด้วย REF-ID แล้วเพื่อความปลอดภัยครับ กรุณาใช้คำขอในหน้า สมาชิก หรือสแกน QR ครั้งเดียวจากพนักงานที่ร้าน',
            );
          } else if (cmd == 'คะแนน' || cmd == 'แต้ม' || cmd == 'Point') {
            await _handlePointCheck(userId, replyToken);
          } else if (cmd == 'ประวัติ' ||
              cmd == 'ประวัติการซื้อ' ||
              cmd == 'History') {
            await _handleHistory(userId, replyToken);
          }
        }
      }

      return Response.ok('OK');
    } catch (e) {
      stderr.writeln('Webhook Error: $e');
      return Response.internalServerError(body: 'Error processing webhook');
    }
  }

  // History Handler
  Future<void> _handleHistory(String userId, String replyToken) async {
    try {
      final conn = await DbConfig().connection;
      // Find customerId from lineUserId
      final userRes = await conn.execute(
        'SELECT id FROM customer WHERE line_user_id = :uid',
        {'uid': userId},
      );

      if (userRes.numOfRows == 0) {
        await _lineService.replyMessage(
          replyToken,
          'คุณยังไม่ได้ผูกบัญชีสมาชิกครับ',
        );
        return;
      }

      final customerId = userRes.rows.first.colAt(0);

      // Get Last 5 Orders
      final orderRes = await conn.execute(
        'SELECT id, grandTotal, createdAt FROM `order` WHERE customerId = :cid ORDER BY id DESC LIMIT 5',
        {'cid': customerId},
      );

      if (orderRes.numOfRows == 0) {
        await _lineService.replyMessage(
          replyToken,
          '🤷‍♂️ ยังไม่พบประวัติการสั่งซื้อครับ',
        );
        return;
      }

      final buffer = StringBuffer('📜 ประวัติการซื้อ 5 รายการล่าสุด:\n');
      for (final row in orderRes.rows) {
        final id = row.colAt(0);
        final price = double.tryParse(row.colAt(1) ?? '0') ?? 0;
        final dateStr = row.colAt(2);

        // Simple date formatting if string
        String dateDisplay = dateStr ?? '-';
        if (dateStr != null && dateStr.length > 10) {
          dateDisplay = dateStr.substring(0, 10);
        }

        buffer.writeln('#$id - $dateDisplay (฿$price)');
      }

      await _lineService.replyMessage(replyToken, buffer.toString());
    } catch (e) {
      stderr.writeln('History Error: $e');
      await _lineService.replyMessage(
        replyToken,
        'ไม่สามารถดูประวัติได้ขณะนี้',
      );
    }
  }

  Future<Map<String, dynamic>?> _getLinkedMemberData(String userId) async {
    try {
      final conn = await DbConfig().connection;
      // 🟢 Robust Lookup: Trim whitespace and check isDeleted
      final res = await conn.execute(
        '''SELECT id, memberCode, firstName, 
           COALESCE((SELECT SUM(points_earned - points_used) 
                     FROM point_ledger pl 
                     WHERE pl.customer_id = customer.id 
                       AND (expires_at IS NULL OR expires_at > NOW())), 0) as currentPoints
           FROM customer 
           WHERE TRIM(line_user_id) = :uid 
             AND (isDeleted = 0 OR isDeleted IS NULL)''',
        {'uid': userId.trim()},
      );

      if (res.numOfRows > 0) {
        final row = res.rows.first;
        final data = {
          'id': row.colAt(0),
          'memberCode': row.colAt(1) ?? '',
          'firstName': row.colAt(2) ?? 'สมาชิก',
          'currentPoints': int.tryParse(row.colAt(3)?.toString() ?? '0') ?? 0,
        };
        stdout.writeln(
          '✅ Member Found: ${data['firstName']} (Points: ${data['currentPoints']})',
        );
        return data;
      }

      stdout.writeln('🔍 Member Not Found for Line ID: $userId');
      return null;
    } catch (e, stack) {
      stdout.writeln('❌ Get Member Data Error: $e\n$stack');
      return null;
    }
  }

  Future<void> _handlePointCheck(String userId, String replyToken) async {
    try {
      final conn = await DbConfig().connection;
      final results = await conn.execute(
        '''SELECT c.firstName, 
           COALESCE((SELECT SUM(points_earned - points_used) 
                     FROM point_ledger pl 
                     WHERE pl.customer_id = c.id 
                       AND (expires_at IS NULL OR expires_at > NOW())), 0) as currentPoints
           FROM customer c 
           WHERE c.line_user_id = :uid''',
        {'uid': userId},
      );

      if (results.numOfRows > 0) {
        final row = results.rows.first;
        final name = row.colAt(0) ?? 'ลูกค้า';
        final points = int.tryParse(row.colAt(1)?.toString() ?? '0') ?? 0;
        await _lineService.replyMessage(
          replyToken,
          'คุณ $name มีแต้มสะสมทั้งหมด: $points คะแนน',
        );
      } else {
        await _lineService.replyMessage(
          replyToken,
          'ไม่พบบัญชีสมาชิก กรุณาพิมพ์ "Register" เพื่อสมัคร',
        );
      }
    } catch (e) {
      await _lineService.replyMessage(
        replyToken,
        'ไม่สามารถตรวจสอบคะแนนได้ในขณะนี้',
      );
    }
  }

  Future<void> _handleUnregister(String userId, String replyToken) async {
    try {
      final conn = await DbConfig().connection;
      final res = await conn.execute(
        'UPDATE customer SET line_user_id = NULL, line_display_name = NULL WHERE line_user_id = :uid',
        {'uid': userId},
      );

      if (res.affectedRows > BigInt.zero) {
        await _lineService.replyMessage(
          replyToken,
          'ยกเลิกการผูกบัญชีสมาชิกเรียบร้อยครับ 👋',
        );
      } else {
        await _lineService.replyMessage(
          replyToken,
          'คุณยังไม่ได้เป็นสมาชิก หรือไม่ได้ผูกบัญชีไว้ครับ',
        );
      }
    } catch (e) {
      await _lineService.replyMessage(
        replyToken,
        'เกิดข้อผิดพลาดในการยกเลิกสมาชิก',
      );
    }
  }
}
