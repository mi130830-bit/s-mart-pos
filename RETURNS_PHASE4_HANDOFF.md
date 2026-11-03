# Returns / Product Restore Handoff (2026-10-13)

## Scope and owner decisions
- Implement Phase 4 owner returns report; retest Phase 3.
- Capture cost and VAT for new bills. Owner explicitly wants POS `none` recorded as VAT-inclusive using the configured rate, without increasing customer payment. Do not backfill old bills.
- Owner authorized checkout duplicate-quota/product guards, source cancellation guard, unvoid revalidation, and MySQL snake_case return-field decoding for reprints.
- Owner also requested recovery of products accidentally deleted from the product list, not cart removal auditing.
- No build/deploy authorized. No production transactions have been run. Consult before expanding scope or changing business policy.

## Implemented in this checkpoint
- Admin-only Returns Audit tab in sales dashboard; date/search/reference/status/operator/approver/review filters, paged table, detail dialog, Excel export (summary, returned lines, review items, bill tenders).
- Reads header/items/payments separately in a read-only consistent transaction. Excludes cancelled bills from active totals; no guessing undocumented tender channels or historical costs.
- Additive `order_audit_snapshot` and `order_item_audit_snapshot` migration at initialization; snapshot records written in the checkout transaction. Missing/edited snapshots cause unavailable GP, not fabricated zero cost. Composite/unverified costs remain unavailable.
- Checkout receives actual POS user ID and VAT mode/rate. No automatic fabricated return approver. None is stored as included per owner's explicit policy; this does NOT rewrite existing tax invoices or alter payment-screen calculations.
- Shared `LinkedReturnGuard` for checkout and unvoid: combined cart quota, source product/unit/order/status, locking current reads after source locks. Source void blocked while active linked returns exist. Checkout fallback DDL moved before START TRANSACTION.
- Return model reads both MySQL snake_case and existing camelCase for reference/reason/approver/discount (reprint round-trip regression).
- Dedicated Admin Deleted Products page from product-list toolbar. Search, confirmation, duplicate-click prevention, restore existing product ID without stock/price mutation, reload on return. Includes older retained soft-deleted rows. Existing 15-day hard-delete cleanup policy unchanged; already hard-deleted records cannot be recovered here.

## Verification
- Latest targeted mock/unit/widget suite: **85 tests passed** across the 9 files below.
- Test fixtures block external notifications for Phase 3; no real stock/debt/cash mutations.
- Widget checks: report/details at 1366x768 and 400x700; product restore at 400x700; admin denial, retry/empty state and confirmation tested.
- Excel encode/decode checked, text not executable formula; historical cost and VAT snapshot writes/rollback checked.
- Last completed `flutter analyze --no-pub lib test` had 22 brace-style infos, no errors/warnings. Mechanical braces cleanup and final validation were still in progress when this note was first written; see latest fix.md/checkpoint for final result. Do not treat this note as proof of a clean final analyze unless updated.

```powershell
C:\flutter\bin\flutter.bat test --no-pub test/services/pos_phase3_checkout_persistence_test.dart test/services/pos_safe_linked_returns_test.dart test/services/pos_returns_test.dart test/debt_logic_test.dart test/services/returns_audit_test.dart test/services/returns_audit_widget_test.dart test/services/deleted_products_widget_test.dart test/services/price_calculation_service_test.dart test/services/order_point_usage_service_test.dart --reporter expanded
C:\flutter\bin\flutter.bat analyze --no-pub lib test
```

## Remaining checks before production release
1. **Real MySQL integration** on a disposable database: migration, read-only report query, two concurrent returns (same and multiple source items), return vs void/unvoid, rollback after snapshot/payment failure. Mock FOR UPDATE assertions do not establish actual MySQL locking behavior. Do not use store transactions as fixtures.
2. **Server-side refund amount entitlement**: guard still caps against original `orderitem.total`; bill-level discount and cumulative proportional refund are calculated in UI but not independently recomputed as a strict checkout entitlement. Review discounted bills, manually modified payloads and partial returns before claiming Phase 3 fully safe.
3. **Legacy return path**: `lib/screens/products/controllers/stock_return_controller.dart` still calls `SalesRepository.processReturn` in `sales_return_extension.dart`. Verify/align this path with linked-return checkout; it was not migrated in this task. It may bypass new audit snapshots/guards.
4. **Source editing**: inspect `sales_edit_order_extension.dart` and other source-edit paths for active return references. This checkpoint guards source VOID, not every possible modification/deletion of original line IDs.
5. **Printing**: run thermal and A4/A5 output/reprint checks with representative discounted and mixed bills; round-trip reference parsing is tested, physical printing and rendered PDF QA are not.
6. **Report live-data QA**: compare one actual read-only sample with ledger/payment totals after approving read access. Check legacy/incomplete flags and cost/VAT semantics including composite goods and edited source bills. No production report query was run in this task.
7. **Product restore integration**: UI/mock tests and SQL review show metadata-only restore, but actual MySQL + Isar recovery across the shop's other cashiers has not been exercised. Preserve existing data; do not change retention policy without owner approval.

## Workspace and backups
- Backups via `scripts/rotate_backups.ps1` in `backup_archive`, suffixes `returns_audit`, `returns_guard`, `product_restore`, `return_read`.
- Existing unrelated `backend/lib/env_config.dart`, many untracked scripts and backup_staging_chat are not part of this work. Do not commit/reset/revert them.
- Some test files were already ignored by Git. Force-add only named relevant test files, never all ignored files.
- No installer was built and no server code/schema was deployed. New UI will require a later user-authorized build to appear in installed POS.
