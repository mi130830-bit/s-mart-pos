import 'package:shelf_router/shelf_router.dart';
import 'controllers/auth_controller.dart';
import 'controllers/config_controller.dart';
import 'controllers/product_controller.dart';
import 'controllers/order_controller.dart';
import 'controllers/mobile_checkout_controller.dart';
import 'controllers/line_controller.dart';
import 'controllers/payment_controller.dart';
import 'controllers/stock_controller.dart';
import 'controllers/purchase_order_controller.dart';
import 'controllers/supplier_controller.dart';
import 'controllers/customer_controller.dart';
import 'controllers/shortage_controller.dart';
import 'controllers/health_controller.dart';
import 'controllers/debt_controller.dart';
import 'controllers/job_controller.dart';
import 'controllers/reward_controller.dart';
import 'controllers/gps_controller.dart';
import 'controllers/customer_tracking_controller.dart';
import 'controllers/employee_controller.dart';
import 'controllers/work_log_controller.dart';
import 'controllers/attendance_controller.dart';
import 'controllers/hr_controller.dart';
import 'controllers/payroll_sheet_controller.dart';
import 'controllers/shop_controller.dart';
import 'controllers/membership_controller.dart';
import 'controllers/tier_settings_controller.dart';
import 'controllers/paint_controller.dart';
import 'controllers/chat_controller.dart';
import 'controllers/cashier_feed_controller.dart';
import 'controllers/vehicle_controller.dart';
import 'controllers/stock_audit_controller.dart';
import 'controllers/print_controller.dart';
import 'package:shelf/shelf.dart';
import 'middlewares/jwt_middleware.dart';
import 'middlewares/liff_auth_middleware.dart';
import 'middlewares/role_middleware.dart';
import 'middlewares/internal_service_auth_middleware.dart';
import 'middlewares/lan_or_staff_auth_middleware.dart';

class ApiRouter {
  ApiRouter({String? jwtAccessSecret}) : _jwtAccessSecret = jwtAccessSecret;

  final String? _jwtAccessSecret;

  Router get router {
    final router = Router();
    final accessGuard = jwtMiddleware(accessSecret: _jwtAccessSecret);

    final securedPipeline = Pipeline().addMiddleware(accessGuard);
    final storeStaffGuard = Pipeline()
        .addMiddleware(accessGuard)
        .addMiddleware(
          requireRoles({
            'admin',
            'owner',
            'manager',
            'cashier',
            'driver',
            'hr',
          }),
        );
    final salesAndStockPipeline = Pipeline()
        .addMiddleware(accessGuard)
        .addMiddleware(requireRoles({'admin', 'manager', 'owner', 'cashier'}));
    final shopStaffPipeline = Pipeline()
        .addMiddleware(accessGuard)
        .addMiddleware(requireRoles({'admin', 'manager', 'owner', 'cashier'}));
    final rewardStaffPipeline = Pipeline()
        .addMiddleware(accessGuard)
        .addMiddleware(requireRoles({'admin', 'manager', 'owner', 'cashier'}));
    final membershipStaffPipeline = Pipeline()
        .addMiddleware(accessGuard)
        .addMiddleware(requireRoles({'admin', 'manager', 'owner', 'cashier'}));

    // Mount AuthController at /auth (Public)
    router.mount('/auth', AuthController().router.call);

    // Mount HealthController at /health (Public)
    router.mount('/health', HealthController().router.call);

    // Public Routes for Webhooks, Web Shop, and Desktop POS (No Firebase JWT)
    final lineController = LineController();
    router.mount('/line', lineController.publicRouter.call);
    router.mount(
      '/line-internal',
      Pipeline()
          .addMiddleware(internalServiceAuthMiddleware())
          .addHandler(lineController.internalRouter.call),
    );
    router.mount('/payment', PaymentController().router.call);
    router.mount(
      '/cashier-feed',
      Pipeline()
          .addMiddleware(lanOrStaffAuthMiddleware())
          .addHandler(CashierFeedController().router.call),
    );
    final shopController = ShopController();
    router.mount('/shop', shopController.publicRouter.call);
    router.mount(
      '/shop-member',
      Pipeline()
          .addMiddleware(liffAuthMiddleware(allowMemberSession: true))
          .addHandler(shopController.memberRouter.call),
    );
    router.mount(
      '/shop-admin',
      shopStaffPipeline.addHandler(shopController.adminRouter.call),
    );
    router.mount(
      '/tier-settings',
      shopStaffPipeline.addHandler(TierSettingsController().router.call),
    );

    // Secured Routes (Requires Custom JWT from S-Link)
    router.mount(
      '/products',
      storeStaffGuard.addHandler(ProductController().router.call),
    );
    router.mount(
      '/customers',
      storeStaffGuard.addHandler(CustomerController().router.call),
    );
    router.mount(
      '/orders',
      salesAndStockPipeline.addHandler(OrderController().router.call),
    );
    // Deliberately separate from the legacy /orders contract. This endpoint
    // recalculates values server-side and is the only mobile checkout path
    // allowed to redeem loyalty benefits.
    router.mount(
      '/mobile-checkout',
      salesAndStockPipeline.addHandler(MobileCheckoutController().router.call),
    );
    router.mount(
      '/stock',
      salesAndStockPipeline.addHandler(StockController().router.call),
    );
    router.mount(
      '/stock-audit',
      storeStaffGuard.addHandler(StockAuditController().router.call),
    );
    router.mount(
      '/purchase-orders',
      salesAndStockPipeline.addHandler(PurchaseOrderController().router.call),
    );
    router.mount(
      '/suppliers',
      salesAndStockPipeline.addHandler(SupplierController().router.call),
    );
    router.mount(
      '/shortages',
      storeStaffGuard.addHandler(ShortageController().router.call),
    );
    router.mount(
      '/debt',
      storeStaffGuard.addHandler(DebtController().router.call),
    );
    router.mount(
      '/jobs',
      storeStaffGuard.addHandler(JobController().router.call),
    );
    final rewardController = RewardController();
    router.mount('/rewards', rewardController.publicRouter.call);
    router.mount(
      '/rewards-member',
      Pipeline()
          .addMiddleware(liffAuthMiddleware(allowMemberSession: true))
          .addHandler(rewardController.memberRouter.call),
    );
    router.mount(
      '/rewards-admin',
      rewardStaffPipeline.addHandler(rewardController.staffRouter.call),
    );
    final membershipController = MembershipController();
    router.mount(
      '/membership-member',
      Pipeline()
          .addMiddleware(liffAuthMiddleware())
          .addHandler(membershipController.memberRouter.call),
    );
    router.mount(
      '/membership-admin',
      membershipStaffPipeline.addHandler(membershipController.staffRouter.call),
    );
    router.mount(
      '/employees',
      securedPipeline.addHandler(EmployeeController().router.call),
    );
    router.mount(
      '/hr/worklogs',
      storeStaffGuard.addHandler(WorkLogController().router.call),
    );
    router.mount(
      '/hr/attendance',
      securedPipeline.addHandler(AttendanceController().router.call),
    );
    router.mount('/hr', securedPipeline.addHandler(HrController().router.call));
    router.mount(
      '/payroll-sheets',
      Pipeline()
          .addMiddleware(
            lanOrStaffAuthMiddleware(jwtAccessSecret: _jwtAccessSecret),
          )
          .addHandler(PayrollSheetController().router.call),
    );
    router.mount(
      '/vehicles',
      storeStaffGuard.addHandler(VehicleController().router.call),
    );
    router.mount(
      '/config',
      securedPipeline.addHandler(ConfigController().router.call),
    );
    router.mount(
      '/print',
      storeStaffGuard.addHandler(PrintController().router.call),
    );
    router.mount(
      '/paint',
      storeStaffGuard.addHandler(PaintController().router.call),
    );
    final gpsController = GpsController();
    router.mount('/tracking', CustomerTrackingController().router.call);
    router.mount(
      '/gps/update_job',
      storeStaffGuard.addHandler(gpsController.jobRouter.call),
    );
    router.mount('/gps', gpsController.publicRouter.call);
    final chatController = ChatController();
    router.mount(
      '/chat',
      securedPipeline.addHandler(chatController.router.call),
    );
    router.mount(
      '/chat-internal',
      Pipeline()
          .addMiddleware(internalServiceAuthMiddleware())
          .addHandler(chatController.internalRouter.call),
    );

    return router;
  }
}
