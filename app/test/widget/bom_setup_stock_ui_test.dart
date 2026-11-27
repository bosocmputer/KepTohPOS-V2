import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:app/features/reports/presentation/pages/reports_page.dart';
import 'package:app/features/setup/presentation/pages/setup_page.dart';
import 'package:app/features/stock/presentation/bloc/stock_count_bloc.dart';
import 'package:app/features/stock/presentation/cubit/stock_cubit.dart';
import 'package:app/features/stock/presentation/pages/stock_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

PosState _buildBomTestState({
  bool includeRecipes = true,
  bool emptyTeaRecipe = false,
}) => PosState(
  startDate: '2026-11-27',
  shop: const ShopConfig(
    name: 'ร้านน้ำ BOM UI',
    businessType: BusinessType.drinkStall,
    vatRate: 0,
    fixedCostDivisor: 'calendar',
  ),
  packages: const <PackageItem>[],
  addons: <AddonItem>[
    AddonItem(
      id: 'ad-tea',
      name: 'ชาไทย',
      category: 'ชา',
      price: 4500,
      cost: 1500,
      stock: 50,
      stockMode: 'recipe',
      modifierGroups: const <ModifierGroup>[
        ModifierGroup(
          id: 'toppings',
          name: 'ท็อปปิ้ง',
          options: <ModifierOption>[
            ModifierOption(
              id: 'extra_shot',
              name: 'เพิ่มช็อต',
              priceDelta: 1000,
            ),
          ],
        ),
      ],
    ),
    AddonItem(
      id: 'ad-water',
      name: 'น้ำดื่มขวด',
      category: 'พร้อมขาย',
      price: 1500,
      cost: 600,
      stock: 20,
    ),
    AddonItem(
      id: 'ad-none',
      name: 'เมนูทำสด',
      category: 'ชา',
      price: 4000,
      cost: 1200,
      stock: 15,
      stockMode: 'none',
    ),
    AddonItem(
      id: 'ad-empty-recipe',
      name: 'เมนูสูตรว่าง',
      category: 'ชา',
      price: 3500,
      cost: 1100,
      stock: 10,
      stockMode: 'recipe',
    ),
  ],
  suppliers: const <SupplierItem>[],
  ingredients: const <IngredientItem>[
    IngredientItem(
      id: 'ing-tea',
      name: 'ผงชาไทย',
      unit: 'กก.',
      lastCost: 22000,
      par: 1,
      supplierId: '',
      category: 'วัตถุดิบ',
      use: 0,
    ),
    IngredientItem(
      id: 'ing-milk',
      name: 'นมสด',
      unit: 'ลิตร',
      lastCost: 5500,
      par: 5,
      supplierId: '',
      category: 'วัตถุดิบ',
      use: 0,
    ),
    IngredientItem(
      id: 'ing-coffee',
      name: 'เมล็ดกาแฟ',
      unit: 'กก.',
      lastCost: 45000,
      par: 1,
      supplierId: '',
      category: 'วัตถุดิบ',
      use: 0,
    ),
  ],
  initialStock: <String, StockLot>{
    'ing-tea': const StockLot(qty: 2, cost: 22000),
    'ing-milk': const StockLot(qty: 10, cost: 5500),
    'ing-coffee': const StockLot(qty: 2, cost: 45000),
  },
  addonRecipes: !includeRecipes
      ? const <AddonRecipeItem>[]
      : emptyTeaRecipe
      ? const <AddonRecipeItem>[]
      : const <AddonRecipeItem>[
          AddonRecipeItem(
            id: 'r1',
            addonId: 'ad-tea',
            ingredientId: 'ing-tea',
            qty: 0.025,
          ),
          AddonRecipeItem(
            id: 'r2',
            addonId: 'ad-tea',
            ingredientId: 'ing-milk',
            qty: 0.06,
          ),
          AddonRecipeItem(
            id: 'r3',
            addonId: 'ad-tea',
            modifierOptionId: 'extra_shot',
            ingredientId: 'ing-coffee',
            qty: 0.018,
          ),
        ],
  tables: const <DiningTable>[],
  staff: const <StaffMember>[
    StaffMember(id: 'st1', name: 'เจ้าของ', role: 'owner', pin: '1111'),
  ],
  payments: const <PaymentMethod>[
    PaymentMethod(id: 'pm-cash', name: 'เงินสด', type: 'cash'),
  ],
  expenseTypes: const <ExpenseType>[],
  fixedCosts: const <FixedCostItem>[],
);

Widget _wrapApp(Widget child) => MaterialApp(
  theme: AppTheme.build(brightness: Brightness.light),
  home: Scaffold(body: child),
);

void main() {
  final fixedNow = DateTime(2026, 11, 27, 12);

  group('Track D4 BOM Setup, Stock, Dashboard & Reports UI', () {
    testWidgets('Setup catalog pills, BOM recipe editor with unit helper, '
        'margin guard, and ingredient delete block', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        _buildBomTestState(emptyTeaRecipe: true),
        sessionStaffId: 'st1',
      );

      await tester.pumpWidget(
        _wrapApp(SetupPage(repo: repo, initialTab: 'addons')),
      );
      await tester.pumpAndSettle();

      // Missing recipe warning pills + non-tracked pill visible in catalog.
      expect(
        find.byKey(const ValueKey('addon-missing-recipe-ad-tea')),
        findsOneWidget,
      );
      expect(find.text('ยังไม่ผูกสูตร'), findsNWidgets(2));
      expect(find.text('ไม่ตัดสต็อก'), findsOneWidget);

      // Edit ชาไทย -> verify stock mode buttons & BOM editor appear.
      await tester.ensureVisible(find.bySemanticsLabel('แก้ไข ชาไทย'));
      await tester.tap(find.bySemanticsLabel('แก้ไข ชาไทย'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('setup-addon-stock-mode')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('setup-addon-recipe-section')),
        findsOneWidget,
      );
      // Initial stock input is hidden in recipe mode.
      expect(find.text('สต็อกเริ่มต้น'), findsNothing);

      // Add 1st recipe row: ผงชาไทย (base กก. -> defaults to กรัม).
      await tester.ensureVisible(
        find.byKey(const ValueKey('setup-recipe-add-row-btn')),
      );
      await tester.tap(find.byKey(const ValueKey('setup-recipe-add-row-btn')));
      await tester.pumpAndSettle();

      // Enter 500 กรัม first (0.5 กก. * 220 = 110 > 45) -> Margin Guard.
      await tester.enterText(
        find.byKey(const ValueKey('setup-recipe-qty-0')),
        '500',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('setup-recipe-negative-margin-warning')),
        findsOneWidget,
      );

      // Change back to 25 กรัม (0.025 กก. = 5.50 THB) -> Margin Guard clears.
      await tester.enterText(
        find.byKey(const ValueKey('setup-recipe-qty-0')),
        '25',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('setup-recipe-negative-margin-warning')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('setup-recipe-cost-preview')),
        findsOneWidget,
      );
      expect(find.textContaining('฿5.50'), findsOneWidget);

      // Switch unit dropdown to ขีด (1 ขีด = 0.1 กก.) with qty 1 -> 22.00 THB,
      // then switch back to กรัม and restore 25 -> 0.025 กก. saved.
      await tester.tap(find.byKey(const ValueKey('setup-recipe-unit-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ขีด').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('setup-recipe-qty-0')),
        '1',
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('฿22.00'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('setup-recipe-unit-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('กรัม').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('setup-recipe-qty-0')),
        '25',
      );
      await tester.pumpAndSettle();

      // Add 2nd row bound to modifier option extra_shot.
      await tester.ensureVisible(
        find.byKey(const ValueKey('setup-recipe-add-row-btn')),
      );
      await tester.tap(find.byKey(const ValueKey('setup-recipe-add-row-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('setup-recipe-opt-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ท็อปปิ้ง: เพิ่มช็อต').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('setup-recipe-qty-1')),
        '18',
      );
      await tester.pumpAndSettle();

      // Save modal -> persists both base + modifier rows into repository.
      await tester.ensureVisible(
        find.byKey(const ValueKey('setup-modal-save-btn')),
      );
      await tester.tap(find.byKey(const ValueKey('setup-modal-save-btn')));
      await tester.pumpAndSettle();

      final savedTeaRecipes = repo.state.addonRecipes
          .where((r) => r.addonId == 'ad-tea')
          .toList();
      expect(savedTeaRecipes.length, 2);
      expect(
        savedTeaRecipes.firstWhere((r) => r.modifierOptionId == '').qty,
        closeTo(0.025, 1e-6),
      );
      expect(
        savedTeaRecipes
            .firstWhere((r) => r.modifierOptionId == 'extra_shot')
            .qty,
        closeTo(0.018, 1e-6),
      );
      expect(find.text('ตัดตามสูตร (2)'), findsOneWidget);
      expect(find.textContaining('(สูตร)'), findsOneWidget);

      // Switch to ingredients tab and attempt deleting ผงชาไทย -> guard modal!
      await tester.tap(find.byKey(const ValueKey('setup-tab-ingredients')));
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('ลบ ผงชาไทย'));
      await tester.pumpAndSettle();

      expect(find.text('ไม่สามารถดำเนินการได้'), findsOneWidget);
      expect(
        find.textContaining(
          'ลบไม่ได้: วัตถุดิบนี้ยังถูกใช้ในสูตรของเมนู ชาไทย',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Setup BOM editor renders with 0 overflow on mobile 390x844', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        _buildBomTestState(),
        sessionStaffId: 'st1',
      );

      await tester.pumpWidget(
        _wrapApp(SetupPage(repo: repo, initialTab: 'addons')),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.bySemanticsLabel('แก้ไข ชาไทย'));
      await tester.tap(find.bySemanticsLabel('แก้ไข ชาไทย'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('setup-addon-recipe-section')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('StockPage filters non-tracked items in products tab and shows '
        'recipeUsed, theoreticalClosing & variance in balance tab', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final s = _buildBomTestState();
      openShift(s, staffId: 'st1', floatAmount: 100000, now: fixedNow);
      sellCounterInState(
        s,
        billId: 'b1',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad-tea',
            addonName: 'ชาไทย',
            basePrice: 4500,
            qty: 4,
          ),
        ],
        methodId: 'pm-cash',
        received: 18000,
        at: fixedNow,
      );
      // 4 * 0.025 = 0.1 กก. used -> theoretical = 1.9; physical 1.7 -> -0.2.
      s.counts['2026-11-27'] = <String, double>{
        'ing-tea': 1.7,
        'ing-milk': 9.76,
        'ing-coffee': 2.0,
      };

      final repo = MockPosRepository.fromState(s, sessionStaffId: 'st1');
      final cubit = StockCubit(repo, now: fixedNow)..setTab('products');
      final countBloc = StockCountBloc(repository: repo, now: fixedNow);

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<StockCubit>.value(value: cubit),
            BlocProvider<StockCountBloc>.value(value: countBloc),
          ],
          child: _wrapApp(StockPage(staff: s.staff.first)),
        ),
      );
      await tester.pumpAndSettle();

      // Products tab shows tracked item only + hint for recipe/none items.
      expect(find.text('น้ำดื่มขวด'), findsOneWidget);
      expect(find.text('ชาไทย'), findsNothing);
      expect(find.text('เมนูทำสด'), findsNothing);
      expect(
        find.byKey(const ValueKey('stock-products-non-tracked-hint')),
        findsOneWidget,
      );

      // Balance tab (desktop list) shows BOM variance badges.
      cubit.setTab('balance');
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('stock-variance-ing-tea')),
        findsOneWidget,
      );
      expect(find.textContaining('ส่วนต่าง'), findsWidgets);
      expect(find.text('ใช้ตามสูตร'), findsOneWidget);
      expect(find.text('คงเหลือตามระบบ'), findsOneWidget);
      expect(find.text('0.1 กก.'), findsOneWidget);
      expect(find.text('1.9 กก.'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Mount fresh at mobile 390x844 in grid mode -> 0 overflow.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.binding.setSurfaceSize(null);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      cubit.setBalanceViewMode('grid');
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<StockCubit>.value(value: cubit),
            BlocProvider<StockCountBloc>.value(value: countBloc),
          ],
          child: _wrapApp(StockPage(staff: s.staff.first)),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('stock-variance-ing-tea')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('StockPage hides BOM variance columns when addonRecipes is '
        'empty (preserves legacy layout)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final s = _buildBomTestState(includeRecipes: false);
      final repo = MockPosRepository.fromState(s, sessionStaffId: 'st1');
      final cubit = StockCubit(repo, now: fixedNow)..setTab('balance');
      final countBloc = StockCountBloc(repository: repo, now: fixedNow);

      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<StockCubit>.value(value: cubit),
            BlocProvider<StockCountBloc>.value(value: countBloc),
          ],
          child: _wrapApp(StockPage(staff: s.staff.first)),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('stock-variance-ing-tea')),
        findsNothing,
      );
      expect(find.text('ใช้ตามสูตร'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Dashboard & Reports display live estimated recipe profit on '
        'uncounted non-buffet days (desktop & mobile)', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final s = _buildBomTestState();
      openShift(s, staffId: 'st1', floatAmount: 100000, now: fixedNow);
      sellCounterInState(
        s,
        billId: 'b1',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad-tea',
            addonName: 'ชาไทย',
            basePrice: 4500,
            qty: 4,
          ),
        ],
        methodId: 'pm-cash',
        received: 18000,
        at: fixedNow,
      );

      final repo = MockPosRepository.fromState(s, sessionStaffId: 'st1');

      // DashboardPage: shows uncounted estimated recipe notice.
      await tester.pumpWidget(
        BlocProvider<DashboardCubit>(
          create: (_) => DashboardCubit(repo, now: fixedNow),
          child: _wrapApp(const DashboardPage()),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('dashboard-primary-stats')),
        findsOneWidget,
      );
      expect(
        find.textContaining('ตัวเลขวันนี้แสดงกำไรประมาณการจากสูตร'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // ReportsPage (desktop 1280x800): shows estimated BOM profit wording.
      await tester.pumpWidget(
        RepositoryProvider<PosRepository>.value(
          value: repo,
          child: BlocProvider<ReportsCubit>(
            create: (_) => ReportsCubit(repo, now: fixedNow),
            child: _wrapApp(const ReportsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('reports-month-stats')), findsOneWidget);
      expect(find.textContaining('ประมาณการจากสูตร'), findsWidgets);
      expect(tester.takeException(), isNull);

      // ReportsPage (mobile 390x844): 0 overflow.
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
