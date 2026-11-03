import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:backend/db_config.dart';
import 'package:backend/env_config.dart';
Future<void> main() async {
 final conn=await DbConfig().connection;
 final rows=await conn.execute("SELECT DISTINCT fcm_token FROM user WHERE isActive=1 AND fcm_token IS NOT NULL AND fcm_token != ''");
 final tokens=rows.rows.map((r)=>r.assoc()['fcm_token']!).toList();
 final body=jsonEncode({'channel':'general','senderId':'0','messageId':0,'title':'S-Link validation only','body':'No notification delivered','tokens':tokens,'dryRun':true});
 final timestamp=DateTime.now().millisecondsSinceEpoch.toString();
 final signature=Hmac(sha256,utf8.encode(EnvConfig()['CHAT_PUSH_RELAY_SECRET']!)).convert(utf8.encode('$timestamp.$body')).toString();
 final url=Uri.parse(EnvConfig()['CHAT_PUSH_RELAY_URL']!);
 final denied=await http.post(url,headers:{'content-type':'application/json'},body:body);
 if(denied.statusCode!=401) throw StateError('Unsigned request not rejected: ${denied.statusCode}');
 stdout.writeln('PASS unsigned request rejected');
 final result=await http.post(url,headers:{'content-type':'application/json','x-chat-timestamp':timestamp,'x-chat-signature':signature},body:body).timeout(const Duration(seconds:45));
 if(result.statusCode!=200) throw StateError('Relay returned ${result.statusCode}');
 final data=jsonDecode(result.body);
 stdout.writeln('FCM DRY RUN: recipients=${tokens.length}, accepted=${data['accepted']}, invalid=${(data['invalidIndexes'] as List).length}');
 for(final failure in (data['failed'] as List)) {stdout.writeln('FCM validation error: ${failure['code']}');}
 await conn.close();
}
