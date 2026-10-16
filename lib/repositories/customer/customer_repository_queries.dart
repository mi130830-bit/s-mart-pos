part of '../customer_repository.dart';

extension CustomerRepositoryQueries on CustomerRepository {
  Future<List<MemberTier>> getAllTiers() async {
    if (!_dbService.isConnected()) await _dbService.connect();
    final results = await _dbService
        .query('SELECT * FROM member_tier ORDER BY minTotalSpending ASC');
    return results.map((r) => MemberTier.fromJson(r)).toList();
  }

  Future<List<Customer>> getAllCustomers() async {
    return getCustomersPaginated(1, 10000); // Redirect to paginated
  }

  Future<List<Customer>> getCustomersPaginated(int page, int pageSize,
      {String? searchTerm,
      bool onlyDebtors = false,
      bool onlyLineConnected = false}) async {
    if (!_dbService.isConnected()) {
      try {
        await _dbService.connect();
      } catch (e) {
        debugPrint('⚠️ Auto-connect failed in getCustomers: $e');
        return [];
      }
    }
    try {
      final offset = (page - 1) * pageSize;
      if (searchTerm != null && searchTerm.isNotEmpty) {
        final filtered = await _getFuzzyFilteredCustomers(searchTerm, onlyDebtors, onlyLineConnected);
        final end = (offset + pageSize > filtered.length) ? filtered.length : offset + pageSize;
        if (offset >= filtered.length) return [];
        return filtered.sublist(offset, end);
      }

      List<String> conditions = [];
      Map<String, dynamic> params = {};

      if (onlyDebtors) {
        conditions.add('currentDebt > 0.01');
      }

      if (onlyLineConnected) {
        conditions.add('(line_user_id IS NOT NULL AND line_user_id != "")');
      }

      String whereClause = conditions.isNotEmpty
          ? 'WHERE ${conditions.join(" AND ")} AND (isDeleted = 0 OR isDeleted IS NULL)'
          : 'WHERE (isDeleted = 0 OR isDeleted IS NULL)';

      params['limit'] = pageSize;
      params['offset'] = offset;

      final sql = '''
        SELECT c.*, t.name as tierName 
        FROM customer c
        LEFT JOIN member_tier t ON c.tierId = t.id
        $whereClause 
        ORDER BY c.currentDebt DESC, c.id DESC LIMIT :limit OFFSET :offset
      ''';

      final results = await _dbService.query(sql, params);

      if (results.length > 100) {
        return await compute(_parseCustomerList, results);
      } else {
        return _parseCustomerList(results);
      }
    } catch (e) {
      debugPrint('Error fetching customers paginated: $e');
      return [];
    }
  }

  Future<int> getCustomerCount(
      {String? searchTerm,
      bool onlyDebtors = false,
      bool onlyLineConnected = false}) async {
    if (!_dbService.isConnected()) {
      try {
        await _dbService.connect();
      } catch (e) {
        return 0;
      }
    }
    try {
      if (searchTerm != null && searchTerm.isNotEmpty) {
        final filtered = await _getFuzzyFilteredCustomers(searchTerm, onlyDebtors, onlyLineConnected);
        return filtered.length;
      }

      List<String> conditions = [];
      Map<String, dynamic> params = {};

      if (onlyDebtors) {
        conditions.add('currentDebt > 0.01');
      }

      if (onlyLineConnected) {
        conditions.add('(line_user_id IS NOT NULL AND line_user_id != "")');
      }

      String whereClause = conditions.isNotEmpty
          ? 'WHERE ${conditions.join(" AND ")} AND (isDeleted = 0 OR isDeleted IS NULL)'
          : 'WHERE (isDeleted = 0 OR isDeleted IS NULL)';

      final sql = 'SELECT COUNT(*) as c FROM customer $whereClause';
      final res = await _dbService.query(sql, params);
      if (res.isNotEmpty) {
        return int.tryParse(res.first['c'].toString()) ?? 0;
      }
      return 0;
    } catch (e) {
      debugPrint('Error counting customers: $e');
      return 0;
    }
  }

  Future<List<Customer>> _getAllActiveCustomers() async {
    if (_allCustomersCache != null && _cacheTime != null) {
      if (DateTime.now().difference(_cacheTime!).inMinutes < 10) {
        return _allCustomersCache!;
      }
    }
    
    final sql = '''
      SELECT c.*, t.name as tierName 
      FROM customer c
      LEFT JOIN member_tier t ON c.tierId = t.id
      WHERE (c.isDeleted = 0 OR c.isDeleted IS NULL)
      ORDER BY c.currentDebt DESC, c.id DESC
    ''';
    final results = await _dbService.query(sql, {});
    _allCustomersCache = await compute(_parseCustomerList, results);
    _cacheTime = DateTime.now();
    return _allCustomersCache!;
  }

  Future<List<Customer>> _getFuzzyFilteredCustomers(String searchTerm, bool onlyDebtors, bool onlyLineConnected) async {
    final all = await _getAllActiveCustomers();
    final term = searchTerm.toLowerCase();
    
    List<Map<String, dynamic>> scored = [];
    for (var c in all) {
      if (onlyDebtors && c.currentDebt <= 0.01) continue;
      if (onlyLineConnected && (c.lineUserId == null || c.lineUserId!.isEmpty)) continue;
      
      String phone = c.phone?.toLowerCase() ?? '';
      String code = c.memberCode.toLowerCase();
      String first = c.firstName.toLowerCase();
      String last = c.lastName?.toLowerCase() ?? '';
      
      if (phone.contains(term) || code.contains(term) || first.contains(term) || last.contains(term)) {
        scored.add({'customer': c, 'score': 1.0});
        continue;
      }
      
      double scorePhone = phone.similarityTo(term);
      double scoreCode = code.similarityTo(term);
      double scoreFirst = first.similarityTo(term);
      double scoreLast = last.isNotEmpty ? last.similarityTo(term) : 0.0;
      double scoreFullName = '$first $last'.trim().similarityTo(term);
      
      double maxScore = [scorePhone, scoreCode, scoreFirst, scoreLast, scoreFullName].reduce((a, b) => a > b ? a : b);
      
      if (maxScore > 0.3) {
        scored.add({'customer': c, 'score': maxScore});
      }
    }
    
    scored.sort((a, b) => (b['score'] as double).compareTo(a['score'] as double));
    return scored.map((e) => e['customer'] as Customer).toList();
  }

  Future<Customer?> getCustomerById(int id) async {
    if (!_dbService.isConnected()) {
      try {
        await _dbService.connect();
      } catch (e) {
        debugPrint('⚠️ Auto-connect failed in getCustomerById: $e');
        return null;
      }
    }
    try {
      final results = await _dbService.query('''
        SELECT c.*, t.name as tierName 
        FROM customer c
        LEFT JOIN member_tier t ON c.tierId = t.id
        WHERE c.id = :id
      ''', {'id': id});
      if (results.isEmpty) return null;
      return Customer.fromJson(results.first);
    } catch (e) {
      debugPrint('Error fetching customer by id: $e');
      return null;
    }
  }

  Future<Customer?> getCustomerByPhone(String rawPhone) async {
    if (!_dbService.isConnected()) {
      try {
        await _dbService.connect();
      } catch (e) {
        debugPrint('⚠️ Auto-connect failed in getCustomerByPhone: $e');
        return null;
      }
    }
    var clean = rawPhone.replaceAll(RegExp(r'[^0-9]'), '');
    if (clean.startsWith('66') && clean.length > 9) {
      clean = '0${clean.substring(2)}';
    }
    if (clean.isEmpty) return null;

    try {
      final results = await _dbService.query('''
        SELECT c.*, t.name as tierName 
        FROM customer c
        LEFT JOIN member_tier t ON c.tierId = t.id
        WHERE REPLACE(REPLACE(REPLACE(c.phone, '-', ''), ' ', ''), '+66', '0') = :cleanPhone
           OR c.phone LIKE :likePhone
        ORDER BY c.id DESC
        LIMIT 1
      ''', {
        'cleanPhone': clean,
        'likePhone': '%$clean%',
      });
      if (results.isEmpty) return null;
      return Customer.fromJson(results.first);
    } catch (e) {
      debugPrint('Error fetching customer by phone: $e');
      return null;
    }
  }

  Future<Customer?> getCustomerByBarcodeOrCode(String input) async {
    if (!_dbService.isConnected()) {
      try {
        await _dbService.connect();
      } catch (e) {
        return null;
      }
    }
    final raw = input.trim();
    if (raw.isEmpty) return null;

    String cleanCode = raw;
    bool hasExplicitIdPrefix = false;
    if (cleanCode.toUpperCase().startsWith('MEM-')) {
      cleanCode = cleanCode.substring(4).trim();
    } else if (cleanCode.toUpperCase().startsWith('MB-')) {
      cleanCode = cleanCode.substring(3).trim();
    } else if (cleanCode.toUpperCase().startsWith('MEMBER:')) {
      cleanCode = cleanCode.substring(7).trim();
    } else if (cleanCode.toUpperCase().startsWith('CUST:')) {
      cleanCode = cleanCode.substring(5).trim();
      hasExplicitIdPrefix = true;
    } else if (cleanCode.toUpperCase().startsWith('ID:')) {
      cleanCode = cleanCode.substring(3).trim();
      hasExplicitIdPrefix = true;
    }

    // 1. Try Phone match if looks like a Thai phone number (9-10 digits)
    final phoneClean = cleanCode.replaceAll(RegExp(r'[^0-9]'), '');
    if (phoneClean.length >= 9 && phoneClean.startsWith('0')) {
      final byPhone = await getCustomerByPhone(phoneClean);
      if (byPhone != null) return byPhone;
    }

    // 2. Try ID match ONLY if explicitly prefixed (e.g. CUST:17, ID:17) to prevent random barcodes from matching customer PK
    if (hasExplicitIdPrefix) {
      final parsedId = int.tryParse(cleanCode);
      if (parsedId != null && parsedId > 0) {
        final byId = await getCustomerById(parsedId);
        if (byId != null) return byId;
      }
    }

    // 3. Try memberCode, line_user_id or barcode field in customer table
    try {
      final results = await _dbService.query('''
        SELECT c.*, t.name as tierName 
        FROM customer c
        LEFT JOIN member_tier t ON c.tierId = t.id
        WHERE c.memberCode = :code 
           OR c.memberCode = :rawCode
           OR c.line_user_id = :rawCode
           OR c.phone = :rawCode
        LIMIT 1
      ''', {
        'code': cleanCode,
        'rawCode': raw,
      });
      if (results.isNotEmpty) {
        return Customer.fromJson(results.first);
      }
    } catch (_) {}

    return null;
  }

  Future<double> getCurrentDebt(int customerId) async {
    if (!_dbService.isConnected()) await _dbService.connect();
    try {
      final res = await _dbService.query(
        'SELECT currentDebt FROM customer WHERE id = :id',
        {'id': customerId},
      );
      if (res.isNotEmpty) {
        return double.tryParse(res.first['currentDebt'].toString()) ?? 0.0;
      }
      return 0.0;
    } catch (e) {
      debugPrint('Error fetching current debt: $e');
      return 0.0;
    }
  }
}

// Top-level function for compute
List<Customer> _parseCustomerList(List<Map<String, dynamic>> rows) {
  return rows.map((row) => Customer.fromJson(row)).toList();
}
