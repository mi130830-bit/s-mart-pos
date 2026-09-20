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

        stdout.writeln('\nUpdating config/mobile_app in Firestore: admin=143, others=142, force_update_all=false...');
        final fieldsUpdate = {
          'latest_version': {'stringValue': '5.1.4'},
          'latest_build_number': {'integerValue': '143'},
          'min_required_build_number': {'integerValue': '142'},
          'min_admin_version': {'integerValue': '143'},
          'min_admin_build_number': {'integerValue': '143'},
          'min_requester_version': {'integerValue': '142'},
          'min_requester_build_number': {'integerValue': '142'},
          'min_driver_version': {'integerValue': '142'},
          'min_driver_build_number': {'integerValue': '142'},
          'min_hr_version': {'integerValue': '142'},
          'min_gas_station_version': {'integerValue': '142'},
          'force_update_all': {'booleanValue': false},
          'play_store_url': {'stringValue': 'https://play.google.com/store/apps/details?id=com.sorbolikan.slink'},
        };

        final firestoreUrl1 = 'https://firestore.googleapis.com/v1/projects/fir-link-a8266/databases/(default)/documents/config/mobile_app?updateMask.fieldPaths=latest_version&updateMask.fieldPaths=latest_build_number&updateMask.fieldPaths=min_required_build_number&updateMask.fieldPaths=min_admin_version&updateMask.fieldPaths=min_admin_build_number&updateMask.fieldPaths=min_requester_version&updateMask.fieldPaths=min_requester_build_number&updateMask.fieldPaths=min_driver_version&updateMask.fieldPaths=min_driver_build_number&updateMask.fieldPaths=min_hr_version&updateMask.fieldPaths=min_gas_station_version&updateMask.fieldPaths=force_update_all&updateMask.fieldPaths=play_store_url';

        final updateRes1 = await http.patch(
          Uri.parse(firestoreUrl1),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $idToken',
          },
          body: jsonEncode({'fields': fieldsUpdate}),
        );

        stdout.writeln('Firestore config/mobile_app Update Status: ${updateRes1.statusCode}');
        stdout.writeln('Firestore Response: ${updateRes1.body}');

        stdout.writeln('\nUpdating app_settings/version_control in Firestore: admin=143, others=142, force_update_all=false...');
        final firestoreUrl2 = 'https://firestore.googleapis.com/v1/projects/fir-link-a8266/databases/(default)/documents/app_settings/version_control?updateMask.fieldPaths=latest_version&updateMask.fieldPaths=latest_build_number&updateMask.fieldPaths=min_required_build_number&updateMask.fieldPaths=min_admin_version&updateMask.fieldPaths=min_admin_build_number&updateMask.fieldPaths=min_requester_version&updateMask.fieldPaths=min_requester_build_number&updateMask.fieldPaths=min_driver_version&updateMask.fieldPaths=min_driver_build_number&updateMask.fieldPaths=min_hr_version&updateMask.fieldPaths=min_gas_station_version&updateMask.fieldPaths=force_update_all&updateMask.fieldPaths=play_store_url';

        final updateRes2 = await http.patch(
          Uri.parse(firestoreUrl2),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $idToken',
          },
          body: jsonEncode({'fields': fieldsUpdate}),
        );

        stdout.writeln('Firestore app_settings/version_control Update Status: ${updateRes2.statusCode}');
        stdout.writeln('Firestore Response: ${updateRes2.body}');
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
