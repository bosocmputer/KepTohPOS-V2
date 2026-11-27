import 'dart:io';

import 'package:app/app.dart';
import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/stock/presentation/bloc/stock_count_bloc.dart';
import 'package:app/features/stock/presentation/cubit/stock_cubit.dart';
import 'package:app/features/stock/presentation/pages/stock_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

MockPosRepository _buildCounterRepo({
  required BusinessType businessType,
  required DateTime now,
  String sessionStaffId = 'st1',
  List<IngredientItem> ingredients = const <IngredientItem>[],
}) {
  final state = PosState(
    startDate: dkey(now),
    shop: ShopConfig(
      name: businessType == BusinessType.drinkStall
          ? 'ร้านชานม'
          : 'ร้านขายปลีก',
      businessType: businessType,
    ),
    packages: const <PackageItem>[],
    addons: <AddonItem>[
      AddonItem(
        id: 'ad-1',
        name: 'ชาไทยเย็น',
        category: 'ชา',
        price: 4500,
        cost: 1234,
        stock: 20,
      ),
      AddonItem(
        id: 'ad-2',
        name: 'กาแฟดำ',
        category: 'กาแฟ',
        price: 5500,
        cost: 1800,
        stock: 5,
      ),
      AddonItem(
        id: 'ad-3',
        name: 'น้ำเปล่า',
        category: 'เครื่องดื่ม',
        price: 1500,
        cost: 400,
        stock: 0,
      ),
    ],
    suppliers: const <SupplierItem>[],
    ingredients: ingredients,
    tables: const <DiningTable>[],
    staff: const <StaffMember>[
      StaffMember(id: 'st1', name: 'เจ้าของ', role: 'owner', pin: '1111'),
      StaffMember(id: 'st2', name: 'ผู้จัดการ', role: 'manager', pin: '2222'),
      StaffMember(id: 'st3', name: 'แคชเชียร์', role: 'cashier', pin: '3333'),
    ],
    payments: const <PaymentMethod>[
      PaymentMethod(id: 'pm-cash', name: 'เงินสด', type: 'cash'),
    ],
    expenseTypes: const <ExpenseType>[
      ExpenseType(id: 'et1', name: 'ค่าน้ำแข็ง'),
    ],
    fixedCosts: const <FixedCostItem>[],
  );
  return MockPosRepository.fromState(state, sessionStaffId: sessionStaffId);
}

MockPosRepository _buildBuffetRepo(DateTime now, {String staffId = 'st1'}) {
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
    sessionStaffId: staffId,
  );
}

Widget _wrapStockPage({
  required PosRepository repo,
  required StockCubit cubit,
  required StockCountBloc countBloc,
  required StaffMember staff,
}) => MultiBlocProvider(
  providers: [
    BlocProvider<StockCubit>.value(value: cubit),
    BlocProvider<StockCountBloc>.value(value: countBloc),
  ],
  child: MaterialApp(
    theme: AppTheme.build(brightness: Brightness.light),
    home: Scaffold(body: StockPage(staff: staff)),
  ),
);

void main() {
  final fixedNow = DateTime(2026, 11, 27, 10);

  group('StockProductsTab & mode-aware /#/stock', () {
    testWidgets(
      'drinkStall with no ingredients defaults to สต็อกสินค้า + ค่าใช้จ่าย '
      'and hides buffet tabs & header date/balance controls',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildCounterRepo(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
        );
        await tester.pumpWidget(
          KepTohApp(repository: repo, now: fixedNow, initialLocation: '/stock'),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('shell-header')),
            matching: find.text('สต็อกสินค้า'),
          ),
          findsOneWidget,
        );
        expect(find.text('สต็อกสินค้า'), findsNWidgets(2));
        expect(find.text('ค่าใช้จ่าย'), findsOneWidget);
        expect(find.text('นับของเหลือ'), findsNothing);
        expect(find.text('ซื้อของ'), findsNothing);
        expect(find.text('คงเหลือ'), findsNothing);
        expect(find.byKey(const ValueKey('stock-date-dropdown')), findsNothing);
        expect(find.byKey(const ValueKey('stock-view-grid-btn')), findsNothing);
        expect(find.byKey(const ValueKey('stock-filter-btn')), findsNothing);

        // Stats cards
        expect(find.text('สินค้าทั้งหมด'), findsOneWidget);
        expect(find.text('ใกล้หมด (≤ 10)'), findsOneWidget);
        expect(find.text('หมดสต็อก'), findsOneWidget);
        expect(find.text('3 รายการ'), findsOneWidget);
        expect(find.text('1 รายการ'), findsNWidgets(2));

        // Product rows & status pills
        expect(find.text('ชาไทยเย็น'), findsOneWidget);
        expect(find.text('เหลือ 20'), findsOneWidget);
        expect(find.text('เหลือ 5'), findsOneWidget);
        expect(find.text('หมด'), findsNWidgets(2)); // chip + pill

        // Switching to ค่าใช้จ่าย shows date dropdown again
        await tester.tap(find.text('ค่าใช้จ่าย'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('stock-date-dropdown')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'generalPos with no ingredients also opens directly to สต็อกสินค้า',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildCounterRepo(
          businessType: BusinessType.generalPos,
          now: fixedNow,
        );
        await tester.pumpWidget(
          KepTohApp(repository: repo, now: fixedNow, initialLocation: '/stock'),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('shell-header')),
            matching: find.text('สต็อกสินค้า'),
          ),
          findsOneWidget,
        );
        expect(find.text('สต็อกสินค้า'), findsNWidgets(2));
        expect(find.text('ค่าใช้จ่าย'), findsOneWidget);
        expect(find.text('นับของเหลือ'), findsNothing);
        expect(
          find.byKey(const ValueKey('stock-products-search')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'buffetClassic keeps all 4 ingredient tabs and appends สต็อกสินค้า',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildBuffetRepo(fixedNow);
        await tester.pumpWidget(
          KepTohApp(repository: repo, now: fixedNow, initialLocation: '/stock'),
        );
        await tester.pumpAndSettle();

        expect(find.text('นับของเหลือ'), findsOneWidget);
        expect(find.text('ซื้อของ'), findsOneWidget);
        expect(find.text('ค่าใช้จ่าย'), findsOneWidget);
        expect(find.text('คงเหลือ'), findsOneWidget);
        expect(find.text('สต็อกสินค้า'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('shell-header')),
            matching: find.text('สต็อกวัตถุดิบ'),
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('stock-date-dropdown')),
          findsOneWidget,
        );

        await tester.tap(find.text('สต็อกสินค้า'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('stock-date-dropdown')), findsNothing);
        expect(
          find.byKey(const ValueKey('stock-products-search')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'owner can + รับเข้า via quick button (+24) and ปรับยอด with note',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildCounterRepo(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
        );
        final cubit = StockCubit(repo, now: fixedNow);
        final countBloc = StockCountBloc(repository: repo, now: fixedNow);
        addTearDown(cubit.close);
        addTearDown(countBloc.close);

        await tester.pumpWidget(
          _wrapStockPage(
            repo: repo,
            cubit: cubit,
            countBloc: countBloc,
            staff: repo.currentStaff!,
          ),
        );
        await tester.pumpAndSettle();

        // + รับเข้า on ad-2 (stock 5) with quick +24 -> 29
        await tester.tap(find.byKey(const ValueKey('addon-stock-add-ad-2')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('addon-stock-modal')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('addon-stock-quick-24')));
        await tester.pumpAndSettle();
        expect(find.text('5 ➔ 29 ชิ้น'), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('addon-stock-note-input')),
          'รับเข้าบ่าย',
        );
        await tester.tap(find.byKey(const ValueKey('addon-stock-save-btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('addon-stock-modal')), findsNothing);
        expect(repo.state.addons.firstWhere((a) => a.id == 'ad-2').stock, 29);
        expect(find.text('เหลือ 29'), findsOneWidget);

        // ปรับยอด on ad-1 (stock 20) -> 0
        await tester.tap(find.byKey(const ValueKey('addon-stock-set-ad-1')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('addon-stock-qty-input')),
          '0',
        );
        await tester.pumpAndSettle();
        expect(find.text('20 ➔ 0 ชิ้น'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('addon-stock-save-btn')));
        await tester.pumpAndSettle();

        expect(repo.state.addons.firstWhere((a) => a.id == 'ad-1').stock, 0);
      },
    );

    testWidgets(
      'filters by search query, status chips, and category dropdown',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildCounterRepo(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
        );
        final cubit = StockCubit(repo, now: fixedNow);
        final countBloc = StockCountBloc(repository: repo, now: fixedNow);
        addTearDown(cubit.close);
        addTearDown(countBloc.close);

        await tester.pumpWidget(
          _wrapStockPage(
            repo: repo,
            cubit: cubit,
            countBloc: countBloc,
            staff: repo.currentStaff!,
          ),
        );
        await tester.pumpAndSettle();

        // Filter: ใกล้หมด -> only กาแฟดำ (5)
        await tester.tap(
          find.byKey(const ValueKey('stock-products-filter-low')),
        );
        await tester.pumpAndSettle();
        expect(find.text('กาแฟดำ'), findsOneWidget);
        expect(find.text('ชาไทยเย็น'), findsNothing);
        expect(find.text('น้ำเปล่า'), findsNothing);

        // Filter: หมด -> only น้ำเปล่า (0)
        await tester.tap(
          find.byKey(const ValueKey('stock-products-filter-out')),
        );
        await tester.pumpAndSettle();
        expect(find.text('น้ำเปล่า'), findsOneWidget);
        expect(find.text('กาแฟดำ'), findsNothing);

        // Back to ทั้งหมด + search
        await tester.tap(
          find.byKey(const ValueKey('stock-products-filter-all')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('stock-products-search')),
          'ชาไทย',
        );
        await tester.pumpAndSettle();
        expect(find.text('ชาไทยเย็น'), findsOneWidget);
        expect(find.text('กาแฟดำ'), findsNothing);

        // Clear search and test category dropdown
        await tester.enterText(
          find.byKey(const ValueKey('stock-products-search')),
          '',
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('stock-products-category-dropdown')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(CompositedTransformFollower),
            matching: find.text('กาแฟ'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('กาแฟดำ'), findsOneWidget);
        expect(find.text('ชาไทยเย็น'), findsNothing);
      },
    );

    testWidgets('cashier hides adjust buttons and never sees addon cost', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = _buildCounterRepo(
        businessType: BusinessType.drinkStall,
        now: fixedNow,
        sessionStaffId: 'st3',
      );
      final cubit = StockCubit(repo, now: fixedNow);
      final countBloc = StockCountBloc(repository: repo, now: fixedNow);
      addTearDown(cubit.close);
      addTearDown(countBloc.close);

      await tester.pumpWidget(
        _wrapStockPage(
          repo: repo,
          cubit: cubit,
          countBloc: countBloc,
          staff: repo.currentStaff!,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('+ รับเข้า'), findsNothing);
      expect(find.text('ปรับยอด'), findsNothing);
      expect(find.textContaining('12.34'), findsNothing);
      expect(find.text('ชาไทยเย็น'), findsOneWidget);
    });

    testWidgets(
      'renders cleanly with 0 overflow at mobile 390x844 including modal',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildCounterRepo(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
        );
        await tester.pumpWidget(
          KepTohApp(repository: repo, now: fixedNow, initialLocation: '/stock'),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('ชาไทยเย็น'), findsOneWidget);

        // Verify touch target >= 44px on action buttons
        final addBtnSize = tester.getSize(
          find.byKey(const ValueKey('addon-stock-add-ad-1')),
        );
        final setBtnSize = tester.getSize(
          find.byKey(const ValueKey('addon-stock-set-ad-1')),
        );
        expect(addBtnSize.height, greaterThanOrEqualTo(44));
        expect(setBtnSize.height, greaterThanOrEqualTo(44));

        // Open modal on mobile and verify 0 overflow
        await tester.tap(find.byKey(const ValueKey('addon-stock-add-ad-1')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('addon-stock-modal')), findsOneWidget);
      },
    );
  });
}
