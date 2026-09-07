import 'dart:convert';
import 'dart:typed_data';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:http/http.dart' as http;

class PaintController {
  static const String _aiServiceUrl = 'http://192.168.1.204:8000';

  Router get router {
    final router = Router();
    router.post('/analyze', _analyzePaint);
    router.get('/status/<draftId>', _getDraftStatus);
    router.post('/invoice/analyze', _analyzeInvoice);
    router.get('/invoice/status/<draftId>', _getInvoiceStatus);
    return router;
  }

  /// Forward status check to LXC 104 AI Service
  Future<Response> _getDraftStatus(Request request, String draftId) async {
    try {
      final uri = Uri.parse('$_aiServiceUrl/api/v1/paint/status/$draftId');
      final res = await http.get(uri).timeout(const Duration(seconds: 5));
      return Response(
        res.statusCode,
        body: res.body,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to fetch draft status: $e'}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
  }

  /// Handle paint mixer screen analysis (supports multipart and json)
  Future<Response> _analyzePaint(Request request) async {
    try {
      final contentType = request.headers['content-type'] ?? '';

      if (contentType.contains('multipart/form-data')) {
        // Forward raw multipart body directly to AI Service
        final bodyBytes = await request.read().fold<List<int>>([], (prev, element) => prev..addAll(element));
        final uri = Uri.parse('$_aiServiceUrl/api/v1/paint/analyze');
        
        final aiReq = http.Request('POST', uri);
        aiReq.headers['content-type'] = contentType;
        aiReq.bodyBytes = Uint8List.fromList(bodyBytes);

        final streamedRes = await aiReq.send().timeout(const Duration(seconds: 30));
        final res = await http.Response.fromStream(streamedRes);

        return Response(
          res.statusCode,
          body: res.body,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      } else if (contentType.contains('application/json')) {
        // Support JSON format
        final payloadStr = await request.readAsString();
        final Map<String, dynamic> body = jsonDecode(payloadStr);

        final staffName = body['staffName'] ?? body['staff_name'] ?? 'พนักงานหน้าร้าน';
        final photo1Base64 = body['photo1'] as String?;
        final photo2Base64 = body['photo2'] as String?;

        final uri = Uri.parse('$_aiServiceUrl/api/v1/paint/analyze');
        final multiReq = http.MultipartRequest('POST', uri);
        multiReq.fields['staff_name'] = staffName;

        if (photo1Base64 != null && photo1Base64.isNotEmpty) {
          final bytes1 = base64Decode(photo1Base64.replaceAll(RegExp(r'^data:image\/[a-zA-Z]+;base64,'), ''));
          multiReq.files.add(http.MultipartFile.fromBytes('photo1', bytes1, filename: 'photo1.jpg'));
        }
        if (photo2Base64 != null && photo2Base64.isNotEmpty) {
          final bytes2 = base64Decode(photo2Base64.replaceAll(RegExp(r'^data:image\/[a-zA-Z]+;base64,'), ''));
          multiReq.files.add(http.MultipartFile.fromBytes('photo2', bytes2, filename: 'photo2.jpg'));
        }

        final streamedRes = await multiReq.send().timeout(const Duration(seconds: 30));
        final res = await http.Response.fromStream(streamedRes);

        return Response(
          res.statusCode,
          body: res.body,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      } else {
        return Response(400,
          body: jsonEncode({'error': 'Unsupported content-type. Use multipart/form-data or application/json'}),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Paint analysis failed: $e'}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
  }

  /// Forward invoice draft status check to LXC 104 AI Service
  Future<Response> _getInvoiceStatus(Request request, String draftId) async {
    try {
      final uri = Uri.parse('$_aiServiceUrl/api/v1/invoice/status/$draftId');
      final res = await http.get(uri).timeout(const Duration(seconds: 5));
      return Response(
        res.statusCode,
        body: res.body,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Failed to fetch invoice draft status: $e'}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
  }

  /// Handle PO invoice photos analysis (supports multipart and json)
  Future<Response> _analyzeInvoice(Request request) async {
    try {
      final contentType = request.headers['content-type'] ?? '';

      if (contentType.contains('multipart/form-data')) {
        final bodyBytes = await request.read().fold<List<int>>([], (prev, element) => prev..addAll(element));
        final uri = Uri.parse('$_aiServiceUrl/api/v1/invoice/analyze');
        
        final aiReq = http.Request('POST', uri);
        aiReq.headers['content-type'] = contentType;
        aiReq.bodyBytes = Uint8List.fromList(bodyBytes);

        final streamedRes = await aiReq.send().timeout(const Duration(seconds: 60));
        final res = await http.Response.fromStream(streamedRes);

        return Response(
          res.statusCode,
          body: res.body,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      } else if (contentType.contains('application/json')) {
        final payloadStr = await request.readAsString();
        final Map<String, dynamic> body = jsonDecode(payloadStr);

        final staffName = body['staffName'] ?? body['staff_name'] ?? 'พนักงานหน้าร้าน';
        final photos = (body['photos'] as List?)?.cast<String>() ?? [];
        if (photos.isEmpty && body['photo'] != null) {
          photos.add(body['photo'] as String);
        }

        final uri = Uri.parse('$_aiServiceUrl/api/v1/invoice/analyze');
        final multiReq = http.MultipartRequest('POST', uri);
        multiReq.fields['staff_name'] = staffName;

        for (int i = 0; i < photos.length; i++) {
          final b64 = photos[i].replaceAll(RegExp(r'^data:image\/[a-zA-Z]+;base64,'), '');
          final bytes = base64Decode(b64);
          multiReq.files.add(http.MultipartFile.fromBytes('photos', bytes, filename: 'page_${i + 1}.jpg'));
        }

        final streamedRes = await multiReq.send().timeout(const Duration(seconds: 60));
        final res = await http.Response.fromStream(streamedRes);

        return Response(
          res.statusCode,
          body: res.body,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      } else {
        return Response(400,
          body: jsonEncode({'error': 'Unsupported content-type. Use multipart/form-data or application/json'}),
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
    } catch (e) {
      return Response.internalServerError(
        body: jsonEncode({'error': 'Invoice analysis failed: $e'}),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }
  }
}
