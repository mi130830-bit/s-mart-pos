part of 'purchase_order_history_tab.dart';

extension _PurchaseOrderHistorySlip on _PurchaseOrderHistoryTabState {
  void _showSlipViewerDialog(BuildContext context, String slipUrl, String docNo) {
    showDialog(
      context: context,
      builder: (ctx) {
        final resolved = SlipStorageService.resolveSlipUrl(slipUrl);
        Widget imageWidget;
        if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
          imageWidget = Image.network(
            resolved,
            fit: BoxFit.contain,
            loadingBuilder: (_, child, progress) => progress == null
                ? child
                : const Center(child: CircularProgressIndicator()),
            errorBuilder: (_, __, ___) => const Center(
              child: Text('ไม่สามารถโหลดภาพจากเซิร์ฟเวอร์ได้'),
            ),
          );
        } else {
          final file = File(resolved);
          if (file.existsSync()) {
            imageWidget = Image.file(file, fit: BoxFit.contain);
          } else {
            imageWidget = const Center(child: Text('ไม่พบไฟล์สลิปในเครื่อง'));
          }
        }

        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Container(
            width: 550,
            height: 650,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.receipt_long, color: Colors.teal),
                        const SizedBox(width: 8),
                        Text('หลักฐานสลิปโอนเงิน ($docNo)',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const Divider(),
                Expanded(
                  child: Center(
                    child: InteractiveViewer(
                      minScale: 0.8,
                      maxScale: 4.0,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: imageWidget,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    CustomButton(
                      label: 'ปิดหน้าต่าง',
                      type: ButtonType.secondary,
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showAttachSlipQuickDialog(
      BuildContext context,
      PurchaseOrderHistoryController controller,
      Map<String, dynamic> order) async {
    final docNo = order['documentNo']?.toString() ?? '#${order['id']}';
    Uint8List? pickedBytes;
    String? pickedName;

    final result = await showDialog<Uint8List>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            title: Row(
              children: [
                const Icon(Icons.attach_file, color: Colors.teal),
                const SizedBox(width: 8),
                Text('แนบสลิปย้อนหลัง ($docNo)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('บิลนี้บันทึกจ่ายเงินแล้ว แต่ยังไม่มีสลิปหลักฐานแนบไว้:', style: TextStyle(fontSize: 13)),
                  const SizedBox(height: 12),
                  if (pickedBytes != null) ...[
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.teal.shade300),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: Image.memory(pickedBytes!, width: 60, height: 60, fit: BoxFit.cover),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('✅ สลิปพร้อมอัปโหลด', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.teal)),
                                Text(pickedName ?? 'slip.jpg', style: TextStyle(fontSize: 11, color: Colors.grey.shade700), overflow: TextOverflow.ellipsis),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red, size: 18),
                            onPressed: () => setDialogState(() {
                              pickedBytes = null;
                              pickedName = null;
                            }),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.paste, size: 16, color: Colors.teal),
                            label: const Text('วางรูป [Ctrl+V]', style: TextStyle(fontSize: 12)),
                            onPressed: () async {
                              final bytes = await Pasteboard.image;
                              if (bytes != null && bytes.isNotEmpty) {
                                setDialogState(() {
                                  pickedBytes = bytes;
                                  pickedName = 'clipboard_slip_${DateTime.now().millisecondsSinceEpoch}.jpg';
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.file_upload_outlined, size: 16),
                            label: const Text('เลือกไฟล์สลิป', style: TextStyle(fontSize: 12)),
                            onPressed: () async {
                              final picked = await FilePicker.platform.pickFiles(
                                type: FileType.custom,
                                allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
                              );
                              if (picked != null && picked.files.isNotEmpty) {
                                final path = picked.files.first.path;
                                if (path != null) {
                                  final bytes = await File(path).readAsBytes();
                                  setDialogState(() {
                                    pickedBytes = bytes;
                                    pickedName = picked.files.first.name;
                                  });
                                }
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              CustomButton(
                label: 'ยกเลิก',
                type: ButtonType.secondary,
                onPressed: () => Navigator.pop(ctx, null),
              ),
              CustomButton(
                label: 'อัปโหลดสลิป',
                backgroundColor: Colors.teal,
                foregroundColor: Colors.white,
                onPressed: pickedBytes != null ? () => Navigator.pop(ctx, pickedBytes) : null,
              ),
            ],
          );
        },
      ),
    );

    if (result != null) {
      final savedUrl = await SlipStorageService().processAndStoreSlip(result, docNo);
      await controller.updateSlip(order, savedUrl);
      if (context.mounted) {
        AlertService.show(context: context, message: '✅ อัปโหลดและแนบสลิปเรียบร้อย', type: 'success');
      }
    }
  }
}
