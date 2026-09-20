import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';

void main() {
  final jwt = JWT({
    'id': 'system_bot',
    'username': 'system_bot',
    'role': 'admin',
    'type': 'access',
  }, issuer: 'https://s-link-pos.com');
  final token = jwt.sign(
    SecretKey('s_link_pos_secret_key_2026'),
    expiresIn: const Duration(days: 3650),
  );
  print(token);
}
