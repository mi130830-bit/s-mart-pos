import 'dart:math' as math;

/// POS-parity product search, barcode normalization, and fuzzy ranking service.
class ProductSearchService {
  static const Map<String, String> _thaiToEng = {
    'ๅ': '1',
    '/': '2',
    '-': '3',
    'ภ': '4',
    'ถ': '5',
    'ุ': '6',
    'ึ': '7',
    'ค': '8',
    'ต': '9',
    'จ': '0',
    'ข': '-',
    'ช': '=',
    'ๆ': 'q',
    'ไ': 'w',
    'ำ': 'e',
    'พ': 'r',
    'ะ': 't',
    'ั': 'y',
    'ี': 'u',
    'ร': 'i',
    'น': 'o',
    'ย': 'p',
    'บ': '[',
    'ล': ']',
    'ฃ': '\\',
    'ฟ': 'a',
    'ห': 's',
    'ก': 'd',
    'ด': 'f',
    'เ': 'g',
    '้': 'h',
    '่': 'j',
    'า': 'k',
    'ส': 'l',
    'ว': ';',
    'ง': '\'',
    'ผ': 'z',
    'ป': 'x',
    'แ': 'c',
    'อ': 'v',
    'ิ': 'b',
    'ื': 'n',
    'ท': 'm',
    'ม': ',',
    'ใ': '.',
    'ฝ': '/',
    '+': '!',
    '๑': '@',
    '๒': '#',
    '๓': '\$',
    '๔': '%',
    'ู': '^',
    '฿': '&',
    '๕': '*',
    '๖': '(',
    '๗': ')',
    '๘': '_',
    '๙': '+',
    '๐': 'Q',
    '"': 'W',
    'ฎ': 'E',
    'ฑ': 'R',
    'ธ': 'T',
    'ํ': 'Y',
    '๊': 'U',
    'ณ': 'I',
    'ฯ': 'O',
    'ญ': 'P',
    'ฐ': '{',
    ',': '}',
    'ฅ': '|',
    'ฤ': 'A',
    'ฆ': 'S',
    'ฏ': 'D',
    'โ': 'F',
    'ฌ': 'G',
    '็': 'H',
    '๋': 'J',
    'ษ': 'K',
    'ศ': 'L',
    'ซ': ':',
    '.': '"',
    '(': 'Z',
    ')': 'X',
    'ฉ': 'C',
    'ฮ': 'V',
    'ฺ': 'B',
    '์': 'N',
    '?': 'M',
    'ฒ': '<',
    'ฬ': '>',
    'ฦ': '?',
  };

  static final RegExp _thaiRegex = RegExp(r'[\u0E00-\u0E7F]');
  static final RegExp _barcodeCandidateRegex = RegExp(r'^[0-9]{3,}$');

  /// Converts a Kedmanee Thai-layout scanner string (e.g. 'จจจจๅ') into ASCII
  /// only when the resulting string looks like a pure barcode token.
  static String? fixThaiBarcodeIfNumeric(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty || !_thaiRegex.hasMatch(trimmed)) return null;

    final buffer = StringBuffer();
    for (int i = 0; i < trimmed.length; i++) {
      final ch = trimmed[i];
      buffer.write(_thaiToEng[ch] ?? ch);
    }
    final converted = buffer.toString().trim();
    if (_thaiRegex.hasMatch(converted)) return null;
    if (_barcodeCandidateRegex.hasMatch(converted)) {
      return converted;
    }
    return null;
  }

  /// Sørensen-Dice coefficient over character bigrams (matches `string_similarity`).
  static double diceSimilarity(String first, String second) {
    final a = first.replaceAll(RegExp(r'\s+'), '').toLowerCase();
    final b = second.replaceAll(RegExp(r'\s+'), '').toLowerCase();

    if (a.isEmpty && b.isEmpty) return 1.0;
    if (a.isEmpty || b.isEmpty) return 0.0;
    if (a == b) return 1.0;
    if (a.length == 1 && b.length == 1) return 0.0;
    if (a.length < 2 || b.length < 2) return 0.0;

    final firstBigrams = <String, int>{};
    for (int i = 0; i < a.length - 1; i++) {
      final bigram = a.substring(i, i + 2);
      firstBigrams[bigram] = (firstBigrams[bigram] ?? 0) + 1;
    }

    int intersectionSize = 0;
    for (int i = 0; i < b.length - 1; i++) {
      final bigram = b.substring(i, i + 2);
      final count = firstBigrams[bigram] ?? 0;
      if (count > 0) {
        firstBigrams[bigram] = count - 1;
        intersectionSize++;
      }
    }

    return (2.0 * intersectionSize) / (a.length + b.length - 2);
  }

  /// Ranks and filters active products with POS Desktop parity plus
  /// secondary/legacy `product_barcode` lookup and multi-word matching.
  static List<Map<String, dynamic>> searchAndRank({
    required List<Map<String, dynamic>> products,
    required Map<int, List<Map<String, dynamic>>> extraBarcodesByProductId,
    required String rawQuery,
    int limit = 50,
  }) {
    final trimmedQuery = rawQuery.trim();
    if (trimmedQuery.isEmpty) return const [];

    final term = trimmedQuery.toLowerCase();
    final fixedBarcode = fixThaiBarcodeIfNumeric(trimmedQuery)?.toLowerCase();
    final tokens = term
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList();

    final scored = <Map<String, dynamic>>[];

    for (final row in products) {
      final int id = int.tryParse(row['id']?.toString() ?? '0') ?? 0;
      final String name = (row['name'] ?? '').toString();
      final String nameLower = name.toLowerCase();
      final String barcode = (row['barcode'] ?? '').toString().trim();
      final String barcodeLower = barcode.toLowerCase();
      final String aliasLower = (row['alias'] ?? '').toString().toLowerCase();
      final double stock =
          double.tryParse(row['stockQuantity']?.toString() ?? '0') ?? 0.0;

      final List<Map<String, dynamic>> extras =
          extraBarcodesByProductId[id] ?? const [];

      String? matchedExtraBarcode;
      bool exactExtra = false;
      bool prefixExtra = false;
      bool containsExtra = false;

      for (final eb in extras) {
        final rawEbCode = (eb['barcode'] ?? '').toString().trim();
        final ebLower = rawEbCode.toLowerCase();
        if (ebLower.isEmpty) continue;

        if (ebLower == term || (fixedBarcode != null && ebLower == fixedBarcode)) {
          exactExtra = true;
          matchedExtraBarcode ??= rawEbCode;
        } else if (ebLower.startsWith(term) ||
            (fixedBarcode != null && ebLower.startsWith(fixedBarcode))) {
          prefixExtra = true;
        } else if (ebLower.contains(term) ||
            (fixedBarcode != null && ebLower.contains(fixedBarcode))) {
          containsExtra = true;
        }
      }

      final bool exactPrimary = barcodeLower.isNotEmpty &&
          (barcodeLower == term ||
              (fixedBarcode != null && barcodeLower == fixedBarcode));
      final bool prefixPrimary = !exactPrimary &&
          barcodeLower.isNotEmpty &&
          (barcodeLower.startsWith(term) ||
              (fixedBarcode != null && barcodeLower.startsWith(fixedBarcode)));
      final bool containsPrimary = barcodeLower.contains(term) ||
          (fixedBarcode != null && barcodeLower.contains(fixedBarcode));

      final bool directMatch = nameLower.contains(term) ||
          aliasLower.contains(term) ||
          containsPrimary ||
          exactExtra ||
          prefixExtra ||
          containsExtra;

      if (directMatch) {
        double baseScore = 1.0;

        if (exactPrimary || exactExtra) {
          baseScore += 100.0;
        } else if (prefixPrimary || prefixExtra) {
          baseScore += 5.0;
        }

        if (nameLower == term) {
          baseScore += 50.0;
        } else if (nameLower.startsWith(term)) {
          baseScore += 1.0;
        }

        if (stock > 0) {
          baseScore += 0.5;
        }

        if (term.contains('ทินเนอร์') &&
            !term.contains('ยูริ') &&
            !term.contains('ยูรี') &&
            !term.contains('44') &&
            !term.contains('1199') &&
            !term.contains('5588')) {
          final isSpecialty = nameLower.contains('ยูริ') ||
              nameLower.contains('ยูรี') ||
              nameLower.contains('m-44') ||
              nameLower.contains('1199') ||
              nameLower.contains('u404') ||
              nameLower.contains('5588');
          if (isSpecialty) {
            baseScore -= 0.6;
          }
        }

        scored.add({
          'row': row,
          'extras': extras,
          'matchedBarcode': matchedExtraBarcode,
          'score': baseScore,
          'stock': stock,
          'nameLength': name.length,
          'nameLower': nameLower,
        });
        continue;
      }

      // Multi-word AND match (e.g. "สกรู 50", "ตาข่าย 17")
      if (tokens.length > 1) {
        final searchable = <String>[
          nameLower,
          aliasLower,
          barcodeLower,
          ...extras.map((e) => (e['barcode'] ?? '').toString().toLowerCase()),
        ].join(' ');
        if (tokens.every((t) => searchable.contains(t))) {
          double tokenScore = 0.95;
          if (nameLower.startsWith(tokens.first)) tokenScore += 0.05;
          if (stock > 0) tokenScore += 0.05;
          scored.add({
            'row': row,
            'extras': extras,
            'matchedBarcode': null,
            'score': tokenScore,
            'stock': stock,
            'nameLength': name.length,
            'nameLower': nameLower,
          });
          continue;
        }
      }

      // Fuzzy similarity fallback (matches POS Desktop > 0.3 threshold for text queries).
      // Skip fuzzy bigram guessing on 5+ digit numeric barcode scans so deleted/unknown
      // barcodes cleanly return "not found" instead of unrelated products sharing digits.
      if (RegExp(r'^\d{5,}$').hasMatch(term)) {
        continue;
      }

      final double scoreName = diceSimilarity(nameLower, term);
      final double scoreBarcode =
          barcodeLower.isNotEmpty ? diceSimilarity(barcodeLower, term) : 0.0;
      final double scoreAlias =
          aliasLower.isNotEmpty ? diceSimilarity(aliasLower, term) : 0.0;

      double maxScore = math.max(scoreName, math.max(scoreBarcode, scoreAlias));
      for (final eb in extras) {
        final ebLower = (eb['barcode'] ?? '').toString().trim().toLowerCase();
        if (ebLower.isNotEmpty) {
          maxScore = math.max(maxScore, diceSimilarity(ebLower, term));
        }
      }

      if (maxScore > 0.3) {
        if (stock > 0) maxScore += 0.1;
        scored.add({
          'row': row,
          'extras': extras,
          'matchedBarcode': null,
          'score': maxScore,
          'stock': stock,
          'nameLength': name.length,
          'nameLower': nameLower,
        });
      }
    }

    scored.sort((a, b) {
      final scoreCmp = (b['score'] as double).compareTo(a['score'] as double);
      if (scoreCmp != 0) return scoreCmp;
      final aHasStock = (a['stock'] as double) > 0 ? 1 : 0;
      final bHasStock = (b['stock'] as double) > 0 ? 1 : 0;
      if (bHasStock != aHasStock) return bHasStock.compareTo(aHasStock);
      final lenCmp = (a['nameLength'] as int).compareTo(b['nameLength'] as int);
      if (lenCmp != 0) return lenCmp;
      return (a['nameLower'] as String).compareTo(b['nameLower'] as String);
    });

    return scored.take(limit).toList();
  }
}
