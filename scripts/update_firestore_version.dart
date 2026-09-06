import 'dart:io';
import 'dart:convert';
import 'package:mysql_client_plus/mysql_client_plus.dart';
import 'package:http/http.dart' as http;

Future<void> main() async {
  final hosts = ['192.168.1.201', '127.0.0.1'];
  MySQLConnection? conn;
  
  for (final host in hosts) {
    try {
      final c = await MySQLConnection.createConnection(
        host: host,
        port: 3306,
        userName: 'admin',
        password: '1234',
        databaseName: 'sorborikan',
      );
      await c.connect();
      stdout.writeln('Connected to MySQL at $host');
      conn = c;
      break;
    } catch (e) {
      stdout.writeln('Failed connecting to $host: $e');
    }
  }

  if (conn == null) {
    stdout.writeln('Cannot connect to MySQL');
    return;
  }

  try {
    final result = await conn.execute("SELECT setting_key, setting_value FROM system_settings WHERE setting_key LIKE '%firebase%'");
    String email = '';
    String password = '';
    for (final row in result.rows) {
      final key = row.colByName('setting_key');
      final val = row.colByName('setting_value');
      if (key == 'firebase_auth_email') email = val ?? '';
      if (key == 'firebase_auth_password') password = val ?? '';
    }

    if (email.isNotEmpty && password.isNotEmpty) {
      stdout.writeln('\nLogging in to Firebase Auth via REST...');
      final authRes = await http.post(
        Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=AIzaSyAByLdPSuMwH8bS2VjXfTPCtnp8EyE8EZ0'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'email': email,
          'password': password,
          'returnSecureToken': true,
        }),
      );

      stdout.writeln('Auth Status: ${authRes.statusCode}');
      if (authRes.statusCode == 200) {
        final authData = jsonDecode(authRes.body);
        final idToken = authData['idToken'];
        final localId = authData['localId'];
        stdout.writeln('Auth Success! UID: $localId');

        stdout.writeln('\nUpdating config/mobile_app in Firestore to 5.0.14+132 (all roles updated)...');
        final firestoreUrl = 'https://firestore.googleapis.com/v1/projects/fir-link-a8266/databases/(default)/documents/config/mobile_app?updateMask.fieldPaths=latest_version&updateMask.fieldPaths=latest_build_number&updateMask.fieldPaths=min_required_build_number&updateMask.fieldPaths=min_admin_version&updateMask.fieldPaths=min_requester_version&updateMask.fieldPaths=min_driver_version&updateMask.fieldPaths=min_hr_version&updateMask.fieldPaths=min_gas_station_version';

        final updateRes = await http.patch(
          Uri.parse(firestoreUrl),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $idToken',
          },
          body: jsonEncode({
            'fields': {
              'latest_version': {'stringValue': '5.0.15'},
              'latest_build_number': {'integerValue': '133'},
              'min_required_build_number': {'integerValue': '133'},
              'min_admin_version': {'integerValue': '133'},
              'min_requester_version': {'integerValue': '133'},
              'min_driver_version': {'integerValue': '133'},
              'min_hr_version': {'integerValue': '133'},
              'min_gas_station_version': {'integerValue': '133'},
            }
          }),
        );

        stdout.writeln('Firestore Update Status: ${updateRes.statusCode}');
        stdout.writeln('Firestore Response: ${updateRes.body}');
      } else {
        stdout.writeln('Auth Failed: ${authRes.body}');
      }
    }
  } catch (e) {
    stdout.writeln('Error: $e');
  } finally {
    await conn.close();
  }
}
