import 'package:app/core/data/local/shop_snapshot_store.dart';
import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/domain/domain.dart';
import 'package:app/domain/pos_command_exception.dart';
import 'package:flutter_test/flutter_test.dart';

PosState _buildDrinkShopState({
  String startDate = '2026-11-27',
  List<AddonRecipeItem>? recipes,
}) => PosState(
  startDate: startDate,
  shop: const ShopConfig(
    name: 'ร้านน้ำ BOM',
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
    ),
    AddonItem(
      id: 'ad-water',
      name: 'น้ำดื่มขวด',
      category: 'สินค้าพร้อมขาย',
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
      cost: 1111,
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
      category: 'วัตถุดิบร้านน้ำ',
      use: 0,
    ),
    IngredientItem(
      id: 'ing-milk',
      name: 'นมสด',
      unit: 'ลิตร',
      lastCost: 5500,
      par: 5,
      supplierId: '',
      category: 'วัตถุดิบร้านน้ำ',
      use: 0,
    ),
    IngredientItem(
      id: 'ing-coffee',
      name: 'เมล็ดกาแฟคั่ว',
      unit: 'กก.',
      lastCost: 45000,
      par: 1,
      supplierId: '',
      category: 'วัตถุดิบร้านน้ำ',
      use: 0,
    ),
  ],
  initialStock: <String, StockLot>{
    'ing-tea': const StockLot(qty: 2, cost: 22000),
    'ing-milk': const StockLot(qty: 10, cost: 5500),
    'ing-coffee': const StockLot(qty: 2, cost: 45000),
  },
  addonRecipes:
      recipes ??
      <AddonRecipeItem>[
        const AddonRecipeItem(
          id: 'r1',
          addonId: 'ad-tea',
          ingredientId: 'ing-tea',
          qty: 0.025,
        ),
        const AddonRecipeItem(
          id: 'r2',
          addonId: 'ad-tea',
          ingredientId: 'ing-milk',
          qty: 0.06,
        ),
        const AddonRecipeItem(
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
    StaffMember(id: 'st2', name: 'แคชเชียร์', role: 'cashier', pin: '2222'),
  ],
  payments: const <PaymentMethod>[
    PaymentMethod(id: 'pm-cash', name: 'เงินสด', type: 'cash'),
  ],
  expenseTypes: const <ExpenseType>[],
  fixedCosts: const <FixedCostItem>[],
);

void main() {
  group('Stock Modes, BOM Recipes & Anti-Double-Counting Ledger', () {
    test('sellCounterInState & voidBill handle stockMode, recipe cost, '
        'and fallback', () {
      final s = _buildDrinkShopState();
      final at = DateTime(2026, 11, 27, 10);
      openShift(s, staffId: 'st1', floatAmount: 100000, now: at);

      // 1. recipe + extra_shot: 550 + 330 + 810 = 1690 satang, stock stays 50
      //    tracked: cost 600, stock 20 -> 19
      //    none: cost 1200, stock stays 15
      //    recipe with no rows: fallback 1111, costSource = 'addon', stock 10
      final bill = sellCounterInState(
        s,
        billId: 'b1',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad-tea',
            addonName: 'ชาไทย',
            basePrice: 4500,
            qty: 2,
            modifiers: <SelectedModifier>[
              SelectedModifier(
                groupId: 'toppings',
                groupName: 'ท็อปปิ้ง',
                optionId: 'extra_shot',
                optionName: 'เพิ่มช็อต',
                priceDelta: 1000,
              ),
            ],
          ),
          CounterCartItem(
            addonId: 'ad-water',
            addonName: 'น้ำดื่มขวด',
            basePrice: 1500,
            qty: 1,
          ),
          CounterCartItem(
            addonId: 'ad-none',
            addonName: 'เมนูทำสด',
            basePrice: 4000,
            qty: 1,
          ),
          CounterCartItem(
            addonId: 'ad-empty-recipe',
            addonName: 'เมนูสูตรว่าง',
            basePrice: 3500,
            qty: 1,
          ),
        ],
        methodId: 'pm-cash',
        received: 20000,
        at: at,
      );

      expect(bill.lines[0].cost, 1690);
      expect(bill.lines[0].costSource, 'recipe');
      expect(bill.lines[1].cost, 600);
      expect(bill.lines[1].costSource, 'addon');
      expect(bill.lines[2].cost, 1200);
      expect(bill.lines[2].costSource, 'addon');
      expect(bill.lines[3].cost, 1111);
      expect(bill.lines[3].costSource, 'addon');

      expect(s.addons.firstWhere((a) => a.id == 'ad-tea').stock, 50);
      expect(s.addons.firstWhere((a) => a.id == 'ad-water').stock, 19);
      expect(s.addons.firstWhere((a) => a.id == 'ad-none').stock, 15);
      expect(s.addons.firstWhere((a) => a.id == 'ad-empty-recipe').stock, 10);

      // Voiding restores ONLY tracked stock (19 -> 20)
      final ok = voidBill(
        s,
        billId: 'b1',
        me: s.staff.first,
        reason: 'คืนบิล',
        now: at,
      );
      expect(ok, isTrue);
      expect(s.addons.firstWhere((a) => a.id == 'ad-tea').stock, 50);
      expect(s.addons.firstWhere((a) => a.id == 'ad-water').stock, 20);
      expect(s.addons.firstWhere((a) => a.id == 'ad-none').stock, 15);
      expect(s.addons.firstWhere((a) => a.id == 'ad-empty-recipe').stock, 10);
    });

    test('computeLedger prevents double-counting between uncounted and '
        'counted days and ignores voided bills', () {
      const today = '2026-11-27';
      final s = _buildDrinkShopState();
      final at = DateTime(2026, 11, 27, 10);
      openShift(s, staffId: 'st1', floatAmount: 100000, now: at);

      // Active bill: 2x ชาไทย (+extra_shot) + 1x น้ำดื่ม + 1x เมนูทำสด
      // net = 2*5500 + 1500 + 4000 = 16500
      // recipeCost = 2 * 1690 = 3380
      // addonCost = 600 + 1200 = 1800
      sellCounterInState(
        s,
        billId: 'b-active',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad-tea',
            addonName: 'ชาไทย',
            basePrice: 4500,
            qty: 2,
            modifiers: <SelectedModifier>[
              SelectedModifier(
                groupId: 'toppings',
                groupName: 'ท็อปปิ้ง',
                optionId: 'extra_shot',
                optionName: 'เพิ่มช็อต',
                priceDelta: 1000,
              ),
            ],
          ),
          CounterCartItem(
            addonId: 'ad-water',
            addonName: 'น้ำดื่มขวด',
            basePrice: 1500,
            qty: 1,
          ),
          CounterCartItem(
            addonId: 'ad-none',
            addonName: 'เมนูทำสด',
            basePrice: 4000,
            qty: 1,
          ),
        ],
        methodId: 'pm-cash',
        received: 16500,
        at: at,
      );

      // Voided bill: must be excluded from recipeCost & recipeUsed
      sellCounterInState(
        s,
        billId: 'b-voided',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad-tea',
            addonName: 'ชาไทย',
            basePrice: 4500,
            qty: 3,
          ),
        ],
        methodId: 'pm-cash',
        received: 13500,
        at: at,
      );
      voidBill(
        s,
        billId: 'b-voided',
        me: s.staff.first,
        reason: 'ยกเลิก',
        now: at,
      );

      // (A) Uncounted day (cnt == null): live estimated profit
      final uncounted = computeLedger(s, today: today).byDate[today]!;
      expect(uncounted.closed, isFalse);
      expect(uncounted.hasEstimatedRecipeProfit, isTrue);
      expect(uncounted.ingCost, isNull);
      expect(uncounted.recipeCost, closeTo(3380, 1e-6));
      expect(uncounted.addonCost, closeTo(1800, 1e-6));
      expect(uncounted.net, closeTo(16500, 1e-6));
      expect(uncounted.profit, closeTo(16500 - 3380 - 1800, 1e-6));

      final teaRowUncounted = uncounted.rows.firstWhere(
        (r) => r.ing.id == 'ing-tea',
      );
      final coffeeRowUncounted = uncounted.rows.firstWhere(
        (r) => r.ing.id == 'ing-coffee',
      );
      expect(teaRowUncounted.recipeUsed, closeTo(0.05, 1e-6));
      expect(teaRowUncounted.theoreticalClosing, closeTo(1.95, 1e-6));
      expect(teaRowUncounted.variance, isNull);
      expect(coffeeRowUncounted.recipeUsed, closeTo(0.036, 1e-6));

      // (B) Counted day (cnt != null): actual ingCost + addonCost ONLY
      s.counts[today] = <String, double>{
        'ing-tea': 1.94, // used = 0.06, variance = +0.01
        'ing-milk': 9.88, // used = 0.12, variance = 0
        'ing-coffee': 1.964, // used = 0.036, variance = 0
      };
      // actual ingCost = 0.06*22000 + 0.12*5500 + 0.036*45000 = 3600
      final counted = computeLedger(s, today: today).byDate[today]!;
      expect(counted.closed, isTrue);
      expect(counted.hasEstimatedRecipeProfit, isFalse);
      expect(counted.ingCost, closeTo(3600, 1e-6));
      expect(counted.recipeCost, closeTo(3380, 1e-6));
      expect(counted.addonCost, closeTo(1800, 1e-6));
      // Zero double-counting: net - ingCost - addonCost (no recipeCost!)
      expect(counted.profit, closeTo(16500 - 3600 - 1800, 1e-6));

      final teaRowCounted = counted.rows.firstWhere(
        (r) => r.ing.id == 'ing-tea',
      );
      expect(teaRowCounted.used, closeTo(0.06, 1e-6));
      expect(teaRowCounted.recipeUsed, closeTo(0.05, 1e-6));
      expect(teaRowCounted.variance, closeTo(0.01, 1e-6));
    });

    test('MockPosRepository.saveAddonRecipe enforces role, validation, '
        'and delete guard', () async {
      final ownerRepo = MockPosRepository.fromState(
        _buildDrinkShopState(),
        sessionStaffId: 'st1',
      );
      final cashierRepo = MockPosRepository.fromState(
        _buildDrinkShopState(),
        sessionStaffId: 'st2',
      );

      await expectLater(
        cashierRepo.saveAddonRecipe(
          addonId: 'ad-none',
          items: const <AddonRecipeItem>[
            AddonRecipeItem(
              id: '',
              addonId: 'ad-none',
              ingredientId: 'ing-tea',
              qty: 0.02,
            ),
          ],
        ),
        throwsA(isA<PosCommandException>()),
      );

      final savedCount = await ownerRepo.saveAddonRecipe(
        addonId: 'ad-none',
        items: const <AddonRecipeItem>[
          AddonRecipeItem(
            id: '',
            addonId: 'ad-none',
            ingredientId: 'ing-tea',
            qty: 0.02,
          ),
          AddonRecipeItem(
            id: '',
            addonId: 'ad-none',
            modifierOptionId: 'extra_shot',
            ingredientId: 'ing-coffee',
            qty: 0.018,
          ),
        ],
      );
      expect(savedCount, 2);
      expect(
        ownerRepo.state.addonRecipes
            .where((r) => r.addonId == 'ad-none')
            .length,
        2,
      );

      // Cannot delete ingredient still used in addonRecipes
      final deleteRes = await ownerRepo.deleteSetupItem(
        section: 'ingredients',
        id: 'ing-tea',
      );
      expect(deleteRes.ok, isFalse);
      expect(deleteRes.isGuardBlock, isTrue);

      // Clearing recipe allows delete
      expect(
        await ownerRepo.saveAddonRecipe(
          addonId: 'ad-none',
          items: const <AddonRecipeItem>[],
        ),
        0,
      );
      expect(
        await ownerRepo.saveAddonRecipe(
          addonId: 'ad-tea',
          items: const <AddonRecipeItem>[],
        ),
        0,
      );
      final deleteOk = await ownerRepo.deleteSetupItem(
        section: 'ingredients',
        id: 'ing-tea',
      );
      expect(deleteOk.ok, isTrue);
    });

    test('computeLedger memoizes frozen snapshots and rolled-up '
        'DailySalesTotal preserves recipeCost & stripCosts', () {
      final s = _buildDrinkShopState(startDate: '2026-11-26')
        ..rawFrom = '2026-11-27'
        ..dailyTotals['2026-11-26'] = const DailySalesTotal(
          bills: 2,
          a: 0,
          c: 0,
          f: 0,
          gross: 12000,
          net: 12000,
          buffetNet: 0,
          addonNet: 12000,
          addonCost: 1000,
          recipeCost: 3000,
        );

      final frozen = s.freeze();
      final r1 = computeLedger(frozen, today: '2026-11-27');
      final r2 = computeLedger(frozen, today: '2026-11-27');
      expect(identical(r1, r2), isTrue);

      final rDiffDay = computeLedger(frozen, today: '2026-11-28');
      expect(identical(r1, rDiffDay), isFalse);

      final rolledDay = r1.byDate['2026-11-26']!;
      expect(rolledDay.addonCost, 1000);
      expect(rolledDay.recipeCost, 3000);
      expect(rolledDay.hasEstimatedRecipeProfit, isTrue);
      expect(rolledDay.profit, 12000 - 3000 - 1000);

      final stripped = stripCosts(frozen.toJson());
      final strippedTot =
          (stripped['dailyTotals'] as Map<String, dynamic>)['2026-11-26']
              as Map<String, dynamic>;
      expect(strippedTot['addonCost'], isNull);
      expect(strippedTot['recipeCost'], isNull);
    });

    test('BOM recipeCost & orderOf update from latest purchase price without '
        'mutating ing.lastCost', () {
      final s = _buildDrinkShopState();
      final at = DateTime(2026, 11, 27, 10);
      openShift(s, staffId: 'st1', floatAmount: 100000, now: at);

      // Before new purchase: 0.025*22000 + 0.06*5500 = 550 + 330 = 880 satang
      final baseUnitCosts = latestIngredientUnitCostMap(s);
      final tea = s.addons.firstWhere((a) => a.id == 'ad-tea');
      final ingMap = <String, IngredientItem>{
        for (final i in s.ingredients) i.id: i,
      };
      expect(
        calcAddonRecipeCostSatang(
          tea,
          s.addonRecipes,
          ingMap,
          unitCostByIngId: baseUnitCosts,
        ),
        880,
      );

      // Record a new purchase of ing-tea at 30000 satang/kg (300 THB/kg):
      // New recipe cost = 0.025*30000 + 0.06*5500 = 750 + 330 = 1080 satang
      final saved = savePurchase(
        s,
        date: '2026-11-27',
        supplierId: '',
        lines: const <PurchaseLine>[
          PurchaseLine(ingId: 'ing-tea', qty: 2, total: 60000),
        ],
        me: s.staff.first,
        now: at,
      );
      expect(saved, isTrue);
      // ing.lastCost remains unchanged (computeLedger & latestPurchase resolve)
      expect(
        s.ingredients.firstWhere((i) => i.id == 'ing-tea').lastCost,
        22000,
      );

      final bill = sellCounterInState(
        s,
        billId: 'b-new-cost',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad-tea',
            addonName: 'ชาไทย',
            basePrice: 4500,
            qty: 2,
          ),
        ],
        methodId: 'pm-cash',
        received: 10000,
        at: at,
      );
      expect(bill.lines.single.cost, 1080);
      expect(bill.lines.single.costSource, 'recipe');

      // Buffet orderOf also resolves BOM recipe cost for recipe-mode addons
      final order = orderOf(
        s,
        null,
        TableTotals(ad: const <String, int>{'ad-tea': 2}),
      );
      expect(order.lines.single.cost, 1080);
      expect(order.lines.single.costSource, 'recipe');
    });

    test('computeDashboardSummary addonSales reflects bill discounts and '
        'excludes VAT while ignoring service charge', () {
      const today = '2026-11-27';
      final at = DateTime(2026, 11, 27, 11);
      final s = PosState(
        startDate: today,
        shop: const ShopConfig(
          name: 'ร้านน้ำ VAT รวม',
          businessType: BusinessType.drinkStall,
          vatMode: 'included',
          servicePct: 10,
        ),
        packages: const <PackageItem>[],
        addons: <AddonItem>[
          AddonItem(
            id: 'ad1',
            name: 'ลาเต้',
            category: 'กาแฟ',
            price: 10700,
            cost: 2000,
            stock: 20,
          ),
        ],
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
      );
      openShift(s, staffId: 'st1', floatAmount: 100000, now: at);
      // 1x 10700, discount 700 -> netSubtotal = 10000, service 10% = 1000,
      // total = 11000, VAT 7% included = 720, net (excl VAT) = 10280,
      // item revenue (excl service & VAT) = 11000 - 720 - 1000 = 9280
      sellCounterInState(
        s,
        billId: 'b-vat',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad1',
            addonName: 'ลาเต้',
            basePrice: 10700,
            cost: 2000,
            qty: 1,
          ),
        ],
        methodId: 'pm-cash',
        received: 11000,
        discount: 700,
        at: at,
      );

      final ledger = computeLedger(s, today: today);
      final summary = computeDashboardSummary(s, ledger, today: today);
      expect(summary.addonSales.single.rev, closeTo(9280, 1e-6));
      expect(summary.addonSales.single.grossProfit, closeTo(7280, 1e-6));
    });

    test('qrExtraLinesForOpenTable emits buffet type so QR extras enter '
        'buffetNet rather than 100%-profit addonSales', () {
      const today = '2026-11-27';
      final now = DateTime(2026, 11, 27, 12);
      final s = PosState(
        startDate: today,
        shop: const ShopConfig(
          name: 'ร้านบุฟเฟต์ QR',
          businessType: BusinessType.buffetQr,
        ),
        packages: const <PackageItem>[
          PackageItem(
            id: 'pk1',
            name: 'บุฟเฟต์ 299',
            adultPrice: 29900,
            childPrice: 14900,
          ),
        ],
        addons: <AddonItem>[],
        suppliers: const <SupplierItem>[],
        ingredients: const <IngredientItem>[
          IngredientItem(
            id: 'ing-beef',
            name: 'วากิว',
            unit: 'กก.',
            lastCost: 50000,
            par: 5,
            supplierId: '',
            category: 'เนื้อวัว',
            use: 0.2,
          ),
        ],
        tables: const <DiningTable>[
          DiningTable(id: 't1', name: 'T01', seats: 4, zone: 'หลัก'),
        ],
        staff: const <StaffMember>[
          StaffMember(id: 'st1', name: 'เจ้าของ', role: 'owner', pin: '1111'),
        ],
        payments: const <PaymentMethod>[
          PaymentMethod(id: 'pm-cash', name: 'เงินสด', type: 'cash'),
        ],
        expenseTypes: const <ExpenseType>[],
        fixedCosts: const <FixedCostItem>[],
      );
      s.initialStock['ing-beef'] = const StockLot(qty: 5, cost: 50000);
      openShift(s, staffId: 'st1', floatAmount: 100000, now: now);
      openOrAdd(
        s,
        s.tables.first,
        TableTotals(a: 2),
        'after',
        'pk1',
        '',
        sessionId: 'ses-1',
        now: now,
      );
      s.qrOrders.add(
        QrOrderRecord(
          id: 'qo-1',
          sessionId: 'ses-1',
          tableId: 't1',
          tableName: 'T01',
          orderNo: 1,
          status: 'served',
          createdAt: now,
          updatedAt: now,
          items: const <QrOrderLine>[
            QrOrderLine(
              id: 'qoi-1',
              menuItemId: 'qm-1',
              itemName: 'วากิว A5',
              qty: 1,
              priceExtra: 10000,
            ),
          ],
        ),
      );

      final extras = qrExtraLinesForOpenTable(
        s,
        s.openTables['t1']!,
        tableId: 't1',
      );
      expect(extras.single.type, 'buffet');
      expect(extras.single.costSource, 'buffet');

      settle(
        s,
        s.tables.first,
        TableTotals(a: 2),
        s.staff.first,
        timing: 'after',
        pkgId: 'pk1',
        method: s.payments.first,
        received: 70000,
        billId: 'b-qr-extra',
        sessionId: 'ses-1',
        now: now,
      );
      s.counts[today] = const <String, double>{'ing-beef': 4.5};

      final led = computeLedger(s, today: today);
      final day = led.byDate[today]!;
      expect(day.buffetNet, closeTo(69800, 1e-6)); // 2*29900 + 10000
      expect(day.addonNet, 0);
      final summary = computeDashboardSummary(s, led, today: today);
      expect(summary.addonSales, isEmpty);
    });
  });
}
