import 'package:app/app.dart';
import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/kitchen/presentation/cubit/kitchen_cubit.dart';
import 'package:app/features/kitchen/presentation/pages/kitchen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

MockPosRepository _buildQrRepo({
  required DateTime now,
  List<QrOrderRecord> orders = const <QrOrderRecord>[],
  List<QrServiceRequestRecord> requests = const <QrServiceRequestRecord>[],
}) => MockPosRepository.createFallback(now: now)
  ..update((s) {
    s.shop = s.shop.copyWith(businessType: BusinessType.buffetQr);
    s.qrOrders
      ..clear()
      ..addAll(orders);
    s.qrServiceRequests
      ..clear()
      ..addAll(requests);
  });

QrOrderRecord _sampleOrder({
  required String id,
  required String tableName,
  required int orderNo,
  required DateTime createdAt,
  String status = 'pending',
}) => QrOrderRecord(
  id: id,
  sessionId: 'sess-$tableName',
  tableId: 't-$tableName',
  tableName: tableName,
  orderNo: orderNo,
  status: status,
  submittedBy: 'ลูกค้า $tableName',
  createdAt: createdAt,
  updatedAt: createdAt,
  items: const <QrOrderLine>[
    QrOrderLine(id: 'l1', itemName: 'หมูสามชั้นสไลซ์', qty: 2),
  ],
);

Widget _pumpKitchenHarness(MockPosRepository repo, DateTime now) =>
    RepositoryProvider<PosRepository>.value(
      value: repo,
      child: MaterialApp(
        theme: AppTheme.build(brightness: Brightness.light),
        home: Scaffold(
          body: BlocProvider<KitchenCubit>(
            create: (_) => KitchenCubit(repo: repo, now: now),
            child: const KitchenPage(),
          ),
        ),
      ),
    );

MockPosRepository _buildBillsRepo(DateTime fixedNow) {
  return MockPosRepository.createFallback(now: fixedNow)..update((s) {
    final pkg = s.packages.first;
    final pmCash = s.payments.first;
    final order1 = calcOrder(s.shop, pkg, 2, 0, 0, <AddonLineInput>[
      AddonLineInput(addon: s.addons.first, qty: 2),
    ]);
    final order2 = calcOrder(s.shop, pkg, 1, 0, 0, const <AddonLineInput>[]);
    settle(
      s,
      s.tables.first,
      TableTotals(a: 2, ad: {'ad1': 2}),
      s.staff.first,
      timing: 'before',
      pkgId: pkg.id,
      method: pmCash,
      received: order1.total,
      billId: 'b1',
      now: fixedNow.subtract(const Duration(minutes: 10)),
    );
    settle(
      s,
      s.tables.first,
      TableTotals(a: 1),
      s.staff.first,
      timing: 'before',
      pkgId: pkg.id,
      method: pmCash,
      received: order2.total,
      billId: 'b2',
      now: fixedNow,
    );
    voidBill(
      s,
      billId: 'b2',
      me: s.staff.first,
      reason: 'ทดสอบยกเลิก',
      now: fixedNow,
    );
  });
}

MockPosRepository _buildStockModeRepo({
  required BusinessType businessType,
  required DateTime now,
  bool withIngredients = false,
}) {
  final base = MockPosRepository.createFallback(now: now).state;
  final state = PosState(
    startDate: base.startDate,
    shop: base.shop.copyWith(businessType: businessType),
    packages: base.packages,
    addons: base.addons,
    suppliers: base.suppliers,
    ingredients: withIngredients
        ? const <IngredientItem>[
            IngredientItem(
              id: 'ing-1',
              name: 'หมูสามชั้น',
              unit: 'กก.',
              lastCost: 15000,
              par: 10,
              supplierId: 'sup1',
              category: 'เนื้อสัตว์',
              use: 2,
            ),
          ]
        : const <IngredientItem>[],
    tables: base.tables,
    staff: base.staff,
    payments: base.payments,
    expenseTypes: base.expenseTypes,
    fixedCosts: base.fixedCosts,
    shifts: base.shifts,
  );
  return MockPosRepository.fromState(state, sessionStaffId: 'st1');
}

void main() {
  final fixedNow = DateTime(2026, 11, 27, 13);

  group('Track D2: UX, Touch Ergonomics & Mobile Responsive Polish', () {
    for (final (label, size) in <(String, Size)>[
      ('iPad 1024x768', const Size(1024, 768)),
      ('Mobile 390x844', const Size(390, 844)),
    ]) {
      testWidgets(
        'KDS buttons >= 44px, SLA overdue warning, 0 overflow on $label',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final repo = _buildQrRepo(
            now: fixedNow,
            requests: <QrServiceRequestRecord>[
              QrServiceRequestRecord(
                id: 'req-1',
                sessionId: 's1',
                tableId: 't1',
                tableName: 'A1',
                kind: 'soup',
                status: 'open',
                createdAt: fixedNow.subtract(const Duration(minutes: 2)),
              ),
            ],
            orders: <QrOrderRecord>[
              _sampleOrder(
                id: 'ord-fresh',
                tableName: 'A1',
                orderNo: 1,
                createdAt: fixedNow.subtract(const Duration(minutes: 4)),
              ),
              _sampleOrder(
                id: 'ord-warn',
                tableName: 'A2',
                orderNo: 1,
                createdAt: fixedNow.subtract(const Duration(minutes: 12)),
              ),
              _sampleOrder(
                id: 'ord-late',
                tableName: 'A3',
                orderNo: 1,
                createdAt: fixedNow.subtract(const Duration(minutes: 16)),
              ),
              _sampleOrder(
                id: 'ord-prep',
                tableName: 'B1',
                orderNo: 1,
                status: 'preparing',
                createdAt: fixedNow.subtract(const Duration(minutes: 18)),
              ),
              _sampleOrder(
                id: 'ord-served',
                tableName: 'B2',
                orderNo: 1,
                status: 'served',
                createdAt: fixedNow.subtract(const Duration(minutes: 25)),
              ),
            ],
          );
          addTearDown(repo.dispose);

          await tester.pumpWidget(_pumpKitchenHarness(repo, fixedNow));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);

          // SLA overdue badge only on >= 15 min active orders
          expect(
            find.byKey(const ValueKey('kitchen-sla-overdue-ord-fresh')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('kitchen-sla-overdue-ord-warn')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('kitchen-sla-overdue-ord-late')),
            findsOneWidget,
          );

          // Touch target heights >= 44px (primary >= 48px)
          final resolveSize = tester.getSize(
            find.byKey(const ValueKey('resolve-service-req-1')),
          );
          expect(resolveSize.height, greaterThanOrEqualTo(44));

          final startRect = tester.getRect(
            find.byKey(const ValueKey('kitchen-start-ord-fresh')),
          );
          expect(startRect.height, greaterThanOrEqualTo(48));

          final printRect = tester.getRect(
            find.byKey(const ValueKey('kitchen-print-ord-fresh')),
          );
          final cancelRect = tester.getRect(
            find.byKey(const ValueKey('kitchen-cancel-ord-fresh')),
          );
          expect(printRect.height, greaterThanOrEqualTo(44));
          expect(cancelRect.height, greaterThanOrEqualTo(44));
          // Cancel button below primary action & to the right of print
          expect(cancelRect.top, greaterThanOrEqualTo(startRect.bottom));
          expect(cancelRect.left, greaterThan(printRect.right));

          // Preparing tab: เสิร์ฟแล้ว >= 48px and SLA overdue shown
          await tester.tap(find.byKey(const ValueKey('kitchen-tab-preparing')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          expect(
            find.byKey(const ValueKey('kitchen-sla-overdue-ord-prep')),
            findsOneWidget,
          );
          final serveSize = tester.getSize(
            find.byKey(const ValueKey('kitchen-serve-ord-prep')),
          );
          expect(serveSize.height, greaterThanOrEqualTo(48));

          // Served tab: no SLA overdue warning on already served order
          await tester.tap(find.byKey(const ValueKey('kitchen-tab-served')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('kitchen-sla-overdue-ord-served')),
            findsNothing,
          );
        },
      );
    }

    testWidgets(
      'SalePage mobile bottom bar opens order/payment bottom sheet at 390x844',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = MockPosRepository.createFallback(now: fixedNow);
        await tester.pumpWidget(KepTohApp(repository: repo, now: fixedNow));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('table-card-t1')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final barFinder = find.byKey(const ValueKey('mobile-view-order-bar'));
        expect(barFinder, findsOneWidget);

        await tester.tap(barFinder);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final sheetFinder = find.byKey(
          const ValueKey('sale-mobile-order-sheet'),
        );
        expect(sheetFinder, findsOneWidget);
        expect(tester.getSize(sheetFinder).height, closeTo(844 * 0.88, 2));
        expect(find.byKey(const ValueKey('sale-order-panel')), findsOneWidget);

        // Transition to payment panel inside the bottom sheet
        await tester.tap(find.byKey(const ValueKey('sale-pay-btn')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('sale-payment-panel')),
          findsOneWidget,
        );

        // Back button returns to order panel inside the sheet
        await tester.tap(find.byKey(const ValueKey('pay-back-btn')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('sale-order-panel')), findsOneWidget);
      },
    );

    testWidgets(
      'BillsPage renders mobile card list <= 640px and PosDataTable > 640px',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = _buildBillsRepo(fixedNow);
        await tester.pumpWidget(
          KepTohApp(repository: repo, now: fixedNow, initialLocation: '/bills'),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(find.byKey(const ValueKey('bills-mobile-list')), findsOneWidget);
        expect(find.byKey(const ValueKey('bill-card-b1')), findsOneWidget);
        expect(find.byKey(const ValueKey('bill-card-b2')), findsOneWidget);
        expect(find.byKey(const ValueKey('bill-row-no-b1')), findsOneWidget);
        expect(find.byType(PosDataTable<BillRecord>), findsNothing);

        // Tap card -> opens receipt modal
        await tester.tap(find.byKey(const ValueKey('bill-card-b1')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('receipt-modal')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('receipt-done-btn')));
        await tester.pumpAndSettle();

        // Resize to iPad 1024x768 -> switches back to PosDataTable
        tester.view.physicalSize = const Size(1024, 768);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('bills-mobile-list')), findsNothing);
        expect(find.byType(PosDataTable<BillRecord>), findsOneWidget);
      },
    );

    testWidgets(
      'ShiftPage has 0 overflow & full-width counted input on 390x844',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = MockPosRepository.createFallback(now: fixedNow);
        await tester.pumpWidget(
          KepTohApp(repository: repo, now: fixedNow, initialLocation: '/shift'),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final inputFinder = find.byKey(const ValueKey('shift-counted-input'));
        expect(inputFinder, findsOneWidget);
        expect(tester.getSize(inputFinder).width, greaterThan(240));

        await tester.tap(find.byKey(const ValueKey('shift-fill-expected-btn')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('close-shift-btn')), findsOneWidget);

        // Closed shift state also has 0 overflow
        repo.update((s) {
          s.shifts.clear();
          s.openTables.clear();
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('ยังไม่เปิดกะ'), findsWidgets);
      },
    );

    testWidgets(
      '/stock Topbar title is mode-aware across drink_stall, mixed, and buffet',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // 1. drink_stall with no ingredients -> สต็อกสินค้า
        final drinkRepo = _buildStockModeRepo(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
        );
        addTearDown(drinkRepo.dispose);
        await tester.pumpWidget(
          KepTohApp(
            key: const ValueKey('stock-drink'),
            repository: drinkRepo,
            now: fixedNow,
            initialLocation: '/stock',
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('shell-header')),
            matching: find.text('สต็อกสินค้า'),
          ),
          findsOneWidget,
        );

        // 2. general_pos with ingredients -> สต็อก & วัตถุดิบ
        final mixedRepo = _buildStockModeRepo(
          businessType: BusinessType.generalPos,
          now: fixedNow,
          withIngredients: true,
        );
        addTearDown(mixedRepo.dispose);
        await tester.pumpWidget(
          KepTohApp(
            key: const ValueKey('stock-mixed'),
            repository: mixedRepo,
            now: fixedNow,
            initialLocation: '/stock',
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('shell-header')),
            matching: find.text('สต็อก & วัตถุดิบ'),
          ),
          findsOneWidget,
        );

        // 3. buffetClassic -> สต็อกวัตถุดิบ
        final buffetRepo = _buildStockModeRepo(
          businessType: BusinessType.buffetClassic,
          now: fixedNow,
          withIngredients: true,
        );
        addTearDown(buffetRepo.dispose);
        await tester.pumpWidget(
          KepTohApp(
            key: const ValueKey('stock-buffet'),
            repository: buffetRepo,
            now: fixedNow,
            initialLocation: '/stock',
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('shell-header')),
            matching: find.text('สต็อกวัตถุดิบ'),
          ),
          findsOneWidget,
        );
      },
    );
  });
}
