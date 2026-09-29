import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../models/customer.dart';
import '../../../../models/member_tier.dart';
import '../../../../repositories/customer_repository.dart';
import '../../../../services/mysql_service.dart';
import '../../../../services/alert_service.dart';
import '../../../../state/auth_provider.dart';

class CustomerFormState {
  final DateTime? dateOfBirth;
  final DateTime? expiryDate;
  final int? selectedTierId;
  final String? lineUserId;
  final String? lineDisplayName;
  final String? linePictureUrl;
  final List<MemberTier> tiers;
  final bool isSaving;

  CustomerFormState({
    this.dateOfBirth,
    this.expiryDate,
    this.selectedTierId,
    this.lineUserId,
    this.lineDisplayName,
    this.linePictureUrl,
    this.tiers = const [],
    this.isSaving = false,
  });

  CustomerFormState copyWith({
    DateTime? dateOfBirth,
    DateTime? expiryDate,
    int? selectedTierId,
    String? lineUserId,
    String? lineDisplayName,
    String? linePictureUrl,
    List<MemberTier>? tiers,
    bool? isSaving,
    bool clearLine = false,
  }) {
    return CustomerFormState(
      dateOfBirth: dateOfBirth ?? this.dateOfBirth,
      expiryDate: expiryDate ?? this.expiryDate,
      selectedTierId: selectedTierId ?? this.selectedTierId,
      lineUserId: clearLine ? null : (lineUserId ?? this.lineUserId),
      lineDisplayName: clearLine ? null : (lineDisplayName ?? this.lineDisplayName),
      linePictureUrl: clearLine ? null : (linePictureUrl ?? this.linePictureUrl),
      tiers: tiers ?? this.tiers,
      isSaving: isSaving ?? this.isSaving,
    );
  }
}

final customerFormProvider = AutoDisposeNotifierProviderFamily<CustomerFormController, CustomerFormState, Customer?>(
  () => CustomerFormController(),
);

class CustomerFormController extends AutoDisposeFamilyNotifier<CustomerFormState, Customer?> {
  final CustomerRepository repo = CustomerRepository();
  Customer? initialCustomer;

  final GlobalKey<FormState> formKey = GlobalKey<FormState>();

  late TextEditingController memberCodeCtrl;
  late TextEditingController firstNameCtrl;
  late TextEditingController lastNameCtrl;
  late TextEditingController phoneCtrl;
  late TextEditingController addressCtrl;
  late TextEditingController shippingAddressCtrl;
  late TextEditingController nationalIdCtrl;
  late TextEditingController taxIdCtrl;
  late TextEditingController remarksCtrl;
  late TextEditingController distanceKmCtrl;
  late TextEditingController gpsLocationCtrl;

  bool _mounted = true;

  @override
  CustomerFormState build(Customer? arg) {
    initialCustomer = arg;
    _mounted = true;
    final c = initialCustomer;

    memberCodeCtrl = TextEditingController(text: c?.memberCode ?? '');
    firstNameCtrl = TextEditingController(text: c?.firstName ?? '');
    lastNameCtrl = TextEditingController(text: c?.lastName ?? '');
    phoneCtrl = TextEditingController(text: c?.phone ?? '');
    addressCtrl = TextEditingController(text: c?.address ?? '');
    shippingAddressCtrl = TextEditingController(text: c?.shippingAddress ?? '');
    nationalIdCtrl = TextEditingController(text: c?.nationalId ?? '');
    taxIdCtrl = TextEditingController(text: c?.taxId ?? '');
    remarksCtrl = TextEditingController(text: c?.remarks ?? '');
    distanceKmCtrl = TextEditingController(text: c?.distanceKm.toString() ?? '0.0');
    gpsLocationCtrl = TextEditingController(text: c?.gpsLocation ?? '');

    ref.onDispose(() {
      _mounted = false;
      memberCodeCtrl.dispose();
      firstNameCtrl.dispose();
      lastNameCtrl.dispose();
      phoneCtrl.dispose();
      addressCtrl.dispose();
      shippingAddressCtrl.dispose();
      nationalIdCtrl.dispose();
      taxIdCtrl.dispose();
      remarksCtrl.dispose();
      distanceKmCtrl.dispose();
      gpsLocationCtrl.dispose();
    });

    Future.microtask(() {
      if (_mounted) _loadTiers();
    });

    return CustomerFormState(
      dateOfBirth: c?.dateOfBirth,
      expiryDate: c?.membershipExpiryDate,
      selectedTierId: c?.tierId,
      lineUserId: c?.lineUserId,
      lineDisplayName: c?.lineDisplayName,
      linePictureUrl: c?.linePictureUrl,
    );
  }

  Future<void> _loadTiers() async {
    try {
      final loadedTiers = await repo.getAllTiers();
      if (_mounted) {
        state = state.copyWith(tiers: loadedTiers);
      }
    } catch (e) {
      debugPrint('Error loading tiers: $e');
    }
  }

  void setDateOfBirth(DateTime? date) {
    if (date != null && _mounted) {
      state = state.copyWith(dateOfBirth: date);
    }
  }

  void setExpiryDate(DateTime? date) {
    if (date != null && _mounted) {
      state = state.copyWith(expiryDate: date);
    }
  }

  void setTierId(int? tierId) {
    if (_mounted) {
      state = state.copyWith(selectedTierId: tierId);
    }
  }

  void unlinkLine() {
    if (_mounted) {
      state = state.copyWith(clearLine: true);
    }
  }

  Future<void> fetchDistanceFromHistory(BuildContext context) => fetchLogisticsFromHistory(context);

  Future<void> fetchLogisticsFromHistory(BuildContext context) async {
    final name = firstNameCtrl.text.trim();
    final phone = phoneCtrl.text.trim();
    if (name.isEmpty && phone.isEmpty) {
      AlertService.show(
        context: context,
        message: 'กรุณากรอกชื่อหรือเบอร์โทรลูกค้าก่อนดึงข้อมูลการขนส่ง',
        type: 'warning',
      );
      return;
    }

    try {
      final db = MySQLService();
      // ค้นหาประวัติจัดส่งที่เสร็จสิ้นล่าสุดของลูกค้ารายนี้ จากเบอร์โทร หรือชื่อ
      final res = await db.query(
        '''
        SELECT distanceKm, destinationLat, destinationLng, locationUrl 
        FROM delivery_history 
        WHERE (
          (:phone != '' AND customerPhone = :phone)
          OR (:name != '' AND customerName LIKE :cname)
        )
        AND (
          distanceKm > 0 
          OR (destinationLat IS NOT NULL AND destinationLat != 0)
          OR (locationUrl IS NOT NULL AND locationUrl != '')
        )
        ORDER BY completedAt DESC, id DESC 
        LIMIT 1
        ''',
        {
          'phone': phone,
          'name': name,
          'cname': '%$name%',
        },
      );

      if (res.isNotEmpty) {
        final row = res.first;
        final dist = double.tryParse(row['distanceKm']?.toString() ?? '0') ?? 0.0;
        final lat = double.tryParse(row['destinationLat']?.toString() ?? '0') ?? 0.0;
        final lng = double.tryParse(row['destinationLng']?.toString() ?? '0') ?? 0.0;
        final locUrl = (row['locationUrl'] ?? '').toString().trim();

        bool updated = false;
        if (dist > 0) {
          distanceKmCtrl.text = dist.toStringAsFixed(1);
          updated = true;
        }

        String gps = '';
        if (lat != 0.0 && lng != 0.0) {
          gps = '$lat, $lng';
        } else if (locUrl.isNotEmpty) {
          gps = locUrl;
        }

        if (gps.isNotEmpty) {
          gpsLocationCtrl.text = gps;
          updated = true;
        }

        if (!context.mounted) return;
        if (updated) {
          AlertService.show(
            context: context,
            message: 'ดึงข้อมูลสำเร็จ: ${dist > 0 ? '$dist กม. ' : ''}${gps.isNotEmpty ? 'พบพิกัด GPS' : ''}',
            type: 'success',
          );
        } else {
          AlertService.show(
            context: context,
            message: 'ไม่พบประวัติระยะทางหรือพิกัด GPS ในรายงานขนส่ง',
            type: 'warning',
          );
        }
      } else {
        if (!context.mounted) return;
        AlertService.show(
          context: context,
          message: 'ไม่พบประวัติการจัดส่งของลูกค้ารายนี้ในระบบ',
          type: 'warning',
        );
      }
    } catch (e) {
      debugPrint('Error fetching logistics from history: $e');
      if (!context.mounted) return;
      AlertService.show(
        context: context,
        message: 'เกิดข้อผิดพลาดในการดึงข้อมูลการขนส่ง',
        type: 'error',
      );
    }
  }

  Future<void> save(BuildContext context) async {
    if (state.isSaving) return;
    if (formKey.currentState!.validate()) {
      if (!_mounted) return;
      state = state.copyWith(isSaving: true);

      final newCustomer = Customer(
        id: initialCustomer?.id ?? 0,
        memberCode: memberCodeCtrl.text.isEmpty
            ? 'AUTO-${DateTime.now().millisecondsSinceEpoch.toString().substring(5)}'
            : memberCodeCtrl.text,
        firstName: firstNameCtrl.text,
        lastName: lastNameCtrl.text,
        phone: phoneCtrl.text,
        currentPoints: initialCustomer?.currentPoints ?? 0,
        address: addressCtrl.text,
        shippingAddress: shippingAddressCtrl.text,
        dateOfBirth: state.dateOfBirth,
        membershipExpiryDate: state.expiryDate,
        firebaseUid: initialCustomer?.firebaseUid,
        title: initialCustomer?.title,
        nationalId: nationalIdCtrl.text,
        email: initialCustomer?.email,
        taxId: taxIdCtrl.text,
        creditLimit: initialCustomer?.creditLimit,
        currentDebt: initialCustomer?.currentDebt ?? 0.0,
        remarks: remarksCtrl.text,
        distanceKm: double.tryParse(distanceKmCtrl.text) ?? 0.0,
        gpsLocation: gpsLocationCtrl.text.trim().isEmpty ? null : gpsLocationCtrl.text.trim(),
        totalSpending: initialCustomer?.totalSpending ?? 0.0,
        tierId: state.selectedTierId,
        lineUserId: state.lineUserId,
        lineDisplayName: state.lineDisplayName,
        linePictureUrl: state.linePictureUrl,
      );

      try {
        final savedId = await repo.saveCustomer(
          newCustomer,
          userId: ref.read(authProvider).currentUser?.id,
        );
        
        if (!context.mounted) return;

        if (savedId > 0) {
          final resultCustomer = newCustomer.copyWith(id: savedId);
          Navigator.of(context).pop(resultCustomer);
        } else {
          if (_mounted) state = state.copyWith(isSaving: false);
          AlertService.show(
            context: context,
            message: 'เกิดข้อผิดพลาดในการบันทึก (savedId <= 0)',
            type: 'error',
          );
        }
      } catch (e, stackTrace) {
        debugPrint('Error saving customer: $e\n$stackTrace');
        if (!context.mounted) return;
        
        if (_mounted) state = state.copyWith(isSaving: false);
        AlertService.show(
          context: context,
          message: 'Error: $e\nดูรายละเอียดเพิ่มเติมใน console',
          type: 'error',
        );
      }
    } else {
      AlertService.show(
        context: context,
        message: 'กรุณากรอกข้อมูลที่จำเป็นให้ครบถ้วน',
        type: 'warning',
      );
    }
  }
}
