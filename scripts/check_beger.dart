import 'dart:io';
import 'package:mysql_client_plus/mysql_client_plus.dart';

Future<void> main() async {
  final conn = await MySQLConnection.createConnection(
    host: '192.168.1.201',
    port: 3306,
    userName: 'admin',
    password: '1234',
    databaseName: 'sorborikan',
  );
  await conn.connect();

  var countRes = await conn.execute("""
    SELECT COUNT(*) as total_items, COALESCE(SUM(stockQuantity), 0) as total_stock 
    FROM product 
    WHERE isActive = 1 AND deletedAt IS NULL 
      AND (name LIKE '%beger%' OR name LIKE '%berger%' OR name LIKE '%เบเยอร์%') 
      AND (name LIKE '%2in1%' OR name LIKE '%2 in 1%')
  """);

  for (var row in countRes.rows) {
    stdout.writeln('Total Beger 2in1 Items: ${row.colByName("total_items")}, Total Stock: ${row.colByName("total_stock")}');
  }

  var itemsRes = await conn.execute("""
    SELECT id, name, retailPrice, stockQuantity 
    FROM product 
    WHERE isActive = 1 AND deletedAt IS NULL 
      AND (name LIKE '%beger%' OR name LIKE '%berger%' OR name LIKE '%เบเยอร์%') 
      AND (name LIKE '%2in1%' OR name LIKE '%2 in 1%')
    ORDER BY stockQuantity DESC, name ASC
    LIMIT 20
  """);

  stdout.writeln('\nSample Items:');
  for (var row in itemsRes.rows) {
    stdout.writeln('- [${row.colByName("id")}] ${row.colByName("name")} (สต็อก: ${row.colByName("stockQuantity")} | ราคา: ฿${row.colByName("retailPrice")})');
  }

  await conn.close();
}
