import 'dart:convert';
import 'dart:io';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';
import 'package:dotenv/dotenv.dart';

import 'package:backend/api_router.dart';
import 'package:backend/db_config.dart';
import 'package:backend/middlewares/cors_middleware.dart';
import 'package:backend/middlewares/jwt_middleware.dart';
import 'package:backend/middlewares/lan_or_staff_auth_middleware.dart';
import 'package:backend/controllers/paint_controller.dart';
import 'package:backend/services/firestore_cleanup_service.dart';
import 'package:backend/services/database_migration_service.dart';
import 'package:backend/env_config.dart';

void main(List<String> args) async {
  // Load .env
  final env = DotEnv(includePlatformEnvironment: true)..load();
  final port = int.parse(env['PORT'] ?? '8080');

  // Apply additive, idempotent schema upgrades before any request is served.
  await DatabaseMigrationService().run();

  // Locate public directory dynamically
  String findPublicDir() {
    final candidateDirs = [
      'backend/public',
      'public',
      '${Directory.current.path}/backend/public',
      '${Directory.current.path}/public',
      '${File(Platform.resolvedExecutable).parent.path}/backend/public',
      '${File(Platform.resolvedExecutable).parent.path}/public',
    ];
    for (final d in candidateDirs) {
      if (Directory(d).existsSync()) return d;
    }
    return 'public';
  }

  final publicDir = findPublicDir();

  // Static file handler for bill images etc.
  final staticHandler = createStaticHandler(
    publicDir,
    defaultDocument: 'index.html',
  );

  final writableDir = EnvConfig().writableDir;
  final writableStaticHandler = createStaticHandler(writableDir);

  final publicShopDir = '$publicDir/shop';
  final shopStaticHandler = Directory(publicShopDir).existsSync()
      ? createStaticHandler(publicShopDir, defaultDocument: 'index.html')
      : (Directory('$writableDir/shop').existsSync()
            ? createStaticHandler(
                '$writableDir/shop',
                defaultDocument: 'index.html',
              )
            : staticHandler);

  Response serveGpsHtml(Request req) {
    final candidatePaths = [
      '$writableDir/gps.html',
      '$publicDir/gps.html',
      'public/gps.html',
      'backend/public/gps.html',
      '${Directory.current.path}/public/gps.html',
      '${Directory.current.path}/backend/public/gps.html',
      '${File(Platform.resolvedExecutable).parent.path}/public/gps.html',
      '${File(Platform.resolvedExecutable).parent.path}/backend/public/gps.html',
    ];
    for (final p in candidatePaths) {
      final f = File(p);
      if (f.existsSync()) {
        return Response.ok(
          f.readAsStringSync(),
          headers: {'Content-Type': 'text/html; charset=utf-8'},
        );
      }
    }
    return Response.notFound('gps.html not found');
  }

  const shopCsp =
      "default-src 'self'; "
      "script-src 'self' 'unsafe-inline' https://static.line-scdn.net https://cdn.jsdelivr.net; "
      "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com https://cdn.jsdelivr.net; "
      "font-src 'self' https://fonts.gstatic.com data:; "
      "img-src 'self' data: blob: https:; "
      "connect-src 'self' https://api.line.me https://access.line.me https://static.line-scdn.net https://liffsdk.line-scdn.net https://api.namecheap.work https://firebasestorage.googleapis.com https://storage.googleapis.com; "
      "frame-ancestors 'self' https://liff.line.me";

  bool hasUnsafePathSegment(Uri url) {
    final lowerSegments = url.pathSegments.map((s) => s.toLowerCase()).toList();
    return url.path.contains('..') ||
        lowerSegments.any((s) => s.startsWith('.') || s.contains('backup'));
  }

  Response serveShopHtml(Request req) {
    final candidatePaths = [
      '$writableDir/shop/index.html',
      '$publicDir/shop/index.html',
      'backend/public/shop/index.html',
      'public/shop/index.html',
      '${Directory.current.path}/backend/public/shop/index.html',
      '${Directory.current.path}/public/shop/index.html',
      '${File(Platform.resolvedExecutable).parent.path}/backend/public/shop/index.html',
      '${File(Platform.resolvedExecutable).parent.path}/public/shop/index.html',
    ];
    for (final p in candidatePaths) {
      final f = File(p);
      if (f.existsSync()) {
        return Response.ok(
          f.readAsStringSync(),
          headers: {
            'Content-Type': 'text/html; charset=utf-8',
            'Content-Security-Policy': shopCsp,
          },
        );
      }
    }
    return Response.notFound('shop/index.html not found');
  }

  final securedPipeline = Pipeline().addMiddleware(jwtMiddleware());
  final lanOrStaffGuard = lanOrStaffAuthMiddleware();
  final paintHandler = securedPipeline.addHandler(
    PaintController().router.call,
  );

  // TEMP: Accounting Office Review Note (remove after review)
  const acctReviewToken = 'acct_sbk_9f4e2a7c8b1d';
  final acctNotesFile = File('$writableDir/acct_notes_$acctReviewToken.json');

  List<Map<String, dynamic>> readAcctNotes() {
    if (!acctNotesFile.existsSync()) return [];
    try {
      final raw = acctNotesFile.readAsStringSync();
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return [];
  }

  Future<Response> handleGetAcctNotes(Request req) async {
    return Response.ok(
      jsonEncode({'notes': readAcctNotes()}),
      headers: {
        'Content-Type': 'application/json; charset=utf-8',
        'Cache-Control': 'no-store',
      },
    );
  }

  Future<Response> handlePostAcctNotes(Request req) async {
    try {
      final raw = await req.readAsString();
      if (raw.length > 16384) {
        return Response(413, body: jsonEncode({'error': 'ข้อความยาวเกินกำหนด'}));
      }
      final body = jsonDecode(raw);
      if (body is! Map) {
        return Response(400, body: jsonEncode({'error': 'รูปแบบข้อมูลไม่ถูกต้อง'}));
      }
      String clean(String key) => (body[key]?.toString() ?? '').trim();
      final author = clean('author').isEmpty ? 'สำนักงานบัญชี' : clean('author');
      final note = clean('note');
      final answers = <String, String>{};
      for (final k in ['q1', 'q2', 'q3', 'q4', 'q5']) {
        final v = clean(k);
        if (v.isNotEmpty) answers[k] = v;
      }
      if (note.isEmpty && answers.isEmpty) {
        return Response(400, body: jsonEncode({'error': 'กรุณากรอกคำตอบหรือโน้ตก่อนบันทึก'}));
      }
      final entry = {
        'id': DateTime.now().millisecondsSinceEpoch.toString(),
        'author': author,
        'answers': answers,
        'note': note,
        'createdAt': DateTime.now().toIso8601String(),
      };
      final notes = readAcctNotes()..insert(0, entry);
      acctNotesFile.writeAsStringSync(jsonEncode(notes));
      return Response.ok(
        jsonEncode({'ok': true, 'notes': notes}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (_) {
      return Response(400, body: jsonEncode({'error': 'บันทึกไม่สำเร็จ'}));
    }
  }

  // Main Router
  final router = Router()
    ..get('/acct-note/$acctReviewToken', handleGetAcctNotes)
    ..post('/acct-note/$acctReviewToken', handlePostAcctNotes)
    ..mount(
      '/api/v1',
      Pipeline()
          .addMiddleware(DbConfig.requestScope())
          .addHandler(ApiRouter().router.call),
    )
    ..mount('/paint', paintHandler)
    ..mount('/shop/', (Request req) async {
      if (hasUnsafePathSegment(req.url)) {
        return Response.notFound('Not Found');
      }
      final res = await shopStaticHandler(req);
      final ct = (res.headers['content-type'] ?? '').toLowerCase();
      if (ct.contains('text/html')) {
        return res.change(headers: {'Content-Security-Policy': shopCsp});
      }
      return res;
    })
    ..mount('/public/', (Request req) {
      if (hasUnsafePathSegment(req.url)) {
        return Response.notFound('Not Found');
      }
      final pathLower = req.url.path.toLowerCase();
      if (pathLower.startsWith('invoices/')) {
        return lanOrStaffGuard(staticHandler)(req);
      }
      if (pathLower.startsWith('bills/') || pathLower.startsWith('products/')) {
        return writableStaticHandler(req);
      }
      return staticHandler(req);
    })
    ..get('/gps.html', serveGpsHtml)
    ..get('/gps', serveGpsHtml)
    ..get('/shop.html', serveShopHtml)
    ..get('/shop', serveShopHtml)
    ..get(
      '/health',
      (Request req) => Response.ok(
        '{"status": "ok"}',
        headers: {'Content-Type': 'application/json'},
      ),
    )
    ..get('/', (Request req) => Response.ok('S-Link POS Backend API v1.0'));

  // Apply middleware pipeline
  final handler = Pipeline()
      .addMiddleware(logRequests())
      .addMiddleware(corsMiddleware())
      .addHandler(optionsHandler(router.call));

  // Periodic 7-day auto-purge of legacy Firestore collections (PrintBridgeService closed)
  FirestoreCleanupService().start();

  // Start Server (Dual-stack IPv4 & IPv6 for Cloudflare Tunnel compatibility)
  final server = await HttpServer.bind(
    InternetAddress.anyIPv6,
    port,
    v6Only: false,
  );
  shelf_io.serveRequests(server, handler);

  stdout.writeln('====================================');
  stdout.writeln('  S-Link POS Backend API');
  stdout.writeln('  Listening on port ${server.port}');
  stdout.writeln('====================================');
}
