import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/sale/presentation/pages/sale_page.dart';
import 'package:app/features/tables/presentation/pages/tables_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

PosState _buildGeneralTablesState(DateTime now) {
  final dayKey = dkey(now);
  final state = PosState(
    startDate: dayKey,
    shop: const ShopConfig(
      name: 'ร้านอาหารตามสั่งโต๊ะ',
      businessType: BusinessType.generalPos,
      generalPosUseTables: true,
      payTiming: 'after',
    ),
    packages: const <PackageItem>[],
    addons: <AddonItem>[
      AddonItem(
        id: 'ad-none',
        name: 'ข้าวกะเพราหมูสับ',
        category: 'อาหารจานเดียว',
        price: 6000,
        cost: 2500,
        stock: 0,
        stockMode: 'none',
      ),
      AddonItem(
        id: 'ad-recipe',
        name: 'ชาไทย',
        category: 'เครื่องดื่ม',
        price: 4500,
        cost: 1200,
        stock: 0,
        stockMode: 'recipe',
      ),
      AddonItem(
        id: 'ad-tracked',
        name: 'น้ำเปล่า',
        category: 'เครื่องดื่ม',
        price: 1500,
        cost: 500,
        stock: 5,
      ),
    ],
    suppliers: const <SupplierItem>[SupplierItem(id: 'sup1', name: 'ตลาด')],
    ingredients: const <IngredientItem>[
      IngredientItem(
        id: 'ing-tea',
        name: 'ผงชาไทย',
        unit: 'กก.',
        lastCost: 22000,
        par: 1,
        supplierId: 'sup1',
        category: 'วัตถุดิบ',
        use: 0,
      ),
    ],
    addonRecipes: const <AddonRecipeItem>[
      AddonRecipeItem(
        id: 'rec-tea',
        addonId: 'ad-recipe',
        ingredientId: 'ing-tea',
        qty: 0.05,
      ),
    ],
    purchases: <PurchaseRecord>[
      PurchaseRecord(
        id: 'po-tea',
        date: dayKey,
        at: now.toIso8601String(),
        supplierId: 'sup1',
        lines: const <PurchaseLine>[
          PurchaseLine(ingId: 'ing-tea', qty: 1, total: 30000),
        ],
      ),
    ],
    tables: const <DiningTable>[
      DiningTable(id: 't1', name: 'T01', seats: 4, zone: 'โซนหลัก'),
      DiningTable(id: 't2', name: 'T02', seats: 4, zone: 'โซนหลัก'),
    ],
    staff: const <StaffMember>[
      StaffMember(id: 'st-owner', name: 'เจ้าของ', role: 'owner', pin: '1111'),
    ],
    payments: const <PaymentMethod>[
      PaymentMethod(id: 'pm-cash', name: 'เงินสด', type: 'cash'),
    ],
    expenseTypes: const <ExpenseType>[],
    fixedCosts: const <FixedCostItem>[],
  );
  openShift(state, staffId: 'st-owner', floatAmount: 100000, now: now);
  return state;
}

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.build(brightness: Brightness.light),
  home: Scaffold(body: child),
);

void main() {
  final fixedNow = DateTime(2026, 12, 10, 12);

  group('general_pos table-map mode without buffet packages', () {
    test('SaleBloc full table lifecycle works with empty packages and '
        'none/recipe/tracked stock modes', () async {
      final repo = MockPosRepository.fromState(
        _buildGeneralTablesState(fixedNow),
      );
      final staff = repo.state.staff.first;
      final bloc = SaleBloc(repo, initialTableId: 't1', now: fixedNow);
      addTearDown(bloc.close);

      expect(bloc.state.isBuffet, isFalse);
      expect(bloc.state.activePackage, isNull);
      expect(bloc.state.a, 0);
      expect(bloc.state.c, 0);
      expect(bloc.state.f, 0);
      expect(bloc.state.categories.contains('แพ็กเกจ'), isFalse);
      expect(bloc.state.categories, <String>['อาหารจานเดียว', 'เครื่องดื่ม']);
      expect(bloc.state.canSend, isFalse);
      expect(bloc.state.canPay, isFalse);

      // stockMode == 'none' with stock == 0 must not clamp qty to 0
      bloc
        ..add(const SaleAddonIncremented('ad-none'))
        ..add(const SaleAddonIncremented('ad-recipe'))
        ..add(const SaleAddonQtyChanged(addonId: 'ad-tracked', qty: 99));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(bloc.state.ad['ad-none'], 1);
      expect(bloc.state.ad['ad-recipe'], 1);
      // stockMode == 'tracked' clamps at stock=5
      expect(bloc.state.ad['ad-tracked'], 5);
      expect(bloc.state.canSend, isTrue);
      expect(bloc.state.canPay, isTrue);

      bloc.add(SaleRoundSent(staff: staff, now: fixedNow));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final open = repo.state.openTables['t1'];
      expect(open, isNotNull);
      expect(open!.packageId, '');
      expect(open.heads.a + open.heads.c + open.heads.f, 0);
      expect(
        repo.state.addons.firstWhere((a) => a.id == 'ad-tracked').stock,
        0,
      );

      // Adjust sent tracked item restores stock
      bloc.add(
        SaleSentItemAdjusted(
          kind: 'addon',
          key: 'ad-tracked',
          qty: 3,
          reason: 'ลดจำนวน',
          staff: staff,
          now: fixedNow,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        repo.state.addons.firstWhere((a) => a.id == 'ad-tracked').stock,
        3,
      );

      // Settle table bill without buffet package
      // Total: 6000 (none) + 4500 (recipe) + 2*1500 (tracked) = 13500
      bloc.add(const SalePaymentStepChanged('pay'));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bloc.state.step, 'pay');
      expect(bloc.state.payOrder.total, 13500);
      expect(bloc.state.canConfirmPayment, isTrue);

      bloc.add(SalePaymentSubmitted(staff: staff, billId: 'b-gp-t1'));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final bill = repo.state.sales.where((b) => b.id == 'b-gp-t1').firstOrNull;
      expect(bill, isNotNull);
      expect(bill!.packageId, '');
      expect(bill.tableId, 't1');
      expect(bill.heads.a + bill.heads.c + bill.heads.f, 0);
      expect(bill.total, 13500);
      expect(bill.lines.every((l) => l.type == 'addon'), isTrue);
      final teaLine = bill.lines.firstWhere((l) => l.id == 'ad-recipe');
      expect(teaLine.costSource, 'recipe');
      expect(teaLine.cost, 1500); // 0.05 * 30000 from latest purchase

      // Close table
      expect(bloc.state.due, 0);
      bloc.add(const SaleTableClosed());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repo.state.openTables.containsKey('t1'), isFalse);
    });

    test('seedBusinessTemplateInState seeds T01-T08 only when '
        'generalPosUseTables is true', () {
      final offState = PosState(
        startDate: dkey(fixedNow),
        shop: const ShopConfig(
          name: 'Off',
          businessType: BusinessType.generalPos,
        ),
        packages: <PackageItem>[],
        addons: <AddonItem>[],
        suppliers: <SupplierItem>[],
        ingredients: <IngredientItem>[],
        tables: <DiningTable>[],
        staff: <StaffMember>[],
        payments: <PaymentMethod>[],
        expenseTypes: <ExpenseType>[],
        fixedCosts: <FixedCostItem>[],
      );
      final offRes = seedBusinessTemplateInState(
        offState,
        BusinessType.generalPos,
      );
      expect(offRes['tables'], 0);
      expect(offState.tables, isEmpty);

      final onState = PosState(
        startDate: dkey(fixedNow),
        shop: const ShopConfig(
          name: 'On',
          businessType: BusinessType.generalPos,
          generalPosUseTables: true,
        ),
        packages: <PackageItem>[],
        addons: <AddonItem>[],
        suppliers: <SupplierItem>[],
        ingredients: <IngredientItem>[],
        tables: <DiningTable>[],
        staff: <StaffMember>[],
        payments: <PaymentMethod>[],
        expenseTypes: <ExpenseType>[],
        fixedCosts: <FixedCostItem>[],
      );
      final onRes = seedBusinessTemplateInState(
        onState,
        BusinessType.generalPos,
      );
      expect(onRes['tables'], 8);
      expect(onState.tables, hasLength(8));
      expect(onState.tables.first.name, 'T01');
    });

    testWidgets('TablesPage and SalePage hide buffet heads/packages in '
        'generalPosUseTables mode', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        _buildGeneralTablesState(fixedNow),
      );
      await repo.sendOrderRound(
        table: repo.state.tables.first,
        cart: TableTotals(ad: <String, int>{'ad-none': 2}),
        staff: repo.state.staff.first,
        timing: 'after',
        packageId: '',
        notes: '',
        now: fixedNow,
      );

      await tester.pumpWidget(
        _wrap(
          BlocProvider<TablesCubit>(
            create: (_) => TablesCubit(repo, now: fixedNow),
            child: TablesPage(onSelectTable: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('โต๊ะที่เปิดอยู่'), findsOneWidget);
      expect(find.text('รอเช็กบิล 1 โต๊ะ'), findsOneWidget);
      expect(find.text('2 รายการ'), findsOneWidget);
      expect(find.text('0 คน'), findsNothing);
      expect(find.text('ลูกค้าในร้านตอนนี้'), findsNothing);

      // Render SalePage for T01
      await tester.pumpWidget(
        _wrap(
          BlocProvider<SaleBloc>(
            create: (_) => SaleBloc(repo, initialTableId: 't1', now: fixedNow),
            child: SalePage(
              staff: repo.state.staff.first,
              onBackToTables: () {},
              onSelectTable: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('people-stepper-a')), findsNothing);
      expect(find.text('แพ็กเกจ'), findsNothing);
      expect(find.text('2 รายการที่สั่ง'), findsOneWidget);
      expect(find.text('0 คน'), findsNothing);

      // ReceiptCard & TableSummaryCard hide buffet heads for generalPos table
      final bill = BillRecord(
        id: 'b1',
        no: 'B-001',
        date: dkey(fixedNow),
        at: fixedNow.toIso8601String(),
        tableId: 't1',
        tableName: 'T01',
        staffId: 'st-owner',
        staffName: 'เจ้าของ',
        packageId: '',
        lines: const <OrderLineItem>[
          OrderLineItem(
            type: 'addon',
            id: 'ad-none',
            name: 'ข้าวกะเพราหมูสับ',
            qty: 2,
            price: 6000,
          ),
        ],
        subtotal: 12000,
        service: 0,
        vat: 0,
        rounding: 0,
        total: 12000,
        heads: HeadsCount(),
        methodId: 'pm-cash',
        methodName: 'เงินสด',
        methodType: 'cash',
        received: 12000,
        change: 0,
      );
      await tester.pumpWidget(
        _wrap(ReceiptCard(shop: repo.state.shop, bill: bill)),
      );
      await tester.pumpAndSettle();
      expect(find.text('โต๊ะ T01'), findsOneWidget);
      expect(find.textContaining('ผู้ใหญ่ 0'), findsNothing);

      final summary = TableSummarySlip(
        tableId: 't1',
        tableName: 'T01',
        openedAt: fixedNow.toIso8601String(),
        eatUntil: null,
        timeLimitMin: 0,
        timer: const TableTimerStatus(
          mins: 15,
          limit: 0,
          late: false,
          text: 'นั่งมา 15 น.',
        ),
        heads: HeadsCount(),
        bills: <BillRecord>[bill],
        mergedLines: bill.lines,
        subtotal: 12000,
        service: 0,
        vat: 0,
        rounding: 0,
        total: 12000,
        voidedCount: 0,
      );
      await tester.pumpWidget(
        _wrap(
          SingleChildScrollView(
            child: TableSummaryCard(shop: repo.state.shop, summary: summary),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('table-summary-heads')), findsNothing);
      expect(find.textContaining('ผู้ใหญ่ 0'), findsNothing);
    });
  });
}
