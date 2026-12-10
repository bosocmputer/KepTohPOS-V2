import 'package:app/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

PosState _baseState({
  required BusinessType businessType,
  required String startDate,
  String vatMode = 'none',
  double vatRate = 7,
  List<IngredientItem> ingredients = const <IngredientItem>[],
  List<FixedCostItem> fixedCosts = const <FixedCostItem>[],
}) => PosState(
  startDate: startDate,
  shop: ShopConfig(
    name: 'ร้านทดสอบ',
    businessType: businessType,
    vatMode: vatMode,
    vatRate: vatRate,
    fixedCostDivisor: 'open',
  ),
  packages: const <PackageItem>[
    PackageItem(
      id: 'pk1',
      name: 'บุฟเฟต์มาตรฐาน',
      adultPrice: 20000,
      childPrice: 10000,
    ),
  ],
  addons: <AddonItem>[
    AddonItem(
      id: 'ad1',
      name: 'ชาไทย',
      category: 'เครื่องดื่ม',
      price: 5000,
      cost: 1500,
      stock: 50,
    ),
    AddonItem(
      id: 'ad2',
      name: 'ข้าวกะเพรา',
      category: 'อาหาร',
      price: 6000,
      cost: 2200,
      stock: 50,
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
  expenseTypes: const <ExpenseType>[ExpenseType(id: 'et1', name: 'ค่าน้ำแข็ง')],
  fixedCosts: fixedCosts,
);

void main() {
  group('computeLedger across all 4 modes', () {
    test('drink_stall (ingredients empty): closes active today & past days, '
        'keeps quiet today open, and computes net/addonCost/profit/netProfit', () {
      const today = '2026-11-26';
      const yesterday = '2026-11-25';
      final dayToday = DateTime(2026, 11, 26, 11);

      final s = _baseState(
        businessType: BusinessType.drinkStall,
        startDate: yesterday,
        fixedCosts: const <FixedCostItem>[
          FixedCostItem(id: 'fc1', name: 'ค่าเช่า', amount: 300000),
        ],
      );
      openShift(s, staffId: 'st1', floatAmount: 100000, now: dayToday);
      // 2x (5000 + 1000 topping) = 12000 subtotal, discount 2000 => net 10000
      // addonCost = 2 * 1500 = 3000
      sellCounterInState(
        s,
        billId: 'b-dr-1',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad1',
            addonName: 'ชาไทย',
            basePrice: 5000,
            cost: 1500,
            qty: 2,
            modifiers: <SelectedModifier>[
              SelectedModifier(
                groupId: 'mg-top',
                groupName: 'ท็อปปิ้ง',
                optionId: 'tp-pearl',
                optionName: 'ไข่มุก',
                priceDelta: 1000,
              ),
            ],
          ),
        ],
        methodId: 'pm-cash',
        received: 10000,
        discount: 2000,
        at: dayToday,
      );
      s.expenses.add(
        const ExpenseRecord(
          id: 'ex-dr-1',
          date: today,
          at: '2026-11-26T05:00:00Z',
          typeId: 'et1',
          amount: 1200,
          note: 'น้ำแข็ง',
        ),
      );

      final led = computeLedger(s, today: today);
      final dYesterday = led.byDate[yesterday]!;
      final dToday = led.byDate[today]!;

      // Past day before today is closed automatically when ingredients.isEmpty
      expect(dYesterday.closed, isTrue);
      expect(dYesterday.ingCost, 0);
      expect(dYesterday.profit, 0);
      expect(dYesterday.netProfit, 0);

      // Active today (bills > 0) is closed with exact profit & netProfit
      // net = 10000, addonCost = 3000, profit = 7000
      // expenses = 1200, fixed = 300000/30 = 10000, netProfit = 7000 - 1200 - 10000 = -4200
      expect(dToday.closed, isTrue);
      expect(dToday.bills, 1);
      expect(dToday.gross, 10000);
      expect(dToday.net, 10000);
      expect(dToday.addonNet, 10000);
      expect(dToday.addonCost, 3000);
      expect(dToday.ingCost, 0);
      expect(dToday.expenses, 1200);
      expect(dToday.fixed, 10000);
      expect(dToday.profit, 7000);
      expect(dToday.netProfit, -4200);

      // Expenses-only today (no sales) is also closed
      final expOnly =
          _baseState(businessType: BusinessType.drinkStall, startDate: today)
            ..expenses.add(
              const ExpenseRecord(
                id: 'ex-only',
                date: today,
                at: '2026-11-26T04:00:00Z',
                typeId: 'et1',
                amount: 500,
              ),
            );
      final ledExpOnly = computeLedger(expOnly, today: today).byDate[today]!;
      expect(ledExpOnly.closed, isTrue);
      expect(ledExpOnly.profit, 0);
      expect(ledExpOnly.netProfit, -500);

      // Quiet today with no sales/expenses/count remains open (null profit)
      final quiet = _baseState(
        businessType: BusinessType.drinkStall,
        startDate: today,
      );
      final ledQuiet = computeLedger(quiet, today: today).byDate[today]!;
      expect(ledQuiet.closed, isFalse);
      expect(ledQuiet.profit, isNull);
      expect(ledQuiet.netProfit, isNull);
    });

    test('general_pos (ingredients empty, VAT excluded): calculates net, '
        'addonCost, discount, expenses, fixed, profit, and netProfit', () {
      const today = '2026-11-26';
      final now = DateTime(2026, 11, 26, 13);
      final s = _baseState(
        businessType: BusinessType.generalPos,
        startDate: today,
        vatMode: 'excluded',
        fixedCosts: const <FixedCostItem>[
          FixedCostItem(id: 'fc1', name: 'ค่าเช่า', amount: 150000),
        ],
      );
      openShift(s, staffId: 'st1', floatAmount: 100000, now: now);
      // 2x 6000 = 12000 subtotal, discount 2000 => netSubtotal 10000
      // VAT 7% excluded = 700 => gross total = 10700, net = 10000
      // addonCost = 2 * 2200 = 4400
      sellCounterInState(
        s,
        billId: 'b-gp-1',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad2',
            addonName: 'ข้าวกะเพรา',
            basePrice: 6000,
            cost: 2200,
            qty: 2,
          ),
        ],
        methodId: 'pm-cash',
        received: 10700,
        discount: 2000,
        at: now,
      );
      s.expenses.add(
        const ExpenseRecord(
          id: 'ex-gp-1',
          date: today,
          at: '2026-11-26T06:00:00Z',
          typeId: 'et1',
          amount: 800,
        ),
      );

      final day = computeLedger(s, today: today).byDate[today]!;
      expect(day.closed, isTrue);
      expect(day.gross, 10700);
      expect(day.net, 10000);
      expect(day.addonNet, 10000);
      expect(day.addonCost, 4400);
      expect(day.ingCost, 0);
      expect(day.expenses, 800);
      expect(day.fixed, 5000); // 150000 / 30
      expect(day.profit, 5600); // 10000 - 0 - 4400
      expect(day.netProfit, -200); // 5600 - 800 - 5000
    });

    test('buffet_classic & buffet_qr (ingredients present): require counts '
        'to close and include ingCost + addonCost + expenses + fixed', () {
      const today = '2026-11-26';
      final now = DateTime(2026, 11, 26, 14);
      const ing = IngredientItem(
        id: 'ing1',
        name: 'หมูสามชั้น',
        unit: 'กก.',
        supplierId: 'sup1',
        category: 'เนื้อสัตว์',
        use: 0.2,
        lastCost: 15000,
        par: 5,
      );

      for (final mode in <BusinessType>[
        BusinessType.buffetClassic,
        BusinessType.buffetQr,
      ]) {
        final s = _baseState(
          businessType: mode,
          startDate: today,
          ingredients: const <IngredientItem>[ing],
          fixedCosts: const <FixedCostItem>[
            FixedCostItem(id: 'fc1', name: 'ค่าเช่า', amount: 300000),
          ],
        );
        s.initialStock['ing1'] = const StockLot(qty: 10, cost: 15000);
        openShift(s, staffId: 'st1', floatAmount: 100000, now: now);

        // 2 adults @ 20000 = 40000 + 1 addon @ 5000 (cost 1500) => net 45000
        settle(
          s,
          s.tables.first,
          TableTotals(a: 2, ad: <String, int>{'ad1': 1}),
          s.staff.first,
          timing: 'before',
          pkgId: 'pk1',
          method: s.payments.first,
          received: 45000,
          billId: 'b-${mode.code}-1',
          now: now,
        );
        s.expenses.add(
          const ExpenseRecord(
            id: 'ex-buf-1',
            date: today,
            at: '2026-11-26T07:00:00Z',
            typeId: 'et1',
            amount: 2000,
          ),
        );

        // Without count: still unclosed even though billCount > 0
        final unclosed = computeLedger(s, today: today).byDate[today]!;
        expect(unclosed.closed, isFalse);
        expect(unclosed.profit, isNull);
        expect(unclosed.netProfit, isNull);

        // With closing count (10 - 8 = 2 kg used @ 15000 = 30000 ingCost)
        s.counts[today] = <String, double>{'ing1': 8};
        final closed = computeLedger(s, today: today).byDate[today]!;
        expect(closed.closed, isTrue);
        expect(closed.net, 45000);
        expect(closed.buffetNet, 40000);
        expect(closed.addonNet, 5000);
        expect(closed.addonCost, 1500);
        expect(closed.ingCost, 30000);
        expect(closed.expenses, 2000);
        expect(closed.fixed, 10000);
        expect(closed.profit, 13500); // 45000 - 30000 - 1500
        expect(closed.netProfit, 1500); // 13500 - 2000 - 10000
      }
    });

    test('weekly ingredient estimation in drink_stall uses BOM recipeUsed '
        'when present on uncounted closed days', () {
      const day1 = '2026-11-25';
      const day2 = '2026-11-26';
      const ingTea = IngredientItem(
        id: 'ing-tea',
        name: 'ผงชาไทย',
        unit: 'กก.',
        supplierId: 'sup1',
        category: 'วัตถุดิบร้านน้ำ',
        use: 0,
        lastCost: 20000,
        par: 2,
        countFreq: 'weekly',
      );
      final s = PosState(
        startDate: day1,
        shop: const ShopConfig(
          name: 'ร้านน้ำ BOM Weekly',
          businessType: BusinessType.drinkStall,
          fixedCostDivisor: 'open',
        ),
        packages: const <PackageItem>[],
        addons: <AddonItem>[
          AddonItem(
            id: 'ad-tea',
            name: 'ชาไทย',
            category: 'ชา',
            price: 4500,
            cost: 1000,
            stock: 50,
            stockMode: 'recipe',
          ),
        ],
        suppliers: const <SupplierItem>[
          SupplierItem(id: 'sup1', name: 'ตลาดสด'),
        ],
        ingredients: const <IngredientItem>[ingTea],
        addonRecipes: const <AddonRecipeItem>[
          AddonRecipeItem(
            id: 'r-tea',
            addonId: 'ad-tea',
            ingredientId: 'ing-tea',
            qty: 0.05,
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
      s.initialStock['ing-tea'] = const StockLot(qty: 5, cost: 20000);
      // Day 1 is counted (no change: closing 5.0)
      s.counts[day1] = const <String, double>{'ing-tea': 5.0};

      // Day 2 sells 4 cups -> recipeUsed = 4 * 0.05 = 0.2 kg
      // Other ingredient counted on day 2 or same count map without ing-tea
      // triggers weekly estimation on a closed day.
      final day2At = DateTime(2026, 11, 26, 11);
      openShift(s, staffId: 'st1', floatAmount: 100000, now: day2At);
      sellCounterInState(
        s,
        billId: 'b-w-1',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad-tea',
            addonName: 'ชาไทย',
            basePrice: 4500,
            qty: 4,
          ),
        ],
        methodId: 'pm-cash',
        received: 20000,
        at: day2At,
      );
      s.counts[day2] = const <String, double>{};

      final led = computeLedger(s, today: day2);
      final d2 = led.byDate[day2]!;
      expect(d2.closed, isTrue);
      expect(d2.rows.single.est, isTrue);
      expect(d2.rows.single.used, closeTo(0.2, 1e-6));
      expect(d2.rows.single.cost, closeTo(4000, 1e-4)); // 0.2 * 20000
    });

    test('weekly ingredient estimation in general_pos without BOM uses '
        'rate * billCount instead of 0', () {
      const day1 = '2026-11-24';
      const day2 = '2026-11-25';
      const day3 = '2026-11-26';
      const ingOil = IngredientItem(
        id: 'ing-oil',
        name: 'น้ำมันพืช',
        unit: 'ลิตร',
        supplierId: 'sup1',
        category: 'เครื่องปรุง',
        use: 0,
        lastCost: 5000,
        par: 5,
        countFreq: 'weekly',
      );
      final s = _baseState(
        businessType: BusinessType.generalPos,
        startDate: day1,
        ingredients: const <IngredientItem>[ingOil],
      );
      s.initialStock['ing-oil'] = const StockLot(qty: 10, cost: 5000);
      openShift(
        s,
        staffId: 'st1',
        floatAmount: 100000,
        now: DateTime(2026, 11, 24, 10),
      );

      // Day 1: 2 bills, actual count uses 2 liters -> rate = 1.0 L/bill
      sellCounterInState(
        s,
        billId: 'b-gp-d1-1',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad2',
            addonName: 'ข้าวกะเพรา',
            basePrice: 6000,
            cost: 2200,
            qty: 1,
          ),
        ],
        methodId: 'pm-cash',
        received: 6000,
        at: DateTime(2026, 11, 24, 11),
      );
      sellCounterInState(
        s,
        billId: 'b-gp-d1-2',
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'ad2',
            addonName: 'ข้าวกะเพรา',
            basePrice: 6000,
            cost: 2200,
            qty: 1,
          ),
        ],
        methodId: 'pm-cash',
        received: 6000,
        at: DateTime(2026, 11, 24, 12),
      );
      s.counts[day1] = const <String, double>{'ing-oil': 8.0};

      // Day 2: 3 bills, closed without ing-oil count -> est 1.0 * 3 = 3.0 L
      for (var i = 0; i < 3; i++) {
        sellCounterInState(
          s,
          billId: 'b-gp-d2-$i',
          items: const <CounterCartItem>[
            CounterCartItem(
              addonId: 'ad2',
              addonName: 'ข้าวกะเพรา',
              basePrice: 6000,
              cost: 2200,
              qty: 1,
            ),
          ],
          methodId: 'pm-cash',
          received: 6000,
          at: DateTime(2026, 11, 25, 11 + i),
        );
      }
      s.counts[day2] = const <String, double>{};

      final led = computeLedger(s, today: day3);
      final d1Row = led.byDate[day1]!.rows.single;
      final d2Row = led.byDate[day2]!.rows.single;
      expect(d1Row.used, closeTo(2.0, 1e-6));
      expect(d2Row.rate, closeTo(1.0, 1e-6));
      expect(d2Row.est, isTrue);
      expect(d2Row.used, closeTo(3.0, 1e-6));
      expect(d2Row.cost, closeTo(15000, 1e-4)); // 3.0 * 5000
    });
  });

  group('formatModifierSummary', () {
    test('joins trimmed non-empty option names and handles empty list', () {
      expect(formatModifierSummary(const <SelectedModifier>[]), '');
      expect(
        formatModifierSummary(const <SelectedModifier>[
          SelectedModifier(
            groupId: 'g1',
            groupName: 'หวาน',
            optionId: 'o1',
            optionName: ' หวานน้อย (50%) ',
          ),
          SelectedModifier(
            groupId: 'g2',
            groupName: 'ว่าง',
            optionId: 'o2',
            optionName: '   ',
          ),
          SelectedModifier(
            groupId: 'g3',
            groupName: 'รูปแบบ',
            optionId: 'o3',
            optionName: 'ปั่น',
          ),
          SelectedModifier(
            groupId: 'g4',
            groupName: 'ท็อปปิ้ง',
            optionId: 'o4',
            optionName: 'ไข่มุก',
            priceDelta: 1000,
          ),
        ]),
        'หวานน้อย (50%), ปั่น, ไข่มุก',
      );
    });
  });
}
