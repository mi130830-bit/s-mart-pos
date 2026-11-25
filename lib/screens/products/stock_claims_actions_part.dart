part of 'stock_write_off_claims_screen.dart';

extension _StockClaimsActions on _StockWriteOffClaimsScreenState {
  Future<void> _loadHistory() async {
    _applyState(() => _isLoadingHistory = true);
    try {
      final rows = await _stockRepo.getSpecialStockHistory(
        typeFilter: _historyTypeFilter,
        search: _historySearchCtrl.text.trim(),
        onlyWithExpense: _onlyWithExpenseFilter,
        limit: 200,
      );
      if (mounted) {
        _applyState(() => _historyRows = rows);
      }
    } catch (e) {
      debugPrint('Error loading special stock history: $e');
    }
    if (mounted) _applyState(() => _isLoadingHistory = false);
  }

  Future<void> _loadSuppliers() async {
    try {
      final list = await _supplierRepo.getAllSuppliers();
      if (mounted) _applyState(() => _suppliers = list);
    } catch (_) {}
  }

  Future<void> _loadClaims() async {
    _applyState(() => _isLoadingClaims = true);
    try {
      final rows = await _stockRepo.getStockClaims(
        status: _selectedStatusFilter == 'ALL' ? null : _selectedStatusFilter,
        search: _boardSearchCtrl.text.trim().isEmpty
            ? null
            : _boardSearchCtrl.text.trim(),
      );
      if (mounted) {
        _applyState(() {
          _claims = rows.map((r) => StockClaim.fromMap(r)).toList();
        });
      }
    } catch (e) {
      debugPrint('Error loading claims: $e');
    }
    if (mounted) _applyState(() => _isLoadingClaims = false);
  }

  // --- Handlers ---
  Future<void> _selectProduct() async {
    final product = await showDialog<Product>(
      context: context,
      builder: (_) => ProductSelectionDialog(repo: _productRepo),
    );
    if (product != null) {
      _applyState(() {
        _selectedProduct = product;
        _qtyCtrl.text = '1';
      });
    }
  }

  Future<void> _pickImageFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );
      if (result != null && result.files.isNotEmpty) {
        final path = result.files.first.path;
        if (path != null) {
          final bytes = await File(path).readAsBytes();
          _applyState(() {
            _attachedImageBytes = bytes;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'ไม่สามารถเลือกรูปได้: $e',
          type: 'error',
        );
      }
    }
  }

  Future<void> _pasteImageFromClipboard() async {
    final res = await SlipAttachmentHelper.pasteFromClipboard(context);
    if (res != null && mounted) {
      _applyState(() {
        _attachedImageBytes = res.bytes;
      });
      SystemSound.play(SystemSoundType.click);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('📋 แปะรูปจากคลิปบอร์ดสำเร็จ!'),
          duration: Duration(seconds: 2),
          backgroundColor: Colors.teal,
        ),
      );
    }
  }

  Future<void> _submitForm() async {
    if (_isSubmitting) return;

    if (_selectedProduct == null) {
      AlertService.show(
        context: context,
        message: 'กรุณาเลือกสินค้าก่อนทำรายการ',
        type: 'warning',
      );
      return;
    }

    final double qty = double.tryParse(_qtyCtrl.text.trim()) ?? 0.0;
    if (qty <= 0) {
      AlertService.show(
        context: context,
        message: 'กรุณาระบุจำนวนสินค้าที่ถูกต้อง (มากกว่า 0)',
        type: 'warning',
      );
      return;
    }

    final rawReason = _reasonCtrl.text.trim();
    if (rawReason.isEmpty) {
      AlertService.show(
        context: context,
        message: 'กรุณาระบุเหตุผลหรือสาเหตุ',
        type: 'warning',
      );
      return;
    }

    String reason = rawReason;
    if (_hasExtraExpense) {
      final expAmt = double.tryParse(_expenseAmountCtrl.text.trim()) ?? 0.0;
      final expNote = _expenseNoteCtrl.text.trim();
      final amtPart = expAmt > 0 ? '฿${expAmt.toStringAsFixed(2)}' : 'มีค่าใช้จ่าย';
      final notePart = expNote.isNotEmpty ? ' - $expNote' : '';
      reason = '$rawReason [มีค่าใช้จ่าย: $amtPart$notePart]';
    } else if (_expenseNoteCtrl.text.trim().isNotEmpty) {
      reason = '$rawReason [หมายเหตุ: ${_expenseNoteCtrl.text.trim()}]';
    }

    final auth = ref.read(authProvider);
    final user = auth.currentUser;

    _applyState(() => _isSubmitting = true);

    try {
      String? uploadedUrl;
      // ถ้ามีรูปที่แนบมา ให้บันทึก/อัปโหลด
      if (_attachedImageBytes != null) {
        try {
          final tempDir = Directory.systemTemp;
          final tempFile = File(
              '${tempDir.path}/claim_${DateTime.now().millisecondsSinceEpoch}.jpg');
          await tempFile.writeAsBytes(_attachedImageBytes!);
          uploadedUrl = await ApiService()
              .uploadProductImage(_selectedProduct!.id, tempFile);
        } catch (_) {}
      }

      final result = await _stockRepo.recordSpecialStockOut(
        productId: _selectedProduct!.id,
        quantity: qty,
        typeCode: _selectedType.code,
        reason: reason,
        userId: user?.id,
        userName: user?.displayName ?? 'แคชเชียร์',
        serialNumber: _selectedType == SpecialStockType.claimPending
            ? _serialCtrl.text.trim()
            : null,
        supplierId: _selectedType == SpecialStockType.claimPending
            ? _selectedSupplier?.id
            : null,
        supplierName: _selectedType == SpecialStockType.claimPending
            ? _selectedSupplier?.name
            : null,
        imageUrl: uploadedUrl,
      );

      if (result['success'] == true) {
        final claimNo = result['claimNo']?.toString();
        final claimId = result['claimId'] as int?;

        if (mounted) {
          AlertService.show(
            context: context,
            message: 'บันทึกสำเร็จ: ${_selectedType.label} ($qty ${_selectedProduct!.unit})',
            type: 'success',
          );
        }

        // รีเฟรชกระดานเคลมและประวัติ
        _loadClaims();
        _loadHistory();

        // ถามพิมพ์สลิป/สติกเกอร์
        if (mounted) {
          _promptPrint(
            type: _selectedType,
            productName: _selectedProduct!.name,
            quantity: qty,
            unit: _selectedProduct!.unit,
            reason: reason,
            claimNo: claimNo,
            claimId: claimId,
            staffName: user?.displayName ?? 'แคชเชียร์',
          );
        }

        // ล้างฟอร์ม
        _applyState(() {
          _selectedProduct = null;
          _qtyCtrl.text = '1';
          _reasonCtrl.clear();
          _serialCtrl.clear();
          _hasExtraExpense = false;
          _expenseAmountCtrl.clear();
          _expenseNoteCtrl.clear();
          _selectedSupplier = null;
          _attachedImageBytes = null;
        });
      } else {
        if (mounted) {
          AlertService.show(
            context: context,
            message: result['error']?.toString() ?? 'บันทึกไม่สำเร็จ',
            type: 'error',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'เกิดข้อผิดพลาด: $e',
          type: 'error',
        );
      }
    } finally {
      if (mounted) _applyState(() => _isSubmitting = false);
    }
  }

  void _promptPrint({
    required SpecialStockType type,
    required String productName,
    required double quantity,
    required String unit,
    required String reason,
    String? claimNo,
    int? claimId,
    required String staffName,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.print_rounded, color: type.color),
            const SizedBox(width: 8),
            const Text('พิมพ์เอกสารหลักฐาน'),
          ],
        ),
        content: Text(
          claimNo != null
              ? 'ต้องการพิมพ์ใบรับเคลม / สติกเกอร์แปะตัวเครื่อง ($claimNo) เลยหรือไม่?'
              : 'ต้องการพิมพ์ใบตัดสต็อกพิเศษเก็บเป็นหลักฐานหรือไม่?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ไม่พิมพ์'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.print),
            label: const Text('พิมพ์สลิป (80mm)'),
            style: ElevatedButton.styleFrom(
              backgroundColor: type.color,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _executePrint(
                type: type,
                productName: productName,
                quantity: quantity,
                unit: unit,
                reason: reason,
                claimNo: claimNo,
                staffName: staffName,
              );
            },
          ),
          if (type == SpecialStockType.claimPending && claimNo != null)
            ElevatedButton.icon(
              icon: const Icon(Icons.description_outlined),
              label: const Text('พิมพ์ใบเคลม A4 (แนบกล่อง)'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.indigo.shade700,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                await _executePrint(
                  type: type,
                  productName: productName,
                  quantity: quantity,
                  unit: unit,
                  reason: reason,
                  claimNo: claimNo,
                  staffName: staffName,
                  useA4: true,
                );
              },
            ),
        ],
      ),
    );
  }

  Future<void> _executePrint({
    required SpecialStockType type,
    required String productName,
    required double quantity,
    required String unit,
    required String reason,
    String? claimNo,
    required String staffName,
    bool useA4 = false,
    StockClaim? claim,
  }) async {
    try {
      Uint8List bytes;
      final pageFormat = useA4 ? PdfPageFormat.a4 : PdfPageFormat.roll80;
      if (type == SpecialStockType.claimPending && claimNo != null) {
        final targetClaim = claim ??
            StockClaim(
              id: 0,
              claimNo: claimNo,
              productId: 0,
              productName: productName,
              quantity: quantity,
              unit: unit,
              serialNumber: _serialCtrl.text.trim(),
              supplierName: _selectedSupplier?.name,
              reason: reason,
              status: StockClaimStatus.pending,
              createdByName: staffName,
              createdAt: DateTime.now(),
            );
        bytes = useA4
            ? await ClaimSlipPdf.generateClaimA4(
                claim: targetClaim,
                cashierName: staffName,
              )
            : await ClaimSlipPdf.generateClaimSlip(
                claim: targetClaim,
                pageFormat: pageFormat,
                cashierName: staffName,
              );
      } else {
        bytes = await ClaimSlipPdf.generateWriteOffSlip(
          title: type.label,
          productName: productName,
          quantity: quantity,
          unit: unit,
          reason: reason,
          staffName: staffName,
          pageFormat: PdfPageFormat.roll80,
        );
      }

      await PrintCoreService.printDocument(
        bytes: bytes,
        docName: claimNo ?? 'WriteOffSlip',
        format: pageFormat,
      );
    } catch (e) {
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'พิมพ์เอกสารไม่สำเร็จ: $e',
          type: 'warning',
        );
      }
    }
  }

  // --- Board Actions ---
  Future<void> _updateClaimStatus(StockClaim claim, String newStatus) async {
    final ok = await _stockRepo.updateClaimStatus(
      claimId: claim.id,
      status: newStatus,
    );
    if (ok) {
      _loadClaims();
      if (mounted) {
        AlertService.show(
          context: context,
          message: 'อัปเดตสถานะสำเร็จ: ${StockClaimStatus.fromCode(newStatus).label}',
          type: 'success',
        );
      }
    }
  }

  void _showResolveClaimDialog(StockClaim claim) {
    String resolution = 'RESOLVED_REPLACED';
    final noteCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          return AlertDialog(
            title: Row(
              children: [
                const Icon(Icons.fact_check_rounded, color: Colors.green),
                const SizedBox(width: 8),
                Text('ปิดงานเคลม: ${claim.claimNo}'),
              ],
            ),
            content: SizedBox(
              width: 480,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('สินค้า: ${claim.productName} (${claim.quantity.toStringAsFixed(0)} ${claim.unit})',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  const Text('เลือกผลการเคลม:',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  _buildResolutionOption(
                    title: '🟢 ได้ของใหม่มาเปลี่ยน (รับสต็อกกลับเข้าคลังอัตโนมัติ)',
                    subtitle: 'ระบบจะบวกยอดสต็อกกลับเข้า shelf ให้ทันที',
                    value: 'RESOLVED_REPLACED',
                    groupValue: resolution,
                    activeColor: Colors.green,
                    onTap: () => setModalState(() => resolution = 'RESOLVED_REPLACED'),
                  ),
                  const SizedBox(height: 8),
                  _buildResolutionOption(
                    title: '🔵 ได้ใบลดหนี้ / คืนเป็นเงิน (สต็อกไม่ขยับ)',
                    subtitle: 'ซัพพลายเออร์คืนเงินหรือหักยอดหนี้ ไม่ได้รับสินค้ากลับ',
                    value: 'RESOLVED_REFUNDED',
                    groupValue: resolution,
                    activeColor: Colors.blue,
                    onTap: () => setModalState(() => resolution = 'RESOLVED_REFUNDED'),
                  ),
                  const SizedBox(height: 8),
                  _buildResolutionOption(
                    title: '🔴 เคลมไม่ได้ / โรงงานตีกลับ',
                    subtitle: 'สินค้าหมดประกัน หรือใช้งานผิดประเภท',
                    value: 'REJECTED',
                    groupValue: resolution,
                    activeColor: Colors.red,
                    onTap: () => setModalState(() => resolution = 'REJECTED'),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'บันทึกเพิ่มเติม (เลขใบลดหนี้, หมายเหตุ)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('ยกเลิก'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green.shade700,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final auth = ref.read(authProvider);
                  final user = auth.currentUser;

                  final res = await _stockRepo.resolveClaim(
                    claimId: claim.id,
                    resolutionType: resolution,
                    resolvedBy: user?.id,
                    resolvedByName: user?.displayName ?? 'แคชเชียร์',
                    resolvedNote: noteCtrl.text.trim(),
                  );

                  if (!mounted) return;
                  if (res['success'] == true) {
                    _loadClaims();
                    AlertService.show(
                      context: this.context,
                      message: 'ปิดงานเคลมสำเร็จเรียบร้อย',
                      type: 'success',
                    );
                  } else {
                    AlertService.show(
                      context: this.context,
                      message: res['error']?.toString() ?? 'ปิดงานเคลมไม่สำเร็จ',
                      type: 'error',
                    );
                  }
                },
                child: const Text('ยืนยันปิดเคสเคลม'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showCancelClaimDialog(StockClaim claim) {
    final reasonCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.cancel_outlined, color: Colors.red.shade700),
            const SizedBox(width: 8),
            Text('ยกเลิกใบเคลม: ${claim.claimNo}'),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'สินค้า: ${claim.productName} (${claim.quantity.toStringAsFixed(0)} ${claim.unit})',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'ระบบจะคืนสต็อกจำนวน +${claim.quantity.toStringAsFixed(0)} ${claim.unit} กลับเข้าคลัง และเปลี่ยนสถานะใบเคลมเป็น "ยกเลิก"',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'เหตุผลการยกเลิก (ถ้ามี)',
                  hintText: 'เช่น บันทึกผิดช่อง (จะลงเบิกใช้เอง)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('ปิด'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.undo_rounded, size: 16),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              final auth = ref.read(authProvider);
              final user = auth.currentUser;
              final res = await _stockRepo.cancelClaim(
                claimId: claim.id,
                cancelledBy: user?.id,
                cancelledByName: user?.displayName ?? 'แคชเชียร์',
                cancelReason: reasonCtrl.text.trim(),
              );
              if (!mounted) return;
              if (res['success'] == true) {
                _loadClaims();
                _loadHistory();
                AlertService.show(
                  context: context,
                  message:
                      'ยกเลิกใบเคลม ${claim.claimNo} และคืนสต็อกเรียบร้อย',
                  type: 'success',
                );
              } else {
                AlertService.show(
                  context: context,
                  message: res['error']?.toString() ?? 'ยกเลิกใบเคลมไม่สำเร็จ',
                  type: 'error',
                );
              }
            },
            label: const Text('ยืนยันยกเลิกและคืนสต็อก'),
          ),
        ],
      ),
    );
  }

  Widget _buildResolutionOption({
    required String title,
    required String subtitle,
    required String value,
    required String groupValue,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    final isSelected = value == groupValue;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? activeColor.withValues(alpha: 0.08) : Colors.white,
          border: Border.all(
            color: isSelected ? activeColor : Colors.grey.shade300,
            width: isSelected ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Icon(
              isSelected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: isSelected ? activeColor : Colors.grey,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: isSelected ? activeColor : Colors.grey.shade600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- Keyboard Shortcuts ---
}
