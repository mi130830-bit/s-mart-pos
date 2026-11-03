import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../repositories/product_repository.dart';
import '../../state/auth_provider.dart';

class DeletedProductsScreen extends ConsumerStatefulWidget {
  const DeletedProductsScreen(
      {super.key, this.loadProducts, this.restoreProduct});
  final Future<List<Map<String, dynamic>>> Function()? loadProducts;
  final Future<bool> Function(int)? restoreProduct;
  @override
  ConsumerState<DeletedProductsScreen> createState() =>
      _DeletedProductsScreenState();
}

class _DeletedProductsScreenState extends ConsumerState<DeletedProductsScreen> {
  final _repo = ProductRepository();
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  String? _error;
  bool _loading = true;
  int? _restoring;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted || !ref.read(authProvider).isAdmin) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await (widget.loadProducts?.call() ??
          _repo.loadDeletedProducts(includeOlder: true));
      if (mounted && ref.read(authProvider).isAdmin) {
        setState(() => _items = items);
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'โหลดสินค้าที่ลบไม่สำเร็จ: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _restore(Map<String, dynamic> item) async {
    if (_restoring != null || !ref.read(authProvider).isAdmin) return;
    final id = int.tryParse('${item['id']}');
    if (id == null) return;
    setState(() => _restoring = id);
    try {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                title: const Text('กู้คืนสินค้านี้?'),
                content: Text(
                    '${item['name']}\nรหัส $id | บาร์โค้ด ${item['barcode'] ?? '-'}\nสต็อกคงเหลือ ${item['stockQuantity'] ?? '-'}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('ยกเลิก')),
                  FilledButton.icon(
                      onPressed: () => Navigator.pop(context, true),
                      icon: const Icon(Icons.restore),
                      label: const Text('ยืนยันกู้คืน')),
                ],
              ));
      if (confirmed != true || !mounted || !ref.read(authProvider).isAdmin) {
        return;
      }
      setState(() => _saving = true);
      final ok = await (widget.restoreProduct?.call(id) ??
          _repo.restoreProduct(id,
              userId: ref.read(authProvider).currentUser?.id));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(ok
              ? 'กู้คืน ${item['name']} แล้ว'
              : 'กู้คืนไม่สำเร็จ รายการอาจถูกกู้คืนไปแล้ว กรุณาตรวจสอบอีกครั้ง')));
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('กู้คืนไม่สำเร็จ: $e')));
      }
    } finally {
      if (mounted) setState(() { _restoring = null; _saving = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    final admin = ref.watch(authProvider).isAdmin;
    final query = _search.text.trim().toLowerCase();
    final items = _items
        .where((i) => '${i['id']} ${i['name']} ${i['barcode'] ?? ''}'
            .toLowerCase()
            .contains(query))
        .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('สินค้าที่ลบ'), actions: [
        if (admin)
          IconButton(
              tooltip: 'โหลดใหม่',
              onPressed: _loading || _restoring != null ? null : _load,
              icon: const Icon(Icons.refresh)),
      ]),
      body: !admin
          ? const Center(child: Text('เฉพาะบัญชี Admin'))
          : Column(children: [
              Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                      controller: _search,
                      decoration: const InputDecoration(
                          labelText: 'ค้นหาชื่อ / รหัส / บาร์โค้ด',
                          prefixIcon: Icon(Icons.search),
                          border: OutlineInputBorder()),
                      onChanged: (_) => setState(() {}))),
              Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _error != null
                          ? Center(
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                  Text(_error!, textAlign: TextAlign.center),
                                  TextButton(
                                      onPressed: _load,
                                      child: const Text('ลองใหม่'))
                                ]))
                          : items.isEmpty
                              ? const Center(child: Text('ไม่พบสินค้าที่ลบ'))
                              : ListView.separated(
                                  itemCount: items.length,
                                  separatorBuilder: (_, index) =>
                                      const Divider(height: 1),
                                  itemBuilder: (context, index) {
                                    final item = items[index];
                                    final date = DateTime.tryParse(
                                        '${item['deletedAt']}');
                                    return ListTile(
                                      isThreeLine: true,
                                      title: Text('${item['name']}'),
                                      subtitle: Text(
                                          'รหัส ${item['id']} | บาร์โค้ด ${item['barcode'] ?? '-'}\n'
                                          'ราคา ${item['retailPrice'] ?? '-'} | สต็อก ${item['stockQuantity'] ?? '-'}\n'
                                          'ลบเมื่อ ${date == null ? 'ไม่ระบุ' : DateFormat('dd/MM/yyyy HH:mm').format(date)}\n'
                                          'เหตุผล: ${item['deleteReason'] ?? 'ไม่ระบุ'}'),
                                      trailing: IconButton(
                                          tooltip: 'กู้คืนสินค้า',
                                          onPressed: _restoring != null
                                              ? null
                                              : () => _restore(item),
                                      icon: _saving && _restoring?.toString() ==
                                                  '${item['id']}'
                                              ? const SizedBox(
                                                  width: 22,
                                                  height: 22,
                                                  child:
                                                      CircularProgressIndicator(
                                                          strokeWidth: 2))
                                              : const Icon(
                                                  Icons.restore_from_trash,
                                                  color: Colors.green)),
                                    );
                                  })),
            ]),
    );
  }
}
