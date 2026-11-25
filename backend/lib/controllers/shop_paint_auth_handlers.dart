part of 'shop_controller.dart';

extension _ShopPaintAuthHandlers on ShopController {
  Future<Response> _lookupPaintProduct(Request req) async {
    final code = (req.url.queryParameters['code'] ?? '').trim();
    final size = (req.url.queryParameters['size'] ?? '1gl')
        .toLowerCase()
        .trim();

    if (code.isEmpty) {
      return Response.ok(
        jsonEncode({'status': 'success', 'found': false, 'product': null}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }

    try {
      final conn = await DbConfig().connection;

      final cleanCode = code.replaceAll(' ', '');
      final altCodeWithSpace = code.replaceAll('-', ' ');
      final altCodeNoHyphen = code.replaceAll('-', '');

      List<String> sizeKeywords = [];
      List<String> sizeExcludeKeywords = [];
      if (size.contains('0.25') ||
          size.contains('quarter') ||
          size.contains('1/4')) {
        sizeKeywords = ['1/4', '0.9', '0.85', '0.94', 'กระป๋อง'];
      } else if (size.contains('2.5') || size.contains('9')) {
        sizeKeywords = [
          '2.5',
          '9l',
          '9 l',
          '9ลิตร',
          '9 ลิตร',
          '2.5กล',
          '2.5 กล',
        ];
      } else {
        sizeKeywords = ['1กล', '1 กล', '3.5', '3.785', '1gl'];
        sizeExcludeKeywords = ['2.5', '9l', '9 l', '9ลิตร', '1/4', '0.9'];
      }

      final sql = """
        SELECT id, barcode, name, retailPrice, stockQuantity, unitId
        FROM product
        WHERE isActive = 1 
          AND retailPrice > 0
          AND (name LIKE '%เบเยอร์%' OR name LIKE '%beger%' OR name LIKE '%Beger%')
          AND (name LIKE '%2in1%' OR name LIKE '%2 in 1%' OR name LIKE '%ทูอินวัน%')
          AND (
            LOWER(name) LIKE :code1 
            OR LOWER(name) LIKE :code2 
            OR LOWER(name) LIKE :code3 
            OR barcode = :exactCode
          )
        ORDER BY 
          (LOWER(name) LIKE '%2in1%') DESC,
          (LOWER(name) LIKE '%คูล2in1%' OR LOWER(name) LIKE '%cool 2in1%') DESC,
          stockQuantity DESC,
          id DESC
        LIMIT 20
      """;

      final results = await conn.execute(sql, {
        'code1': '%${cleanCode.toLowerCase()}%',
        'code2': '%${altCodeWithSpace.toLowerCase()}%',
        'code3': '%${altCodeNoHyphen.toLowerCase()}%',
        'exactCode': code,
      });

      Map<String, dynamic>? matchedProduct;

      for (final row in results.rows) {
        final m = row.assoc();
        final nameLower = (m['name'] ?? '').toLowerCase();

        bool matchesSize = false;
        if (sizeKeywords.isNotEmpty) {
          for (final kw in sizeKeywords) {
            if (nameLower.contains(kw.toLowerCase())) {
              matchesSize = true;
              break;
            }
          }
        } else {
          matchesSize = true;
        }

        if (matchesSize && sizeExcludeKeywords.isNotEmpty) {
          for (final ex in sizeExcludeKeywords) {
            if (nameLower.contains(ex.toLowerCase())) {
              matchesSize = false;
              break;
            }
          }
        }

        if (matchesSize) {
          matchedProduct = {
            'id': int.parse(m['id']!),
            'barcode': m['barcode'] ?? '',
            'name': m['name'] ?? '',
            'price':
                double.tryParse(m['retailPrice']?.toString() ?? '0') ?? 0.0,
            'stock':
                double.tryParse(m['stockQuantity']?.toString() ?? '0') ?? 0.0,
          };
          break;
        }
      }

      if (matchedProduct != null && matchedProduct['price'] > 0) {
        return Response.ok(
          jsonEncode({
            'status': 'success',
            'found': true,
            'product': matchedProduct,
          }),
          headers: {'Content-Type': 'application/json; charset=utf-8'},
        );
      }

      return Response.ok(
        jsonEncode({'status': 'success', 'found': false, 'product': null}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      stderr.writeln('❌ Paint lookup error: $e');
      return Response.ok(
        jsonEncode({
          'status': 'error',
          'found': false,
          'message': 'Unable to lookup paint product',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  // GET /api/v1/shop/metal-sheet-options
  Future<Response> _getMetalSheetOptions(Request request) async {
    try {
      final conn = await DbConfig().connection;
      final results = await conn.execute(
        "SELECT id, barcode, name, retailPrice, stockQuantity "
        "FROM product "
        "WHERE barcode IN ('MS-760-AZ030', 'MS-760-AZ035', 'MS-760-COL035', 'MS-760-COL040', 'MS-OPT-PE5MM', 'MS-OPT-PU25MM') "
        "  AND isActive = 1 "
        "ORDER BY id ASC",
      );

      final Map<String, dynamic> options = {};
      for (final row in results.rows) {
        final m = row.assoc();
        final barcode = m['barcode'] ?? '';
        final price =
            double.tryParse(m['retailPrice']?.toString() ?? '0') ?? 0.0;
        options[barcode] = {
          'id': int.parse(m['id']!),
          'barcode': barcode,
          'name': m['name'],
          'price': price,
          'stock':
              double.tryParse(m['stockQuantity']?.toString() ?? '0') ?? 0.0,
        };
      }

      return Response.ok(
        jsonEncode({'status': 'success', 'data': options}),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      stderr.writeln('❌ Metal sheet options error: $e');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'Unable to load metal sheet options',
        }),
        headers: {'Content-Type': 'application/json; charset=utf-8'},
      );
    }
  }

  Future<Response> _phoneAction(Request request, String action) async {
    try {
      final body = jsonDecode(await request.readAsString());
      if (body is! Map<String, dynamic>) throw const FormatException();
      final value = request.context[lineIdentityContextKey];
      final identity = value is LineIdentity ? value : null;
      final service = MemberPhoneAuthService();
      final result = action == 'login'
          ? await service.login(body, identity)
          : action == 'register'
          ? await service.register(body, identity)
          : await service.changePin(body, identity);
      return Response.ok(
        jsonEncode(result),
        headers: {
          'content-type': 'application/json',
          'cache-control': 'no-store',
        },
      );
    } on MembershipException catch (error) {
      return Response(
        error.statusCode,
        body: jsonEncode({
          'status': 'error',
          'code': error.code,
          'message': error.message,
        }),
        headers: {'content-type': 'application/json'},
      );
    } on FormatException {
      return Response.badRequest(
        body: jsonEncode({
          'status': 'error',
          'message': 'Invalid request body',
        }),
        headers: {'content-type': 'application/json'},
      );
    } catch (error) {
      stderr.writeln('Member authentication failed: $error');
      return Response.internalServerError(
        body: jsonEncode({
          'status': 'error',
          'message': 'ไม่สามารถดำเนินการได้ กรุณาลองใหม่',
        }),
        headers: {'content-type': 'application/json'},
      );
    }
  }

  Future<Response> _phoneLogin(Request request) =>
      _phoneAction(request, 'login');
  Future<Response> _registerMember(Request request) =>
      _phoneAction(request, 'register');
  Future<Response> _changePin(Request request) =>
      _phoneAction(request, 'change');
  Future<Response> _logout(Request request) async {
    final token = bearerToken(request.headers['authorization']);
    if (token != null && token.startsWith('sm_')) {
      await MemberSessionService().revoke(token);
    }
    return Response.ok(
      '{"status":"success"}',
      headers: {'content-type': 'application/json'},
    );
  }
}
