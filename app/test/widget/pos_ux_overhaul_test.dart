import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/pos/presentation/pages/pos_page.dart';
import 'package:app/features/pos/presentation/widgets/pos_checkout_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PosState _buildDrinkStallState({required DateTime now}) {
  final state = PosState(
    startDate: '2026-11-27',
    shop: const ShopConfig(
      name: 'ร้านน้ำ UX Overhaul',
      businessType: BusinessType.drinkStall,
      setupGuideDismissed: true,
      vatRate: 0,
      rounding: 'none',
    ),
    packages: const <PackageItem>[],
    addons: <AddonItem>[
      AddonItem(
        id: 'dr-americano',
        name: 'อเมริกาโน่',
        category: 'กาแฟ',
        price: 5000,
        cost: 1500,
        stock: 50,
        barcode: '8850001',
        modifierGroups: const <ModifierGroup>[
          ModifierGroup(
            id: 'mg-sweet',
            name: 'ระดับความหวาน',
            required: true,
            defaultOptionId: 'sw-100',
            options: <ModifierOption>[
              ModifierOption(id: 'sw-0', name: 'ไม่หวาน (0%)'),
              ModifierOption(id: 'sw-50', name: 'หวานน้อย (50%)'),
              ModifierOption(id: 'sw-100', name: 'หวานปกติ (100%)'),
            ],
          ),
          ModifierGroup(
            id: 'mg-type',
            name: 'ประเภท',
            required: true,
            defaultOptionId: 't-iced',
            options: <ModifierOption>[
              ModifierOption(id: 't-hot', name: 'ร้อน'),
              ModifierOption(id: 't-iced', name: 'เย็น'),
              ModifierOption(id: 't-frappe', name: 'ปั่น', priceDelta: 500),
            ],
          ),
        ],
      ),
      AddonItem(
        id: 'dr-water',
        name: 'น้ำดื่มขวด',
        category: 'เครื่องดื่ม',
        price: 1500,
        cost: 600,
        stock: 20,
        barcode: '8850002',
      ),
    ],
    suppliers: const <SupplierItem>[],
    ingredients: const <IngredientItem>[],
    tables: const <DiningTable>[],
    staff: const <StaffMember>[
      StaffMember(id: 'st1', name: 'น้องบิว', role: 'owner', pin: '1111'),
    ],
    payments: const <PaymentMethod>[
      PaymentMethod(id: 'pm-cash', name: 'เงินสด', type: 'cash'),
      PaymentMethod(id: 'pm-qr', name: 'พร้อมเพย์ QR', type: 'qr'),
      PaymentMethod(id: 'pm-tr', name: 'โอนเงิน', type: 'transfer'),
    ],
    expenseTypes: const <ExpenseType>[],
    fixedCosts: const <FixedCostItem>[],
  );
  openShift(state, staffId: 'st1', floatAmount: 100000, now: now);
  return state;
}

void main() {
  final fixedNow = DateTime(2026, 11, 27, 11, 45);

  group('computeSmartTenderAmounts', () {
    test('returns only amounts strictly greater than total', () {
      final for50 = computeSmartTenderAmounts(5000);
      expect(for50.every((v) => v > 5000), isTrue);
      expect(for50, containsAll(<int>[10000, 20000, 50000, 100000]));

      final for135 = computeSmartTenderAmounts(13500);
      expect(for135.first, 14000);
      expect(for135, containsAll(<int>[14000, 15000, 20000, 50000, 100000]));
      expect(for135.length, lessThanOrEqualTo(5));
    });
  });

  group('Track D1 — POS UX Overhaul, Performance & User-Error Guards', () {
    testWidgets(
      'defaultOptionId enables 2-tap add, cart badge updates, and edit works',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = MockPosRepository(
          initialState: _buildDrinkStallState(now: fixedNow),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: Scaffold(
              body: PosPage(repo: repo, now: fixedNow),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Tap Americano -> defaults pre-selected, no error banner on open.
        await tester.tap(
          find.byKey(const ValueKey('pos-product-dr-americano')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('modifier-required-warning')),
          findsNothing,
        );

        // Quick note chip for drink_stall ('แยกน้ำแข็ง').
        await tester.tap(find.byKey(const ValueKey('modifier-quick-note-0')));
        await tester.pumpAndSettle();

        // 2nd tap: immediately confirm without re-picking required groups.
        await tester.tap(find.byKey(const ValueKey('modifier-confirm-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('modifier-picker-modal')),
          findsNothing,
        );

        // Cart badge appears on product card with count '1'.
        final badge = find.byKey(const ValueKey('pos-cart-badge-dr-americano'));
        expect(badge, findsOneWidget);
        expect(
          find.descendant(of: badge, matching: find.text('1')),
          findsOneWidget,
        );
        expect(find.textContaining('หวานปกติ (100%), เย็น'), findsOneWidget);
        expect(find.text('หมายเหตุ: แยกน้ำแข็ง'), findsOneWidget);

        // 2. Tap cart item to edit in place -> change to ปั่น (+฿5) & qty 2.
        await tester.tap(find.byKey(const ValueKey('cart-edit-item-0')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('modifier-picker-modal')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey('modifier-opt-mg-type-t-frappe')),
        );
        await tester.tap(find.byKey(const ValueKey('modifier-qty-inc')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('modifier-confirm-btn')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(of: badge, matching: find.text('2')),
          findsOneWidget,
        );
        expect(find.textContaining('ปั่น'), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('pos-cart-total')))
              .data,
          '฿110',
        );
      },
    );

    testWidgets(
      'Undo clear cart, high discount/change warnings, and barcode miss toast',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = MockPosRepository(
          initialState: _buildDrinkStallState(now: fixedNow),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: Scaffold(
              body: PosPage(repo: repo, now: fixedNow),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Barcode miss shows toast feedback.
        await tester.enterText(
          find.byKey(const ValueKey('pos-search-input')),
          '9999999',
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('ไม่พบสินค้าบาร์โค้ด 9999999'),
          findsOneWidget,
        );

        // Add 2 water items -> clear cart shows SnackBar with 'เลิกทำ' (Undo).
        await tester.tap(find.byKey(const ValueKey('pos-product-dr-water')));
        await tester.tap(find.byKey(const ValueKey('pos-product-dr-water')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('pos-cart-total')))
              .data,
          '฿30',
        );

        await tester.tap(find.byKey(const ValueKey('pos-clear-cart-btn')));
        await tester.pumpAndSettle();
        expect(find.text('ยังไม่มีสินค้าในตะกร้า'), findsOneWidget);
        expect(find.text('เลิกทำ'), findsOneWidget);

        await tester.tap(find.text('เลิกทำ'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('pos-cart-total')))
              .data,
          '฿30',
        );

        // High discount warning (>= 50%).
        await tester.tap(
          find.byKey(const ValueKey('pos-discount-mode-percent')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('pos-discount-input')),
          '60',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('pos-discount-high-warning')),
          findsOneWidget,
        );

        // Checkout high-change warning when typing 5000 for ฿12.
        await tester.tap(find.byKey(const ValueKey('pos-checkout-btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('pos-cash-received-input')),
          '5000',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('pos-cash-high-change-warning')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Mobile 390x844 opens checkout as Bottom Sheet with zero overflow',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = MockPosRepository(
          initialState: _buildDrinkStallState(now: fixedNow),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: Scaffold(
              body: PosPage(repo: repo, now: fixedNow),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('pos-product-dr-water')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('pos-mobile-checkout-btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('pos-checkout-modal')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
