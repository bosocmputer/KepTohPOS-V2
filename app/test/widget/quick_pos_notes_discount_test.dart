import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/printer/printer_hub.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/pos/presentation/pages/pos_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PosState _makePosState() {
  final state = PosState(
    startDate: '2026-11-27',
    shop: const ShopConfig(
      name: 'ร้านชานมทดสอบ',
      businessType: BusinessType.drinkStall,
      promptpay: '0812345678',
      rounding: 'none',
    ),
    packages: const <PackageItem>[],
    addons: <AddonItem>[
      AddonItem(
        id: 'water-1',
        name: 'น้ำเปล่า',
        category: 'เครื่องดื่ม',
        price: 1500,
        cost: 500,
        stock: 20,
      ),
      AddonItem(
        id: 'snack-1',
        name: 'ขนมปังปิ้ง',
        category: 'ขนม',
        price: 3500,
        cost: 1200,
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
      PaymentMethod(id: 'pm-qr', name: 'พร้อมเพย์ QR', type: 'qr'),
    ],
    expenseTypes: const <ExpenseType>[],
    fixedCosts: const <FixedCostItem>[],
  );
  seedBusinessTemplateInState(state, BusinessType.drinkStall);
  openShift(
    state,
    staffId: 'st1',
    floatAmount: 100000,
    now: DateTime(2026, 11, 27, 9),
  );
  return state;
}

void main() {
  final fixedNow = DateTime(2026, 11, 27, 10, 30);

  group('QuickPosCubit item notes & percent discount', () {
    test('merges cart lines only when addon, modifiers, and note match, '
        'truncates notes at 120 chars, and serializes note in toRpcJson', () {
      final repo = MockPosRepository.fromState(
        _makePosState(),
        sessionStaffId: 'st1',
      );
      final cubit = QuickPosCubit(repo, now: fixedNow);
      addTearDown(cubit.close);

      final water = repo.state.addons.firstWhere((a) => a.id == 'water-1');
      cubit
        ..addItem(water, note: 'ไม่เย็น')
        ..addItem(water, note: '  ไม่เย็น  ')
        ..addItem(water, note: 'ใส่น้ำแข็ง')
        ..addItem(water);

      expect(cubit.state.cart.length, 3);
      expect(cubit.state.cart[0].qty, 2);
      expect(cubit.state.cart[0].note, 'ไม่เย็น');
      expect(cubit.state.cart[1].qty, 1);
      expect(cubit.state.cart[1].note, 'ใส่น้ำแข็ง');
      expect(cubit.state.cart[2].note, '');

      expect(cubit.state.cart[0].toRpcJson()['note'], 'ไม่เย็น');
      expect(cubit.state.cart[2].toRpcJson().containsKey('note'), isFalse);

      final longNote = 'ก' * 140;
      cubit.updateCartNote(2, longNote);
      expect(cubit.state.cart[2].note.length, 120);
      cubit.updateCartNote(99, 'ignored');
      expect(cubit.state.cart.length, 3);
    });

    test('percent discount computes satang, updates dynamically on cart edits, '
        'validates bounds, and resets on clear/checkout', () async {
      final repo = MockPosRepository.fromState(
        _makePosState(),
        sessionStaffId: 'st1',
      );
      final cubit = QuickPosCubit(repo, now: fixedNow);
      addTearDown(cubit.close);

      final tea = repo.state.addons.firstWhere(
        (a) => a.id == 'sample-dr-thai-tea',
      ); // 4500 satang
      final water = repo.state.addons.firstWhere(
        (a) => a.id == 'water-1',
      ); // 1500 satang

      cubit
        ..addItem(tea, qty: 2) // 9000
        ..setDiscountMode(DiscountMode.percent)
        ..applyPresetPercent(10);

      expect(cubit.state.discountMode, DiscountMode.percent);
      expect(cubit.state.discountPercent, 10);
      expect(cubit.state.discount, 900);
      expect(cubit.state.calc.total, 8100);

      // Adding item updates percent discount automatically:
      // 9000 + 1500 = 10500 -> 10% = 1050
      cubit.addItem(water);
      expect(cubit.state.rawSubtotal, 10500);
      expect(cubit.state.discount, 1050);
      expect(cubit.state.calc.total, 9450);

      // Updating qty recalculates discount:
      // tea qty 2 -> 1 => 4500 + 1500 = 6000 -> 10% = 600
      cubit.updateCartQty(0, -1);
      expect(cubit.state.discount, 600);
      expect(cubit.state.calc.total, 5400);

      // Removing line recalculates discount (water only = 1500 -> 10% = 150)
      cubit.removeCartItem(0);
      expect(cubit.state.discount, 150);

      // Validation errors
      cubit.setDiscountPercent('-5');
      expect(cubit.state.discountError, 'ส่วนลดต้องไม่ติดลบ');
      expect(cubit.state.discount, 0);

      cubit.setDiscountPercent('120');
      expect(cubit.state.discountError, 'ส่วนลดต้องไม่เกิน 100%');
      expect(cubit.state.discount, 0);

      cubit.setDiscountPercent('abc');
      expect(cubit.state.discountError, 'กรุณาระบุส่วนลดเป็นตัวเลข');
      expect(cubit.state.discount, 0);

      // Switch back to baht resets percent state cleanly
      cubit
        ..setDiscountPercent('20')
        ..setDiscountMode(DiscountMode.baht);
      expect(cubit.state.discountPercent, 0);
      expect(cubit.state.discount, 0);
      expect(cubit.state.discountError, '');

      // Re-apply 20% + note and submitSale
      cubit
        ..setDiscountMode(DiscountMode.percent)
        ..applyPresetPercent(20) // 1500 * 20% = 300 -> total 1200
        ..updateCartNote(0, 'ไม่ใส่น้ำแข็ง');
      final bill = await cubit.submitSale(methodId: 'pm-cash', received: 2000);
      expect(bill, isNotNull);
      expect(bill!.discount, 300);
      expect(bill.total, 1200);
      expect(bill.lines.single.note, 'ไม่ใส่น้ำแข็ง');
      expect(cubit.state.discount, 0);
      expect(cubit.state.discountPercent, 0);

      // ESC/POS receipt and queue ticket render cleanly with item notes
      final receiptBytes = await renderBillEscPos(
        shop: repo.state.shop,
        bill: bill,
        paperWidth: PaperWidth.mm80,
      );
      final ticketBytes = await renderQueueTicketEscPos(
        shop: repo.state.shop,
        bill: bill,
        paperWidth: PaperWidth.mm80,
      );
      expect(receiptBytes.length, greaterThan(500));
      expect(ticketBytes.length, greaterThan(500));
    });
  });

  group('PosPage widget tests for item notes & % discount', () {
    testWidgets('desktop: modifier note + cart note modal + 10% discount + '
        'checkout shows notes and discount on PosSuccessModal', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        _makePosState(),
        sessionStaffId: 'st1',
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

      // 1. Add Thai Tea with modifier + item note via ModifierPickerModal
      await tester.tap(
        find.byKey(const ValueKey('pos-product-sample-dr-thai-tea')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('modifier-opt-mg-sweet-sw-50')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('modifier-note-input')),
        'แยกน้ำแข็ง',
      );
      await tester.tap(find.byKey(const ValueKey('modifier-confirm-btn')));
      await tester.pumpAndSettle();
      expect(find.text('หมายเหตุ: แยกน้ำแข็ง'), findsOneWidget);

      // 2. Add Water (no modifiers) and attach a note via cart-note-btn-1
      await tester.tap(find.byKey(const ValueKey('pos-product-water-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('cart-note-btn-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cart-note-modal')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('cart-note-input')),
        'ไม่เย็น',
      );
      await tester.tap(find.byKey(const ValueKey('cart-note-save-btn')));
      await tester.pumpAndSettle();
      expect(find.text('หมายเหตุ: ไม่เย็น'), findsOneWidget);

      // 3. Switch to % discount mode and tap 10% preset
      // Subtotal: 45 + 15 = 60 -> 10% = 6 -> Net = 54
      await tester.tap(find.byKey(const ValueKey('pos-discount-mode-percent')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pos-discount-preset-10')));
      await tester.pumpAndSettle();

      expect(find.text('ส่วนลด (10%)'), findsOneWidget);
      expect(find.text('-฿6'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('pos-cart-total'))).data,
        '฿54',
      );

      // 4. Checkout with cash -> verify PosSuccessModal shows notes + discount
      await tester.tap(find.byKey(const ValueKey('pos-checkout-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick-tender-exact')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pos-confirm-pay-btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('pos-success-modal')), findsOneWidget);
      expect(find.text('หมายเหตุ: แยกน้ำแข็ง'), findsOneWidget);
      expect(find.text('หมายเหตุ: ไม่เย็น'), findsOneWidget);
      expect(find.text('-฿6'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('mobile (390x844): cart sheet note editing & % discount preset '
        'have 0 overflow', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = MockPosRepository.fromState(
        _makePosState(),
        sessionStaffId: 'st1',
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

      await tester.tap(find.byKey(const ValueKey('pos-product-water-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pos-mobile-open-cart-btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('cart-note-btn-0')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('cart-note-input')),
        'ไม่ใส่ผัก',
      );
      await tester.tap(find.byKey(const ValueKey('cart-note-save-btn')));
      await tester.pumpAndSettle();
      expect(find.text('หมายเหตุ: ไม่ใส่ผัก'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pos-discount-mode-percent')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pos-discount-preset-15')));
      await tester.pumpAndSettle();
      expect(find.text('ส่วนลด (15%)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
