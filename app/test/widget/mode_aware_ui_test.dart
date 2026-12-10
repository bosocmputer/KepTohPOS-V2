import 'package:app/app.dart';
import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:app/features/auth/presentation/widgets/login_hero_panel.dart';
import 'package:app/features/pos/presentation/widgets/pos_success_modal.dart';
import 'package:app/features/sale/presentation/widgets/receipt_card.dart';
import 'package:app/features/setup/presentation/pages/setup_page.dart';
import 'package:app/features/setup/presentation/widgets/setup_shop_form_parts.dart';
import 'package:app/features/stock/presentation/bloc/stock_count_bloc.dart';
import 'package:app/features/stock/presentation/widgets/stock_count_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

PosState _buildNonBuffetState({
  required BusinessType businessType,
  required DateTime now,
  bool generalPosUseTables = false,
  bool withSale = true,
  List<IngredientItem> ingredients = const <IngredientItem>[],
}) {
  final dayKey = dkey(now);
  final state = PosState(
    startDate: dayKey,
    shop: ShopConfig(
      name: businessType == BusinessType.drinkStall
          ? 'ร้านชานมหน้าปากซอย'
          : 'ร้านตามสั่งคุณยาย',
      businessType: businessType,
      generalPosUseTables: generalPosUseTables,
    ),
    packages: const <PackageItem>[],
    addons: <AddonItem>[
      AddonItem(
        id: 'ad-tea',
        name: 'ชาไทย',
        category: 'ชา',
        price: 4500,
        cost: 1500,
        stock: 30,
      ),
    ],
    suppliers: const <SupplierItem>[SupplierItem(id: 'sup1', name: 'ตลาดสด')],
    ingredients: ingredients,
    tables: const <DiningTable>[
      DiningTable(id: 't1', name: 'T01', seats: 4, zone: 'โซนหลัก'),
    ],
    staff: const <StaffMember>[
      StaffMember(id: 'st1', name: 'เจ้าของ', role: 'owner', pin: '1111'),
    ],
    payments: const <PaymentMethod>[
      PaymentMethod(id: 'pm-cash', name: 'เงินสด', type: 'cash'),
    ],
    expenseTypes: const <ExpenseType>[
      ExpenseType(id: 'et1', name: 'ค่าน้ำแข็ง'),
    ],
    fixedCosts: const <FixedCostItem>[
      FixedCostItem(id: 'fc1', name: 'ค่าเช่า', amount: 300000),
    ],
  );
  openShift(state, staffId: 'st1', floatAmount: 100000, now: now);
  if (withSale) {
    sellCounterInState(
      state,
      billId: 'b-mode-1',
      items: const <CounterCartItem>[
        CounterCartItem(
          addonId: 'ad-tea',
          addonName: 'ชาไทย',
          basePrice: 4500,
          cost: 1500,
          qty: 2,
          modifiers: <SelectedModifier>[
            SelectedModifier(
              groupId: 'mg1',
              groupName: 'ความหวาน',
              optionId: 'sw50',
              optionName: 'หวานน้อย (50%)',
            ),
            SelectedModifier(
              groupId: 'mg2',
              groupName: 'รูปแบบ',
              optionId: 'blend',
              optionName: 'ปั่น',
            ),
            SelectedModifier(
              groupId: 'mg3',
              groupName: 'ท็อปปิ้ง',
              optionId: 'pearl',
              optionName: 'ไข่มุก',
              priceDelta: 1000,
            ),
          ],
        ),
      ],
      methodId: 'pm-cash',
      received: 12000,
      discount: 1000,
      at: now,
    );
    state.expenses.add(
      ExpenseRecord(
        id: 'ex-mode-1',
        date: dayKey,
        at: now.toUtc().toIso8601String(),
        typeId: 'et1',
        amount: 500,
      ),
    );
  }
  return state;
}

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.build(brightness: Brightness.light),
  home: Scaffold(body: child),
);

void main() {
  final fixedNow = DateTime(2026, 11, 26, 12);

  group('/#/setup mode-aware tabs and labels', () {
    testWidgets('drink_stall hides packages & tables, renames addons to '
        '"เมนู / สินค้า", and falls back initialTab=packages to shop', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        _buildNonBuffetState(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
        ),
        sessionStaffId: 'st1',
      );
      await tester.pumpWidget(
        _wrap(SetupPage(repo: repo, initialTab: 'packages')),
      );
      await tester.pumpAndSettle();

      // Hidden buffet/table tabs and fallback to 'shop'
      expect(find.byKey(const ValueKey('setup-tab-packages')), findsNothing);
      expect(find.byKey(const ValueKey('setup-tab-tables')), findsNothing);
      expect(find.byKey(const ValueKey('setup-tab-qrMenu')), findsNothing);
      expect(
        find.byKey(const ValueKey('setup-mode-switcher-card')),
        findsOneWidget,
      );

      // Renamed addons tab
      final addonsTab = find.byKey(const ValueKey('setup-tab-addons'));
      expect(addonsTab, findsOneWidget);
      expect(
        find.descendant(of: addonsTab, matching: find.text('เมนู / สินค้า')),
        findsOneWidget,
      );
      expect(find.text('สินค้าขายเสริม'), findsNothing);

      // Open addons tab -> clean copy without buffet wording
      await tester.tap(addonsTab);
      await tester.pumpAndSettle();
      expect(find.text('เมนู / สินค้า'), findsWidgets);
      expect(find.text('เพิ่มเมนู / สินค้า'), findsOneWidget);
      expect(find.textContaining('คิดเงินเพิ่มนอกบุฟเฟต์'), findsNothing);
      expect(find.textContaining('สินค้าขายเสริม'), findsNothing);
    });

    testWidgets('general_pos hides packages, shows tables only when '
        'generalPosUseTables=true, and renames addons tab', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final noTablesRepo = MockPosRepository.fromState(
        _buildNonBuffetState(
          businessType: BusinessType.generalPos,
          now: fixedNow,
        ),
        sessionStaffId: 'st1',
      );
      await tester.pumpWidget(_wrap(SetupPage(repo: noTablesRepo)));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('setup-tab-packages')), findsNothing);
      expect(find.byKey(const ValueKey('setup-tab-tables')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('setup-tab-addons')),
          matching: find.text('เมนู / สินค้า'),
        ),
        findsOneWidget,
      );

      final withTablesRepo = MockPosRepository.fromState(
        _buildNonBuffetState(
          businessType: BusinessType.generalPos,
          generalPosUseTables: true,
          now: fixedNow,
        ),
        sessionStaffId: 'st1',
      );
      await tester.pumpWidget(
        _wrap(
          SetupPage(
            key: const ValueKey('setup-general-with-tables'),
            repo: withTablesRepo,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('setup-tab-packages')), findsNothing);
      expect(find.byKey(const ValueKey('setup-tab-tables')), findsOneWidget);
    });
  });

  group('/#/dashboard mode-aware metrics and banners', () {
    testWidgets('drink_stall shows sales/cost/profit Stat cards and hides '
        'buffet head metrics & stock-count banner', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        _buildNonBuffetState(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
        ),
        sessionStaffId: 'st1',
      );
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
        findsNothing,
      );
      expect(find.text('ไปนับของเหลือ'), findsNothing);
      expect(find.text('ต้นทุนวัตถุดิบต่อหัว'), findsNothing);
      expect(find.text('Food cost บุฟเฟต์'), findsNothing);
      expect(find.textContaining('0 หัว'), findsNothing);

      expect(find.text('ยอดขายรวม'), findsOneWidget);
      expect(find.text('จำนวนบิล'), findsOneWidget);
      expect(find.text('ต้นทุนสินค้า'), findsOneWidget);
      expect(find.text('กำไรขั้นต้น'), findsOneWidget);
      expect(find.text('กำไรสุทธิ (ประมาณ)'), findsOneWidget);
      expect(find.text('ยอดขายแยกตามเมนู / สินค้า'), findsOneWidget);
    });

    testWidgets('general_pos without ingredients hides stock-count banner even '
        'when today has 0 sales', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        _buildNonBuffetState(
          businessType: BusinessType.generalPos,
          now: fixedNow,
          withSale: false,
        ),
        sessionStaffId: 'st1',
      );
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
        findsNothing,
      );
      expect(find.text('ไปนับของเหลือ'), findsNothing);
      expect(find.text('ยอดขายรวม'), findsOneWidget);
    });
  });

  group('/#/bills & ReceiptCard mode-aware display', () {
    testWidgets('drink_stall hides buffet heads stat and receipt buffet '
        'metadata, while showing queueNo and modifier summary', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        _buildNonBuffetState(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
        ),
        sessionStaffId: 'st1',
      );
      await tester.pumpWidget(
        KepTohApp(repository: repo, now: fixedNow, initialLocation: '/bills'),
      );
      await tester.pumpAndSettle();

      final statsGroup = find.byKey(const ValueKey('bills-stats-group'));
      expect(
        find.descendant(of: statsGroup, matching: find.text('ลูกค้า (หัว)')),
        findsNothing,
      );

      // Tap bill row to inspect receipt copy
      await tester.tap(find.byKey(const ValueKey('bill-row-no-b-mode-1')));
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey('receipt-card'));
      expect(card, findsOneWidget);
      expect(
        find.descendant(of: card, matching: find.text('คิว #01')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.text('หวานน้อย (50%), ปั่น, ไข่มุก'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.textContaining('ผู้ใหญ่')),
        findsNothing,
      );
      expect(
        find.descendant(of: card, matching: find.text('ไม่จำกัดเวลา')),
        findsNothing,
      );
      expect(
        find.descendant(of: card, matching: find.textContaining('โต๊ะ')),
        findsNothing,
      );
    });

    testWidgets('general_pos ReceiptCard hides buffet metadata and queueNo', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final state = _buildNonBuffetState(
        businessType: BusinessType.generalPos,
        now: fixedNow,
      );
      final bill = state.sales.first;
      expect(bill.queueNo, isNull);

      await tester.pumpWidget(
        _wrap(
          SingleChildScrollView(
            child: ReceiptCard(shop: state.shop, bill: bill, isCopy: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('หวานน้อย (50%), ปั่น, ไข่มุก'), findsOneWidget);
      expect(find.textContaining('คิว #'), findsNothing);
      expect(find.textContaining('ผู้ใหญ่'), findsNothing);
      expect(find.text('ไม่จำกัดเวลา'), findsNothing);
      expect(find.textContaining('โต๊ะ'), findsNothing);
    });
  });

  group('/#/pos PosSuccessModal mode-aware queue button', () {
    testWidgets(
      'shows พิมพ์ใบคิวชง in drink_stall and hides it in general_pos',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final drinkState = _buildNonBuffetState(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
        );
        await tester.pumpWidget(
          _wrap(
            PosSuccessModal(
              shop: drinkState.shop,
              bill: drinkState.sales.first,
              onNextBill: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('pos-print-queue-btn')),
          findsOneWidget,
        );
        expect(find.text('พิมพ์ใบคิวชง'), findsOneWidget);
        expect(find.text('หวานน้อย (50%), ปั่น, ไข่มุก'), findsOneWidget);

        final generalState = _buildNonBuffetState(
          businessType: BusinessType.generalPos,
          now: fixedNow,
        );
        await tester.pumpWidget(
          _wrap(
            PosSuccessModal(
              shop: generalState.shop,
              bill: generalState.sales.first,
              onNextBill: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('pos-print-queue-btn')), findsNothing);
        expect(find.text('พิมพ์ใบคิวชง'), findsNothing);
        expect(
          find.byKey(const ValueKey('pos-print-receipt-btn')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('pos-next-bill-btn')), findsOneWidget);
      },
    );
  });

  group('/#/reports mode-aware stats, columns, and footer', () {
    testWidgets('drink_stall without ingredients hides buffet columns, shows '
        'ต้นทุนสินค้า + กำไรสุทธิ, and adapts seg & footer', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        _buildNonBuffetState(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
        ),
        sessionStaffId: 'st1',
      );
      await tester.pumpWidget(
        KepTohApp(repository: repo, now: fixedNow, initialLocation: '/reports'),
      );
      await tester.pumpAndSettle();

      final seg = find.byKey(const ValueKey('reports-col-mode-seg'));
      expect(
        find.descendant(of: seg, matching: find.text('กำไร & ต้นทุน')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: seg, matching: find.text('กำไร & Food cost')),
        findsNothing,
      );

      final stats = find.byKey(const ValueKey('reports-month-stats'));
      expect(
        find.descendant(of: stats, matching: find.text('1 บิล')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: stats, matching: find.textContaining('หัว')),
        findsNothing,
      );
      expect(
        find.descendant(of: stats, matching: find.text('ต้นทุนสินค้า')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: stats,
          matching: find.text('ตามต้นทุนต่อรายการในบิล'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: stats, matching: find.text('ต้นทุนวัตถุดิบ')),
        findsNothing,
      );
      expect(
        find.descendant(of: stats, matching: find.text('ซื้อของเข้า')),
        findsNothing,
      );

      final table = find.byKey(const ValueKey('daily-report-table'));
      expect(table, findsOneWidget);
      for (final col in const <String>[
        'บิล',
        'รวมขาย',
        'ต้นทุนสินค้า',
        'กำไรขั้นต้น',
        'ค่าใช้จ่าย',
        'กำไรสุทธิ',
      ]) {
        expect(
          find.descendant(of: table, matching: find.text(col)),
          findsOneWidget,
        );
      }
      for (final hiddenCol in const <String>[
        'หัว',
        'บุฟเฟต์',
        'ขายเสริม',
        'ซื้อเข้า',
        'ต้นทุนวัตถุดิบ',
        'ต้นทุนเครื่องดื่ม',
        'ต้นทุน/หัว',
        'Food cost',
      ]) {
        expect(
          find.descendant(of: table, matching: find.text(hiddenCol)),
          findsNothing,
        );
      }

      // Switch to profit mode
      await tester.tap(
        find.descendant(of: seg, matching: find.text('กำไร & ต้นทุน')),
      );
      await tester.pumpAndSettle();

      final profitTable = find.byKey(const ValueKey('daily-report-table'));
      expect(
        find.descendant(of: profitTable, matching: find.text('ต้นทุนสินค้า')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: profitTable, matching: find.text('กำไรสุทธิ')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: profitTable, matching: find.text('Food cost')),
        findsNothing,
      );

      expect(
        find.textContaining(
          'ต้นทุนสินค้าคำนวณจากต้นทุนต่อรายการที่บันทึกไว้ในบิล',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('ซื้อเข้า ≠ ต้นทุน'), findsNothing);
    });

    testWidgets('general_pos with ingredients combines product + ingredient '
        'cost in stat card and keeps ingredient columns', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final state = _buildNonBuffetState(
        businessType: BusinessType.generalPos,
        now: fixedNow,
        ingredients: const <IngredientItem>[
          IngredientItem(
            id: 'ing1',
            name: 'ใบชา',
            unit: 'กก.',
            supplierId: 'sup1',
            category: 'วัตถุดิบ',
            use: 0.1,
            lastCost: 10000,
            par: 2,
          ),
        ],
      );
      final dayKey = dkey(fixedNow);
      state.initialStock['ing1'] = const StockLot(qty: 5, cost: 10000);
      state.counts[dayKey] = const <String, double>{'ing1': 4};

      final repo = MockPosRepository.fromState(state, sessionStaffId: 'st1');
      await tester.pumpWidget(
        KepTohApp(repository: repo, now: fixedNow, initialLocation: '/reports'),
      );
      await tester.pumpAndSettle();

      final seg = find.byKey(const ValueKey('reports-col-mode-seg'));
      expect(
        find.descendant(of: seg, matching: find.text('กำไร & ต้นทุน')),
        findsOneWidget,
      );

      final stats = find.byKey(const ValueKey('reports-month-stats'));
      expect(
        find.descendant(of: stats, matching: find.text('ต้นทุนสินค้า')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: stats, matching: find.textContaining('วัตถุดิบ')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: stats, matching: find.text('ซื้อของเข้า')),
        findsOneWidget,
      );

      final table = find.byKey(const ValueKey('daily-report-table'));
      expect(
        find.descendant(of: table, matching: find.text('ต้นทุนสินค้า')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: table, matching: find.text('ต้นทุนวัตถุดิบ')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: table, matching: find.text('ซื้อเข้า')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: table, matching: find.text('Food cost')),
        findsNothing,
      );
      expect(find.textContaining('ซื้อเข้า ≠ ต้นทุน'), findsOneWidget);
    });

    testWidgets('buffetClassic keeps all buffet columns, stats, and labels', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final dayKey = dkey(fixedNow);
      final state = PosState(
        startDate: dayKey,
        shop: const ShopConfig(name: 'ร้านหมูกระทะบุฟเฟต์'),
        packages: const <PackageItem>[
          PackageItem(
            id: 'pk1',
            name: 'บุฟเฟต์มาตรฐาน',
            adultPrice: 29900,
            childPrice: 14900,
          ),
        ],
        addons: <AddonItem>[
          AddonItem(
            id: 'ad1',
            name: 'น้ำอัดลม',
            category: 'เครื่องดื่ม',
            price: 3500,
            cost: 1200,
            stock: 30,
          ),
        ],
        suppliers: const <SupplierItem>[
          SupplierItem(id: 'sup1', name: 'ตลาดสด'),
        ],
        ingredients: const <IngredientItem>[
          IngredientItem(
            id: 'ing1',
            name: 'หมูสามชั้น',
            unit: 'กก.',
            supplierId: 'sup1',
            category: 'เนื้อสัตว์',
            use: 0.2,
            lastCost: 15000,
            par: 5,
          ),
        ],
        tables: const <DiningTable>[
          DiningTable(id: 't1', name: 'T01', seats: 4, zone: 'โซนหลัก'),
        ],
        staff: const <StaffMember>[
          StaffMember(id: 'st1', name: 'เจ้าของ', role: 'owner', pin: '1111'),
        ],
        payments: const <PaymentMethod>[
          PaymentMethod(id: 'pm-cash', name: 'เงินสด', type: 'cash'),
        ],
        expenseTypes: const <ExpenseType>[
          ExpenseType(id: 'et1', name: 'ค่าน้ำแข็ง'),
        ],
        fixedCosts: const <FixedCostItem>[
          FixedCostItem(id: 'fc1', name: 'ค่าเช่า', amount: 300000),
        ],
      );
      state.initialStock['ing1'] = const StockLot(qty: 10, cost: 15000);
      openShift(state, staffId: 'st1', floatAmount: 100000, now: fixedNow);
      settle(
        state,
        state.tables.first,
        TableTotals(a: 2, ad: <String, int>{'ad1': 1}),
        state.staff.first,
        timing: 'before',
        pkgId: 'pk1',
        method: state.payments.first,
        received: 100000,
        billId: 'b-buf-1',
        now: fixedNow,
      );
      state.counts[dayKey] = const <String, double>{'ing1': 8};

      final repo = MockPosRepository.fromState(state, sessionStaffId: 'st1');
      await tester.pumpWidget(
        KepTohApp(repository: repo, now: fixedNow, initialLocation: '/reports'),
      );
      await tester.pumpAndSettle();

      final seg = find.byKey(const ValueKey('reports-col-mode-seg'));
      expect(
        find.descendant(of: seg, matching: find.text('กำไร & Food cost')),
        findsOneWidget,
      );

      final stats = find.byKey(const ValueKey('reports-month-stats'));
      expect(
        find.descendant(of: stats, matching: find.text('ต้นทุนวัตถุดิบ')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: stats, matching: find.text('ซื้อของเข้า')),
        findsOneWidget,
      );

      final table = find.byKey(const ValueKey('daily-report-table'));
      for (final col in const <String>[
        'บิล',
        'หัว',
        'บุฟเฟต์',
        'ขายเสริม',
        'รวมขาย',
        'ซื้อเข้า',
        'ต้นทุนวัตถุดิบ',
        'ต้นทุนเครื่องดื่ม',
        'กำไรขั้นต้น',
        'ค่าใช้จ่าย',
        'กำไรสุทธิ',
        'ต้นทุน/หัว',
        'Food cost',
      ]) {
        expect(
          find.descendant(of: table, matching: find.text(col)),
          findsOneWidget,
        );
      }
      expect(find.textContaining('ซื้อเข้า ≠ ต้นทุน'), findsOneWidget);
    });
  });

  group('Setup costing, shop panels & LoginHeroPanel mode awareness', () {
    testWidgets('drink_stall SetupCostingPanel hides childHeadWeight & buffet '
        'formula; SetupShopPanel hides payTiming/useTimer & previews drinks', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        _buildNonBuffetState(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
        ),
        sessionStaffId: 'st1',
      );
      await tester.pumpWidget(_wrap(SetupPage(repo: repo)));
      await tester.pumpAndSettle();

      // Shop tab hides table/buffet-only controls and shows drink preview bill
      expect(find.text('รูปแบบชำระเงินเริ่มต้น'), findsNothing);
      expect(
        find.text('แสดงตัวจับเวลาโต๊ะ (นาทีที่นั่งทาน / เตือน)'),
        findsNothing,
      );
      expect(find.textContaining('บุฟเฟต์หมูกระทะ'), findsNothing);
      expect(find.textContaining('ชาไทยเย็น'), findsOneWidget);

      // Switch to Costing tab -> hides สัดส่วนหัวเด็ก
      await tester.tap(find.byKey(const ValueKey('setup-tab-costing')));
      await tester.pumpAndSettle();
      expect(find.text('สัดส่วนหัวเด็ก'), findsNothing);
      expect(find.text('สัดส่วนหัวเด็ก (คิดต้นทุน/หัว)'), findsNothing);
      expect(find.textContaining('ทุนเครื่องดื่ม'), findsNothing);
      expect(find.textContaining('ต้นทุนสินค้า/วัตถุดิบ'), findsOneWidget);

      // buildShopPreviewBill returns mode-specific items
      final generalBill = buildShopPreviewBill(
        const ShopConfig(businessType: BusinessType.generalPos),
      );
      expect(generalBill.packageId, isEmpty);
      expect(
        generalBill.lines.any((l) => l.name.contains('ข้าวกะเพรา')),
        isTrue,
      );
    });

    testWidgets('buffet_classic keeps childHeadWeight, payTiming & useTimer', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        PosState(
          startDate: dkey(fixedNow),
          shop: const ShopConfig(name: 'ร้านบุฟเฟต์ทดสอบ'),
          packages: const <PackageItem>[],
          addons: const <AddonItem>[],
          suppliers: const <SupplierItem>[],
          ingredients: const <IngredientItem>[],
          tables: const <DiningTable>[],
          staff: const <StaffMember>[
            StaffMember(id: 'st1', name: 'เจ้าของ', role: 'owner', pin: '1111'),
          ],
          payments: const <PaymentMethod>[
            PaymentMethod(id: 'pm-cash', name: 'เงินสด', type: 'cash'),
          ],
          expenseTypes: const <ExpenseType>[],
          fixedCosts: const <FixedCostItem>[],
        ),
        sessionStaffId: 'st1',
      );
      await tester.pumpWidget(_wrap(SetupPage(repo: repo)));
      await tester.pumpAndSettle();

      expect(find.text('รูปแบบชำระเงินเริ่มต้น'), findsOneWidget);
      expect(
        find.text('แสดงตัวจับเวลาโต๊ะ (นาทีที่นั่งทาน / เตือน)'),
        findsOneWidget,
      );
      expect(find.textContaining('บุฟเฟต์หมูกระทะ'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('setup-tab-costing')));
      await tester.pumpAndSettle();
      expect(find.text('สัดส่วนหัวเด็ก'), findsOneWidget);
      expect(find.text('สัดส่วนหัวเด็ก (คิดต้นทุน/หัว)'), findsOneWidget);
      expect(find.textContaining('ทุนเครื่องดื่ม'), findsOneWidget);
    });

    testWidgets('LoginHeroPanel shows product cost metrics when non-buffet', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const summaryDay = LedgerDaySummary(
        date: '2026-11-26',
        closed: true,
        isToday: false,
        bills: 3,
        a: 0,
        c: 0,
        f: 0,
        heads: 0,
        headsW: 0,
        gross: 15000,
        net: 15000,
        buffetNet: 0,
        addonNet: 15000,
        addonCost: 4500,
        purchases: 0,
        expenses: 0,
        fixed: 0,
        ingCost: 0,
        profit: 10500,
        netProfit: 10500,
        costPerHead: null,
        foodPct: null,
        estItems: 0,
        rows: <IngredientDayRow>[],
      );

      await tester.pumpWidget(
        _wrap(
          const LoginHeroPanel(
            compact: true,
            state: AuthState(
              staff: <StaffMember>[
                StaffMember(
                  id: 'st1',
                  name: 'เจ้าของ',
                  role: 'owner',
                  pin: '1111',
                ),
              ],
              selectedStaffId: 'st1',
              isDemoData: false,
              lastClosedDay: summaryDay,
              heroProfitValue: 10500,
              useBuffetPackages: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ต้นทุนสินค้า'), findsOneWidget);
      expect(find.text('ต้นทุนต่อยอดขาย'), findsOneWidget);
      expect(find.text('30.0%'), findsOneWidget);
      expect(find.text('Food cost'), findsNothing);
    });

    testWidgets('StockCountTab mobile weekly hint adapts to drink_stall vs '
        'buffet_classic', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const weeklyIngs = <IngredientItem>[
        IngredientItem(
          id: 'ing-d',
          name: 'นมสด',
          unit: 'ลิตร',
          supplierId: 'sup1',
          category: 'วัตถุดิบ',
          use: 0,
          lastCost: 5000,
          par: 5,
        ),
        IngredientItem(
          id: 'ing-w',
          name: 'น้ำตาล',
          unit: 'กก.',
          supplierId: 'sup1',
          category: 'วัตถุดิบ',
          use: 0,
          lastCost: 3000,
          par: 2,
          countFreq: 'weekly',
        ),
      ];

      final drinkRepo = MockPosRepository.fromState(
        _buildNonBuffetState(
          businessType: BusinessType.drinkStall,
          now: fixedNow,
          ingredients: weeklyIngs,
          withSale: false,
        ),
        sessionStaffId: 'st1',
      );
      final drinkBloc = StockCountBloc(repository: drinkRepo, now: fixedNow);
      addTearDown(drinkBloc.close);
      await tester.pumpWidget(
        _wrap(
          BlocProvider<StockCountBloc>.value(
            value: drinkBloc,
            child: StockCountTab(staff: drinkRepo.state.staff.first),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('ระบบใช้ค่าประมาณจากสูตร BOM หรือยอดบิล'),
        findsOneWidget,
      );
      expect(
        find.textContaining('ระบบใช้ค่าประมาณจากอัตราใช้ต่อหัว'),
        findsNothing,
      );

      final buffetState = _buildNonBuffetState(
        businessType: BusinessType.buffetClassic,
        now: fixedNow,
        ingredients: weeklyIngs,
        withSale: false,
      );
      final buffetRepo = MockPosRepository.fromState(
        buffetState,
        sessionStaffId: 'st1',
      );
      final buffetBloc = StockCountBloc(repository: buffetRepo, now: fixedNow);
      addTearDown(buffetBloc.close);
      await tester.pumpWidget(
        _wrap(
          BlocProvider<StockCountBloc>.value(
            value: buffetBloc,
            child: StockCountTab(
              key: const ValueKey('buffet-stock-hint'),
              staff: buffetRepo.state.staff.first,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('ระบบใช้ค่าประมาณจากอัตราใช้ต่อหัว'),
        findsOneWidget,
      );
    });
  });
}
