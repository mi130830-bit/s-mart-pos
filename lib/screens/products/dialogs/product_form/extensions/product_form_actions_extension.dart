// ignore_for_file: invalid_use_of_protected_member, library_private_types_in_public_api, use_build_context_synchronously
part of '../product_form_dialog.dart';

extension ProductFormActionsExtension on _ProductFormDialogState {
  void _schedulePrimaryBarcodeDuplicateCheck(String rawBarcode) {
    _barcodeDuplicateCheckTimer?.cancel();
    final barcode = BarcodeUtils.fixThaiInput(rawBarcode).trim();
    if (barcode != rawBarcode) {
      _barcodeCtrl.value = TextEditingValue(
        text: barcode,
        selection: TextSelection.collapsed(offset: barcode.length),
      );
    }
    if (barcode != _lastDuplicatePrimaryBarcode) {
      _lastDuplicatePrimaryBarcode = null;
    }
    final request = ++_barcodeDuplicateCheckRequest;
    if (barcode.isEmpty) return;
    _barcodeDuplicateCheckTimer = Timer(const Duration(milliseconds: 350), () {
      unawaited(_checkPrimaryBarcodeDuplicate(barcode, request));
    });
  }

  void _checkPrimaryBarcodeDuplicateNow(String rawBarcode) {
    _barcodeDuplicateCheckTimer?.cancel();
    final barcode = BarcodeUtils.fixThaiInput(rawBarcode).trim();
    if (barcode != rawBarcode) {
      _barcodeCtrl.value = TextEditingValue(
        text: barcode,
        selection: TextSelection.collapsed(offset: barcode.length),
      );
    }
    if (barcode != _lastDuplicatePrimaryBarcode) {
      _lastDuplicatePrimaryBarcode = null;
    }
    if (barcode.isEmpty) return;
    unawaited(_checkPrimaryBarcodeDuplicate(
      barcode,
      ++_barcodeDuplicateCheckRequest,
    ));
  }

  Future<void> _checkPrimaryBarcodeDuplicate(
    String barcode,
    int request,
  ) async {
    var openedDialog = false;
    try {
      final conflict = await widget.repo.findBarcodeConflict(
        barcode,
        excludingProductId: widget.product?.id,
      );
      final currentBarcode =
          BarcodeUtils.fixThaiInput(_barcodeCtrl.text).trim();
      if (!mounted ||
          request != _barcodeDuplicateCheckRequest ||
          barcode != currentBarcode ||
          conflict == null ||
          _barcodeDuplicateDialogVisible ||
          _lastDuplicatePrimaryBarcode == barcode) {
        return;
      }

      _lastDuplicatePrimaryBarcode = barcode;
      _barcodeDuplicateDialogVisible = true;
      openedDialog = true;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('บาร์โค้ดซ้ำ'),
          content: Text(
            'บาร์โค้ด $barcode ถูกใช้กับสินค้า ${conflict['name'] ?? ''} แล้ว\n'
            'กรุณาใช้บาร์โค้ดอื่นก่อนบันทึก',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      );
    } catch (_) {
      // The existing save-time validation remains the final protection.
    } finally {
      if (openedDialog) {
        _barcodeDuplicateDialogVisible = false;
      }
    }
  }

  Future<bool> _warnIfBarcodeIsAlreadyUsed(String rawBarcode) async {
    final barcode = rawBarcode.trim();
    if (barcode.isEmpty) return false;
    try {
      final conflict = await widget.repo.findBarcodeConflict(
        barcode,
        excludingProductId: widget.product?.id,
      );
      if (conflict == null || !mounted) return false;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('บาร์โค้ดถูกใช้งานแล้ว'),
          content: Text(
            'บาร์โค้ด $barcode ถูกใช้กับสินค้า ${conflict['name'] ?? ''} แล้ว\nกรุณาตรวจสอบก่อนบันทึก',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ตกลง'),
            ),
          ],
        ),
      );
      return true;
    } catch (_) {
      // Save-time validation still protects this case when the lookup fails.
      return false;
    }
  }

  Future<String?> _validateBarcodesForSave(String primaryBarcode) async {
    final codes = <String>[];
    if (primaryBarcode.isNotEmpty) codes.add(primaryBarcode);
    codes.addAll(_extraBarcodes.map((item) => item.barcode.trim()));
    final seen = <String>{};
    for (final code in codes) {
      if (code.isEmpty || !seen.add(code)) {
        return 'มีบาร์โค้ดซ้ำในสินค้านี้: $code';
      }
      final conflict = await widget.repo.findBarcodeConflict(
        code,
        excludingProductId: widget.product?.id,
      );
      if (conflict != null) {
        return 'บาร์โค้ด $code ถูกใช้กับสินค้า ${conflict['name'] ?? ''} แล้ว';
      }
    }
    return null;
  }

  Future<void> _pickImage() async {
    final ImagePicker picker = ImagePicker();
    // Pick an image.
    final XFile? image = await picker.pickImage(source: ImageSource.gallery);
    if (image != null) {
      setState(() {
        _pickedImage = image;
      });
    }
  }

  Future<void> _loadComponents(int productId) async {
    final results = await Future.wait([
      _componentRepo.getComponentsByParentId(productId),
      _componentRepo.getParentsByChildId(productId),
    ]);
    if (mounted) {
      setState(() {
        _components = results[0];
        _parentLinks = results[1];
      });
    }
  }

  Future<void> _unlinkParentLink(ProductComponent link) async {
    final parentName = link.parentProductName ?? 'สินค้า #${link.parentProductId}';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ยืนยันยกเลิกการผูกสินค้า'),
        content: Text(
          'ต้องการยกเลิกการผูก "$parentName" (ID #${link.parentProductId})\n'
          'ออกจากสินค้านี้ใช่หรือไม่?\n\n'
          '(สต็อกของสินค้าหลักจะไม่ถูกเปลี่ยนแปลง)',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ยกเลิก'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ยกเลิกการผูก',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm != true) return;
    final ok = await _componentRepo.unlinkComponentById(link.id);
    if (!mounted) return;
    if (ok) {
      setState(() {
        _parentLinks.removeWhere((item) => item.id == link.id);
      });
      AlertService.show(
        context: context,
        message: 'ยกเลิกการผูก "$parentName" แล้ว',
        type: 'success',
      );
    } else {
      AlertService.show(
        context: context,
        message: 'ไม่พบรายการผูกหรือยกเลิกไม่สำเร็จ',
        type: 'error',
      );
    }
  }

  Future<void> _openLinkedProduct(int targetProductId) async {
    final target = await widget.repo.getProductById(targetProductId);
    if (!mounted) return;
    if (target == null) {
      AlertService.show(
        context: context,
        message: 'ไม่พบข้อมูลสินค้า #$targetProductId',
        type: 'warning',
      );
      return;
    }
    await showDialog<Product>(
      context: context,
      builder: (ctx) => ProductFormDialog(
        repo: widget.repo,
        product: target,
        disableStockInput: widget.disableStockInput,
      ),
    );
    if (mounted && widget.product != null) {
      await _loadComponents(widget.product!.id);
    }
  }

  Future<void> _loadTiers(int productId) async {
    final tiers = await _tierRepo.getTiersByProductId(productId);
    if (mounted) {
      setState(() {
        _priceTiers = tiers;
      });
    }
  }

  Future<void> _loadBarcodes(int productId) async {
    final barcodes = await widget.repo.getProductBarcodesByProductId(productId);
    if (mounted) {
      setState(() {
        _extraBarcodes = barcodes;
      });
    }
  }

  Future<void> _loadInitialData() async {
    final suppliers = await _supplierRepo.getAllSuppliers();
    final units = await _unitRepo.getAllUnits();
    final types = await _typeRepo.getAllProductTypes(); // Load types
    final shelves = await _shelfRepo.getAllShelves(); // Load shelves

    if (!mounted) return;
    setState(() {
      _suppliers = suppliers;
      _units = units;
      _productTypes = types;
      _shelves = shelves;

      // Init selected Type
      if (widget.product != null) {
        // Edit Mode: Use existing type
        _selectedTypeId = widget.product!.productType;

        // Ensure selected type exists in list
        if (!_productTypes.any((t) => t.id == _selectedTypeId)) {
          // Fallback logic for Edit Mode only
          if (_productTypes.isNotEmpty) {
            _selectedTypeId = _productTypes.first.id;
          } else {
            _selectedTypeId = 0;
          }
        }
      } else {
        // Create Mode: Start with empty selection
        _selectedTypeId = null;
      }

      // Update Type Name Controller
      if (_selectedTypeId != null) {
        final existingType =
            _productTypes.where((t) => t.id == _selectedTypeId).toList();
        if (existingType.isNotEmpty) {
          _typeNameCtrl.text = existingType.first.name;
        } else {
          _typeNameCtrl.clear();
        }
      }

      // Check Supplier ID
      final productSupplierId = widget.product?.supplierId;
      if (productSupplierId != null &&
          suppliers.any((s) => s.id == productSupplierId)) {
        _selectedSupplierId = productSupplierId;
      } else {
        _selectedSupplierId = null;
      }
      // UPDATE TEXT CONTROLLER
      if (_selectedSupplierId != null) {
        final found = _suppliers.firstWhere((s) => s.id == _selectedSupplierId);
        _supplierNameCtrl.text = found.name;
      } else {
        _supplierNameCtrl.clear();
      }

      // Validate unit selection and set controller text
      final productUnitId = widget.product?.unitId;
      // If we haven't selected one yet (first load), try to use the product's unit
      if (_selectedUnitId == null && productUnitId != null) {
        if (units.any((u) => u.id == productUnitId)) {
          _selectedUnitId = productUnitId;
        }
      }

      if (_selectedUnitId != null) {
        final existing = units.where((u) => u.id == _selectedUnitId).toList();
        if (existing.isNotEmpty) {
          _unitNameCtrl.text = existing.first.name;
        } else {
          _selectedUnitId = null; // Reset if invalid
          _unitNameCtrl.text = '';
        }
      } else {
        _selectedUnitId = null;
        _unitNameCtrl.text = '';
      }
      // ✅ Update Keys when data loaded
      _typeFieldKey = UniqueKey();
      _unitFieldKey = UniqueKey();
      _shelfFieldKey = UniqueKey();
    });
  }

  // ฟังก์ชันเพิ่มหน่วยนับใหม่
  Future<void> _addNewUnit() async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('เพิ่มหน่วยนับใหม่'),
        content: CustomTextField(
          controller: ctrl,
          label: 'ชื่อหน่วยนับ (เช่น ชิ้น, กล่อง)',
          autofocus: true,
        ),
        actions: [
          CustomButton(
            label: 'ยกเลิก',
            type: ButtonType.secondary,
            onPressed: () => Navigator.pop(ctx),
          ),
          CustomButton(
            label: 'บันทึก',
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty) {
      final newId = await _unitRepo.saveUnit(result);
      if (newId > 0) {
        await _loadInitialData(); // Reload list
        setState(() {
          _typeFieldKey =
              UniqueKey(); // Reset Key to force rebuild with new data
          _unitFieldKey = UniqueKey();
          _selectedUnitId = newId; // Auto select new unit
        });
      }
    }
  }

  // ฟังก์ชันเพิ่มประเภทสินค้าใหม่
  Future<void> _addNewProductType() async {
    final nameCtrl = TextEditingController();
    bool isWeighing = false;

    final result = await showDialog<ProductType>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: const Text('เพิ่มประเภทสินค้าใหม่'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CustomTextField(
                  controller: nameCtrl,
                  label: 'ชื่อประเภท (เช่น ผัก, เครื่องดื่ม)',
                  autofocus: true,
                ),
                CustomTextField(
                  controller: nameCtrl,
                  label: 'ชื่อประเภท (เช่น ผัก, เครื่องดื่ม)',
                  autofocus: true,
                ),
              ],
            ),
            actions: [
              CustomButton(
                label: 'ยกเลิก',
                type: ButtonType.secondary,
                onPressed: () => Navigator.pop(ctx),
              ),
              CustomButton(
                label: 'บันทึก',
                onPressed: () {
                  if (nameCtrl.text.isNotEmpty) {
                    Navigator.pop(
                        ctx,
                        ProductType(
                            id: 0,
                            name: nameCtrl.text.trim(),
                            isWeighing: isWeighing));
                  }
                },
              ),
            ],
          );
        },
      ),
    );

    if (result != null) {
      final newId = await _typeRepo.saveProductType(result);
      if (newId > 0) {
        await _loadInitialData(); // Reload list
        setState(() {
          _typeFieldKey = UniqueKey(); // Reset Key
          _unitFieldKey = UniqueKey();
          _shelfFieldKey = UniqueKey();
          _selectedTypeId = newId; // Auto select new type
        });
      }
    }
  }

  // ฟังก์ชันเพิ่มชั้นวางใหม่
  Future<void> _addNewShelf() async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('เพิ่มชั้นวางใหม่'),
        content: CustomTextField(
          controller: ctrl,
          label: 'ชื่อชั้นวาง (เช่น โซน A, ชั้น 1)',
          autofocus: true,
        ),
        actions: [
          CustomButton(
            label: 'ยกเลิก',
            type: ButtonType.secondary,
            onPressed: () => Navigator.pop(ctx),
          ),
          CustomButton(
            label: 'บันทึก',
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty) {
      final newId = await _shelfRepo.saveShelf(result);
      if (newId > 0) {
        await _loadInitialData(); // Reload list
        setState(() {
          _typeFieldKey = UniqueKey();
          _unitFieldKey = UniqueKey();
          _shelfFieldKey = UniqueKey();
          _shelfCtrl.text = result; // Auto fill the new shelf
        });
      }
    }
  }

  Future<void> _openSupplierSearch() async {
    final selectedInfo = await showDialog<Supplier>(
      context: context,
      builder: (ctx) => const SupplierSearchDialog(),
    );

    if (selectedInfo != null) {
      setState(() {
        _selectedSupplierId = selectedInfo.id;
        _supplierNameCtrl.text = selectedInfo.name;
      });
    }
  }

  Future<void> _save() async {
    // 1. Collect Errors
    List<String> errors = [];

    // Check Form Fields (Name, Prices)
    if (!_formKey.currentState!.validate()) {
      // Note: We can't easily get the error text from TextFormField unless we inspect controllers
      if (_nameCtrl.text.isEmpty) errors.add('- ชื่อสินค้า');
      if (_retailPriceCtrl.text.isEmpty) errors.add('- ราคาปลีก');
      if (_wholesalePriceCtrl.text.isEmpty) errors.add('- ราคาส่ง');
    }

    // Check Dropdowns (Manual Check)
    if (_selectedTypeId == null) errors.add('- ประเภทสินค้า');
    if (_selectedUnitId == null) errors.add('- หน่วยสินค้า');

    // 2. Show Error Dialog if any
    if (errors.isNotEmpty) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('กรุณากรอกข้อมูลให้ครบ'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('รายการที่ยังไม่ได้ระบุ:',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              ...errors.map(
                  (e) => Text(e, style: const TextStyle(color: Colors.red))),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('ตกลง'),
            )
          ],
        ),
      );
      return; // Stop saving
    }

    // Pass Validation
    {
      // Generate before validating so the save-time guard covers every code.
      String barcode = _barcodeCtrl.text.trim();
      // Keep an existing barcode-less AI product pending until its label is scanned.
      final keepPendingBarcode = widget.product != null &&
          (widget.product!.barcode ?? '').trim().isEmpty;
      if (barcode.isEmpty && !keepPendingBarcode) {
        barcode = (DateTime.now().millisecondsSinceEpoch % 100000000)
            .toString()
            .padLeft(8, '0');
      }
      final barcodeError = await _validateBarcodesForSave(barcode);
      if (barcodeError != null) {
        if (mounted) {
          AlertService.show(
              context: context, message: barcodeError, type: 'error');
        }
        return;
      }

      // Show Loading
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const Center(child: CircularProgressIndicator()),
      );

      try {
        // Existing products may remain without a barcode until receiving.
        final newStock = widget.disableStockInput
            ? 0.0
            : (double.tryParse(_stockCtrl.text) ?? 0.0);
        final oldStock = widget.product?.stockQuantity ?? 0.0;

        // ✅ Security Check: If stock changed
        if (newStock != oldStock &&
            SettingsService().requireAdminForStockAdjust) {
          debugPrint(
              'Stock changed from $oldStock to $newStock. Requesting Admin Auth.');

          // Hide Loading Temporarily for Auth Dialog
          try {
            Navigator.of(context).pop();
          } catch (e) {
            debugPrint('⚠️ Navigator pop failed: $e');
          }

          final authorized = await AdminPinDialog.show(
            context,
            title: 'ยืนยันสิทธิ์',
            message: 'กรุณากรอกรหัสแอดมินเพื่อปรับปรุงสต็อก',
          );
          if (!authorized) return;

          // Show Loading Again
          if (!mounted) return;
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (ctx) => const Center(child: CircularProgressIndicator()),
          );
        }

        final newProduct = Product(
          id: widget.product?.id ?? 0,
          name: _nameCtrl.text,
          barcode: barcode,
          alias: _aliasCtrl.text.isEmpty ? null : _aliasCtrl.text,
          productType: _selectedTypeId ?? 0, // Dynamic Type
          costPrice: double.tryParse(_costCtrl.text) ?? 0.0,
          averageCostPrice: double.tryParse(_avgCostCtrl.text) ?? (double.tryParse(_costCtrl.text) ?? 0.0),
          retailPrice: double.tryParse(_retailPriceCtrl.text) ?? 0.0,
          wholesalePrice: double.tryParse(_wholesalePriceCtrl.text),
          memberRetailPrice: double.tryParse(_memberRetailPriceCtrl.text),
          memberWholesalePrice: double.tryParse(_memberWholesalePriceCtrl.text),
          vatType: _selectedVat.value,
          stockQuantity: newStock,
          trackStock: _trackStock,
          allowPriceEdit: false,
          reorderPoint: double.tryParse(_reorderPointCtrl.text),
          points: int.tryParse(_pointsCtrl.text) ?? 0,
          supplierId: _selectedSupplierId,
          unitId: _selectedUnitId,
          categoryId: widget.product?.categoryId,
          imageUrl: widget.product?.imageUrl, // Keep existing imageUrl initially
          expiryDate: _expiryDate,
          shelfLocation: _shelfCtrl.text,
          notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
          isActive: _isActiveProduct,
          isWarehouseItem: _isWarehouseItem, // ✅ Saved
        );

        final productId = await widget.repo.saveProduct(newProduct);

        if (productId > 0) {
          String? finalImageUrl = widget.product?.imageUrl;

          // If a new local image was picked, upload it via API so it gets saved to backend storage & MySQL
          if (_pickedImage != null) {
            try {
              final uploadedUrl = await ApiService().uploadProductImage(
                productId,
                File(_pickedImage!.path),
              );
              if (uploadedUrl != null && uploadedUrl.isNotEmpty) {
                finalImageUrl = uploadedUrl;
                debugPrint(
                    '✅ Uploaded desktop product image for #$productId: $uploadedUrl');
              }
            } catch (e) {
              debugPrint('⚠️ Error uploading desktop product image: $e');
            }
          }

          // Check if we need to save tiers
          for (var tier in _priceTiers) {
            tier.productId = productId; // Ensure linked to saved product
          }

          await Future.wait([
            _componentRepo.updateComponents(productId, _components),
            _tierRepo.updateTiers(productId, _priceTiers),
            widget.repo.updateProductBarcodes(productId, _extraBarcodes),
          ]);

          if (!mounted) return;
          try {
            Navigator.of(context).pop(); // Pop Loading
          } catch (e) {
            debugPrint('⚠️ Navigator pop (loading) failed: $e');
          }

          // Return the saved product with the new ID
          AlertService.show(
              context: context, message: 'บันทึกสำเร็จ', type: 'success');
          try {
            Navigator.of(context).pop(newProduct.copyWith(
              id: productId,
              imageUrl: finalImageUrl,
            ));
          } catch (e) {
            debugPrint('⚠️ Navigator pop (result) failed: $e');
          }
        } else {
          if (mounted) {
            try {
              Navigator.of(context).pop(); // Pop Loading
            } catch (e) {
              debugPrint('⚠️ Navigator pop failed: $e');
            }
            AlertService.show(
                context: context, message: 'บันทึกไม่สำเร็จ', type: 'error');
          }
        }
      } catch (e) {
        if (mounted) {
          try {
            Navigator.of(context).pop(); // Pop Loading
          } catch (navError) {
            debugPrint('⚠️ Navigator pop failed: $navError');
          }
          AlertService.show(
              context: context, message: 'เกิดข้อผิดพลาด: $e', type: 'error');
        }
      }
    }
  }
}
