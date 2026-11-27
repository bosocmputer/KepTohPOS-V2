import 'dart:io';

import 'package:app/app.dart';
import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/auth/presentation/widgets/switch_shop_dialog.dart';
import 'package:app/features/onboarding/data/device_session.dart';
import 'package:app/features/onboarding/presentation/onboarding_shell.dart';
import 'package:app/features/onboarding/presentation/owner_shop_step.dart';
import 'package:app/features/pos/presentation/pages/pos_page.dart';
import 'package:app/features/pos/presentation/widgets/pos_cart_panel.dart';
import 'package:app/features/setup/presentation/widgets/setup_mode_switcher_card.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeSession implements DeviceSession {
  new(this.shops);

  final List<OwnedShop> shops;
  final ValueNotifier<bool> _busy = ValueNotifier<bool>(false);

  @override
  ValueListenable<bool> get busy => _busy;

  @override
  bool get isOwnerSignedIn => true;

  @override
  String? get ownerEmail => 'owner@keptoh.app';

  @override
  Future<List<OwnedShop>> ownerShops() async => shops;

  @override
  Future<void> archiveShop(String shopId) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MockPosRepository _loadFullMockRepo(DateTime now) {
  const keys = <String>[
    'shop',
    'packages',
    'addons',
    'suppliers',
    'ingredients',
    'tables',
    'staff',
    'payments',
    'expense_types',
    'fixed_costs',
  ];
  final jsonByName = <String, String>{
    for (final k in keys) k: File('assets/mock/$k.json').readAsStringSync(),
  };
  return MockPosRepository.fromJsonStrings(
    jsonByName,
    now: now,
    sessionStaffId: 'st1',
  )..update((s) {
    final owner = s.staff.firstWhere((m) => m.role == 'owner');
    final todayBills = s.sales.where((b) => b.date == dkey(now)).toList();
    if (todayBills.length > 1) {
      voidBill(
        s,
        billId: todayBills.first.id,
        me: owner,
        reason: 'ทดสอบบิลยกเลิก',
        now: now,
      );
    }
    if (s.sales.isNotEmpty) {
      final first = s.sales.first;
      s.sales[0] = BillRecord(
        id: first.id,
        no: first.no,
        date: first.date,
        at: first.at,
        tableId: first.tableId,
        tableName: first.tableName,
        staffId: first.staffId,
        staffName: first.staffName,
        packageId: first.packageId,
        lines: first.lines,
        subtotal: first.subtotal,
        service: first.service,
        vat: first.vat,
        rounding: first.rounding,
        total: first.total,
        heads: first.heads,
        methodId: first.methodId,
        methodName: first.methodName,
        methodType: first.methodType,
        received: first.received,
        change: first.change,
        shiftId: first.shiftId,
        vatMode: first.vatMode,
        vatRate: first.vatRate,
        voided: first.voided,
        voidReason: first.voidReason,
        voidBy: first.voidBy,
        voidAt: first.voidAt,
        isFullInvoice: true,
      );
    }
  });
}

MockPosRepository _buildDrinkStallRepo(DateTime now) {
  final state = PosState(
    startDate: dkey(now),
    shop: const ShopConfig(
      name: 'ร้านน้ำทดสอบ Responsive',
      businessType: BusinessType.drinkStall,
      promptpay: '0812345678',
    ),
    packages: const <PackageItem>[],
    addons: <AddonItem>[
      AddonItem(
        id: 'a-water',
        name: 'น้ำดื่มแช่เย็น',
        category: 'น้ำเปล่า',
        price: 1500,
        cost: 500,
        stock: 20,
      ),
      AddonItem(
        id: 'a-cola',
        name: 'โค้กกระป๋องเย็นเจี๊ยบ',
        category: 'น้ำอัดลม',
        price: 2500,
        cost: 1200,
        stock: 20,
      ),
      AddonItem(
        id: 'a-tea',
        name: 'ชาไทยโบราณสูตรเข้มข้นพิเศษ',
        category: 'ชานม',
        price: 4500,
        cost: 1500,
        stock: 20,
      ),
      AddonItem(
        id: 'a-coffee',
        name: 'เอสเพรสโซ่เย็น',
        category: 'กาแฟ',
        price: 5500,
        cost: 1800,
        stock: 20,
      ),
    ],
    suppliers: const <SupplierItem>[],
    ingredients: const <IngredientItem>[],
    tables: const <DiningTable>[],
    staff: const <StaffMember>[
      StaffMember(id: 'st1', name: 'บอส', role: 'owner', pin: '1111'),
    ],
    payments: const <PaymentMethod>[
      PaymentMethod(id: 'pm-cash', name: 'เงินสด', type: 'cash'),
      PaymentMethod(id: 'pm-qr', name: 'พร้อมเพย์ QR', type: 'qr'),
    ],
    expenseTypes: const <ExpenseType>[],
    fixedCosts: const <FixedCostItem>[],
  );
  seedBusinessTemplateInState(state, BusinessType.drinkStall, asSample: true);
  openShift(state, staffId: 'st1', floatAmount: 100000, now: now);
  return MockPosRepository.fromState(state, sessionStaffId: 'st1');
}

int _countGridColumns(WidgetTester tester, Finder itemFinder) {
  final rects = itemFinder
      .evaluate()
      .map((e) => tester.getTopLeft(find.byWidget(e.widget)))
      .toList();
  if (rects.isEmpty) return 0;
  final firstRowY = rects.first.dy;
  return rects.where((o) => (o.dy - firstRowY).abs() < 2.0).length;
}

void main() {
  final fixedNow = DateTime(2026, 11, 4, 18);

  group('PosPage & PosCartPanel responsive layout & touch targets', () {
    testWidgets('iPad landscape (1024x768) uses compact cart (320-336px), '
        '3 product columns, and >= 44/52px touch targets', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = _buildDrinkStallRepo(fixedNow);
      final cubit = QuickPosCubit(repo, now: fixedNow);
      addTearDown(cubit.close);
      cubit.addItem(repo.state.addons.first, qty: 2);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: PosPage(repo: repo, now: fixedNow),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Add item through UI so the page's internal QuickPosCubit has cart items
      await tester.tap(find.byKey(const ValueKey('pos-product-a-water')));
      await tester.pumpAndSettle();

      final cartSize = tester.getSize(find.byType(PosCartPanel));
      expect(cartSize.width, inInclusiveRange(320.0, 336.0));
      expect(cartSize.width, AppDimensions.posCartCompactW);

      final cols = _countGridColumns(
        tester,
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('pos-product-'),
        ),
      );
      expect(cols, 3);

      // Touch target verification
      expect(
        tester.getSize(find.byKey(const ValueKey('pos-cat-all'))).height,
        greaterThanOrEqualTo(AppDimensions.tap),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('pos-clear-cart-btn'))).height,
        greaterThanOrEqualTo(AppDimensions.tap),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('cart-qty-dec-0'))).height,
        greaterThanOrEqualTo(AppDimensions.tap),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('cart-qty-inc-0'))).height,
        greaterThanOrEqualTo(AppDimensions.tap),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('cart-remove-0'))).height,
        greaterThanOrEqualTo(AppDimensions.tap),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('pos-checkout-btn'))).height,
        greaterThanOrEqualTo(AppDimensions.btnLgH),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'Desktop (1280x800) keeps 370px cart panel and 4 product columns',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildDrinkStallRepo(fixedNow);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: Scaffold(
              body: PosPage(repo: repo, now: fixedNow),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final cartSize = tester.getSize(find.byType(PosCartPanel));
        expect(cartSize.width, AppDimensions.posCartW);

        final cols = _countGridColumns(
          tester,
          find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('pos-product-'),
          ),
        );
        expect(cols, 4);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Mobile (390x844) uses 2 columns, >= 44/52px bottom bar buttons, and 0 overflow in cart sheet',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildDrinkStallRepo(fixedNow);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: Scaffold(
              body: PosPage(repo: repo, now: fixedNow),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('pos-product-a-water')));
        await tester.pumpAndSettle();

        final cols = _countGridColumns(
          tester,
          find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith('pos-product-'),
          ),
        );
        expect(cols, 2);

        expect(
          tester
              .getSize(find.byKey(const ValueKey('pos-mobile-open-cart-btn')))
              .height,
          greaterThanOrEqualTo(AppDimensions.tap),
        );
        expect(
          tester
              .getSize(find.byKey(const ValueKey('pos-mobile-checkout-btn')))
              .height,
          greaterThanOrEqualTo(AppDimensions.btnLgH),
        );

        await tester.tap(
          find.byKey(const ValueKey('pos-mobile-open-cart-btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('pos-mobile-cart-sheet')),
          findsOneWidget,
        );
        expect(
          tester.getSize(find.byKey(const ValueKey('cart-qty-inc-0'))).height,
          greaterThanOrEqualTo(AppDimensions.tap),
        );
        expect(
          tester.getSize(find.byKey(const ValueKey('pos-checkout-btn'))).height,
          greaterThanOrEqualTo(AppDimensions.btnLgH),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Zero overflow audit on Mobile (390x844) & '
      'iPad Portrait (768x1024)', () {
    const viewports = <(String, Size)>[
      ('mobile 390x844', Size(390, 844)),
      ('ipad portrait 768x1024', Size(768, 1024)),
    ];

    for (final (label, size) in viewports) {
      testWidgets('OwnerShopStep + archive dialog has 0 overflow on $label', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final session = _FakeSession(const <OwnedShop>[
          OwnedShop(
            id: 's1',
            name: 'ร้านหมูกระทะชื่อยาวมากๆ สาขาสยามสแควร์วัน',
            businessType: BusinessType.buffetQr,
          ),
          OwnedShop(
            id: 's2',
            name: 'ชาไทยหน้ามอ',
            businessType: BusinessType.drinkStall,
          ),
        ]);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: OnboardingShell(
              child: OwnerShopStep(session: session, onPaired: (_) {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey('archive-shop-btn-s1')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('archive-shop-dialog')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('SwitchShopDialog has 0 overflow on $label', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: Scaffold(
              body: SwitchShopDialog(
                owners: const <StaffMember>[
                  StaffMember(
                    id: 'o1',
                    name: 'พี่ต้อม เจ้าของร้าน',
                    role: 'owner',
                    pin: '1111',
                  ),
                ],
                onVerifyOwnerPin: (_, _) async => PinSignInResult.invalid,
                onSwitchShop: () async {},
                onLeaveWithOwnerSignOut: () async {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('SetupTemplateImportCard has 0 overflow on $label', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _loadFullMockRepo(fixedNow);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(AppDimensions.space4),
                child: SetupTemplateImportCard(
                  posState: repo.state,
                  onImportTemplate:
                      ({
                        required businessType,
                        required includeAddons,
                        required includePackages,
                        required includeTables,
                        required includeQrMenu,
                      }) async => <String, int>{
                        'packages': 2,
                        'addons': 3,
                        'tables': 0,
                        'qr_menu_items': 0,
                        'skipped': 0,
                      },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('PosPage has 0 overflow on $label', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildDrinkStallRepo(fixedNow);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: Scaffold(
              body: PosPage(repo: repo, now: fixedNow),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('DashboardPage has 0 overflow on $label', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _loadFullMockRepo(fixedNow);

        await tester.pumpWidget(
          KepTohApp(
            repository: repo,
            now: fixedNow,
            initialLocation: '/dashboard',
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('dashboard-today-open-banner')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('BillsPage + filter drawer has 0 overflow on $label', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _loadFullMockRepo(fixedNow);

        await tester.pumpWidget(
          KepTohApp(repository: repo, now: fixedNow, initialLocation: '/bills'),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const ValueKey('bills-filter-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('bills-filter-drawer')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('ReportsPage (drink_stall) has 0 overflow and responsive '
          'pinned col on $label', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildDrinkStallRepo(fixedNow)
          ..update((s) {
            sellCounterInState(
              s,
              billId: 'b-rep-1',
              items: const <CounterCartItem>[
                CounterCartItem(
                  addonId: 'a-tea',
                  addonName: 'ชาไทยโบราณสูตรเข้มข้นพิเศษ',
                  basePrice: 4500,
                  cost: 1500,
                  qty: 2,
                ),
              ],
              methodId: 'pm-cash',
              received: 10000,
              at: fixedNow,
            );
          });

        await tester.pumpWidget(
          KepTohApp(
            repository: repo,
            now: fixedNow,
            initialLocation: '/reports',
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('daily-report-table')),
          findsOneWidget,
        );
        final pinnedW = tester
            .getSize(find.byKey(const ValueKey('daily-report-pinned-col')))
            .width;
        expect(pinnedW, size.width <= 500 ? 132.0 : 200.0);

        expect(find.text('ต้นทุนสินค้า'), findsWidgets);
        expect(find.text('กำไรสุทธิ'), findsOneWidget);
        expect(find.text('หัว'), findsNothing);
        expect(find.text('บุฟเฟต์'), findsNothing);
        expect(find.text('Food cost'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets(
        'ReportsPage (buffet with unclosed today) has 0 overflow on $label',
        (tester) async {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final repo = _loadFullMockRepo(fixedNow);

          await tester.pumpWidget(
            KepTohApp(
              repository: repo,
              now: fixedNow,
              initialLocation: '/reports',
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.byKey(const ValueKey('daily-report-table')),
            findsOneWidget,
          );
          final pinnedW = tester
              .getSize(find.byKey(const ValueKey('daily-report-pinned-col')))
              .width;
          expect(pinnedW, size.width <= 500 ? 132.0 : 200.0);
          expect(find.text('Food cost'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
