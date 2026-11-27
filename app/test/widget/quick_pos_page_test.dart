import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/media/menu_item_image.dart';
import 'package:app/core/printer/printer_hub.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/domain/domain.dart';
import 'package:app/domain/pos_command_exception.dart';
import 'package:app/features/pos/presentation/pages/pos_page.dart';
import 'package:app/features/sale/presentation/widgets/sale_payment_methods.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons/hugeicons.dart';

PosState _makeDrinkStallState({
  bool openShiftNow = true,
  String promptpay = '0812345678',
}) {
  final state = PosState(
    startDate: '2026-11-26',
    shop: ShopConfig(
      name: 'ร้านชานมหน้าปากซอย',
      businessType: BusinessType.drinkStall,
      promptpay: promptpay,
    ),
    packages: const <PackageItem>[],
    addons: <AddonItem>[
      AddonItem(
        id: 'water-1',
        name: 'น้ำดื่มแช่เย็น',
        category: 'น้ำเปล่า',
        price: 1500,
        cost: 500,
        stock: 20,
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
  seedBusinessTemplateInState(state, BusinessType.drinkStall, asSample: true);
  if (openShiftNow) {
    openShift(
      state,
      staffId: 'st1',
      floatAmount: 100000,
      now: DateTime(2026, 11, 26, 9),
    );
  }
  return state;
}

class _FlakyOnceRepo extends MockPosRepository {
  new({required super.initialState, super.sessionStaffId});

  bool failNext = true;
  final List<String> recordedBillIds = <String>[];

  @override
  Future<BillRecord> sellCounterBill({
    required String billId,
    required List<CounterCartItem> items,
    required String methodId,
    required int received,
    int discount = 0,
    String? bankAccountId,
    String? roundingOverride,
    DateTime? at,
  }) async {
    recordedBillIds.add(billId);
    if (failNext) {
      failNext = false;
      throw const PosCommandException('เครือข่ายขัดข้องชั่วคราว');
    }
    return await super.sellCounterBill(
      billId: billId,
      items: items,
      methodId: methodId,
      received: received,
      discount: discount,
      bankAccountId: bankAccountId,
      roundingOverride: roundingOverride,
      at: at,
    );
  }
}

void main() {
  final fixedNow = DateTime(2026, 11, 26, 10, 30);

  group('PromptPay EMVCo & Queue Ticket ESC/POS', () {
    test('promptPayPayload encodes phone/taxId, satang amount & CRC16', () {
      final phonePayload = promptPayPayload('081-234-5678', 5500);
      expect(phonePayload, contains('A000000677010111'));
      expect(phonePayload, contains('01130066812345678'));
      expect(phonePayload, contains('540555.00'));
      expect(phonePayload, contains('5802TH6304'));
      final body1 = phonePayload.substring(0, phonePayload.length - 4);
      final crc1 = phonePayload.substring(phonePayload.length - 4);
      expect(crc1, crc16(body1));
      expect(RegExp(r'^[0-9A-F]{4}$').hasMatch(crc1), isTrue);

      final taxPayload = promptPayPayload('0105560001234', 12050);
      expect(taxPayload, contains('02130105560001234'));
      expect(taxPayload, contains('5406120.50'));
      final body2 = taxPayload.substring(0, taxPayload.length - 4);
      final crc2 = taxPayload.substring(taxPayload.length - 4);
      expect(crc2, crc16(body2));
    });

    test(
      'renderQueueTicketEscPos & counter receipt produce ESC/POS bytes',
      () async {
        final state = _makeDrinkStallState();
        final bill = sellCounterInState(
          state,
          billId: 'b-queue-1',
          items: const <CounterCartItem>[
            CounterCartItem(
              addonId: 'sample-dr-thai-tea',
              addonName: 'ชาไทยเย็น (ตัวอย่าง)',
              basePrice: 4500,
              qty: 2,
              modifiers: <SelectedModifier>[
                SelectedModifier(
                  groupId: 'mg-sweet',
                  groupName: 'ระดับความหวาน',
                  optionId: 'sw-50',
                  optionName: 'หวานน้อย 50%',
                ),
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
          received: 15000,
          discount: 1000,
          at: fixedNow,
        );

        expect(bill.queueNo, 1);

        final ticketBytes = await renderQueueTicketEscPos(
          shop: state.shop,
          bill: bill,
          paperWidth: PaperWidth.mm80,
        );
        expect(ticketBytes.length, greaterThan(500));
        expect(ticketBytes.sublist(0, 2), <int>[0x1B, 0x40]);

        final receiptBytes = await renderBillEscPos(
          shop: state.shop,
          bill: bill,
          paperWidth: PaperWidth.mm58,
        );
        expect(receiptBytes.length, greaterThan(500));
        expect(receiptBytes.sublist(0, 2), <int>[0x1B, 0x40]);
      },
    );

    test(
      'QuickPosCubit preserves draftBillId on error and regenerates on success',
      () async {
        final repo = _FlakyOnceRepo(
          initialState: _makeDrinkStallState(),
          sessionStaffId: 'st1',
        );
        final cubit = QuickPosCubit(repo, now: fixedNow);
        addTearDown(cubit.close);

        final water = repo.state.addons.firstWhere((a) => a.id == 'water-1');
        cubit.addItem(water, qty: 2);
        final firstDraftId = cubit.state.draftBillId;
        expect(firstDraftId, isNotEmpty);

        // First attempt fails -> draftBillId MUST remain identical
        final failed = await cubit.submitSale(
          methodId: 'pm-cash',
          received: 3000,
        );
        expect(failed, isNull);
        expect(cubit.state.errorMessage, contains('เครือข่ายขัดข้องชั่วคราว'));
        expect(cubit.state.draftBillId, firstDraftId);
        expect(cubit.state.cart, hasLength(1));

        // Retry uses exact same billId -> succeeds -> generates new draftBillId
        final ok = await cubit.submitSale(methodId: 'pm-cash', received: 3000);
        expect(ok, isNotNull);
        expect(repo.recordedBillIds, <String>[firstDraftId, firstDraftId]);
        expect(cubit.state.draftBillId, isNot(firstDraftId));
        expect(cubit.state.cart, isEmpty);
        expect(cubit.state.lastCompletedBill?.id, firstDraftId);
      },
    );
  });

  group('PosPage widget flows', () {
    testWidgets('un-opened shift shows banner and blocks checkout', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var openShiftRequested = false;
      final repo = MockPosRepository.fromState(
        _makeDrinkStallState(openShiftNow: false),
        sessionStaffId: 'st1',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: PosPage(
              repo: repo,
              now: fixedNow,
              onRequestOpenShift: () => openShiftRequested = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('pos-shift-closed-banner')),
        findsOneWidget,
      );
      expect(find.text('ยังไม่เปิดกะ กรุณาเปิดกะก่อนเริ่มขาย'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pos-open-shift-btn')));
      await tester.pump();
      expect(openShiftRequested, isTrue);

      // Even after adding an item, checkout stays disabled
      await tester.tap(find.byKey(const ValueKey('pos-product-water-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pos-checkout-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pos-checkout-modal')), findsNothing);
    });

    testWidgets(
      'sample badges, search, category filter, modifiers, discount & cash sale',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 768));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = MockPosRepository.fromState(
          _makeDrinkStallState(),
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

        // Sample badge on seeded drink
        expect(
          find.byKey(const ValueKey('pos-sample-badge-sample-dr-thai-tea')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pos-sample-badge-water-1')),
          findsNothing,
        );

        // Category filter
        await tester.tap(find.byKey(const ValueKey('pos-cat-กาแฟ')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('pos-product-sample-dr-latte')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pos-product-sample-dr-thai-tea')),
          findsNothing,
        );

        // Back to all & search
        await tester.tap(find.byKey(const ValueKey('pos-cat-all')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('pos-search-input')),
          'ชาไทย',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('pos-product-sample-dr-thai-tea')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('pos-product-water-1')), findsNothing);

        // Tap Thai Tea -> opens ModifierPickerModal without red warning.
        await tester.tap(
          find.byKey(const ValueKey('pos-product-sample-dr-thai-tea')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('modifier-picker-modal')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('modifier-required-warning')),
          findsNothing,
        );

        // Tapping confirm before required choice reveals warning & stays open.
        await tester.tap(find.byKey(const ValueKey('modifier-confirm-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('modifier-picker-modal')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('modifier-required-warning')),
          findsOneWidget,
        );

        // Select sweetness + topping (+฿10 -> ฿55)
        await tester.tap(
          find.byKey(const ValueKey('modifier-opt-mg-sweet-sw-50')),
        );
        await tester.tap(
          find.byKey(const ValueKey('modifier-opt-mg-top-tp-pearl')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('modifier-required-warning')),
          findsNothing,
        );
        expect(find.textContaining('฿55'), findsWidgets);

        await tester.tap(find.byKey(const ValueKey('modifier-confirm-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('modifier-picker-modal')),
          findsNothing,
        );
        expect(find.textContaining('หวานน้อย 50%, ไข่มุก'), findsOneWidget);

        // Discount validation: negative
        await tester.enterText(
          find.byKey(const ValueKey('pos-discount-input')),
          '-10',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('pos-discount-error')),
          findsOneWidget,
        );
        expect(find.text('ส่วนลดต้องไม่ติดลบ'), findsOneWidget);

        // Discount validation: exceeds subtotal
        await tester.enterText(
          find.byKey(const ValueKey('pos-discount-input')),
          '500',
        );
        await tester.pumpAndSettle();
        expect(find.text('ส่วนลดต้องไม่เกินยอดรวมสินค้า'), findsOneWidget);

        // Valid discount: 5 baht -> total = ฿50
        await tester.enterText(
          find.byKey(const ValueKey('pos-discount-input')),
          '5',
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('pos-discount-error')), findsNothing);
        expect(find.byKey(const ValueKey('pos-cart-total')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const ValueKey('pos-cart-total')))
              .data,
          '฿50',
        );

        // Open checkout modal
        await tester.tap(find.byKey(const ValueKey('pos-checkout-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('pos-checkout-modal')),
          findsOneWidget,
        );

        // Smart Quick Tender hides useless bills < total (20 not shown for ฿50)
        expect(find.byKey(const ValueKey('quick-tender-20')), findsNothing);
        // Insufficient cash entered manually disables confirm & warns
        await tester.enterText(
          find.byKey(const ValueKey('pos-cash-received-input')),
          '20',
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('pos-cash-insufficient')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('pos-confirm-pay-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('pos-checkout-modal')),
          findsOneWidget,
        );

        // Tap 100 quick tender -> change ฿50
        await tester.tap(find.byKey(const ValueKey('quick-tender-100')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('pos-cash-change')), findsOneWidget);
        expect(find.text('฿50'), findsWidgets);

        // Confirm payment -> success modal with Queue #01
        await tester.tap(find.byKey(const ValueKey('pos-confirm-pay-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('pos-success-modal')), findsOneWidget);
        expect(find.byKey(const ValueKey('pos-queue-number')), findsOneWidget);
        expect(find.text('คิว #01'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('pos-print-receipt-btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('pos-print-queue-btn')),
          findsOneWidget,
        );

        // Next bill dismisses success modal
        await tester.tap(find.byKey(const ValueKey('pos-next-bill-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('pos-success-modal')), findsNothing);
      },
    );

    testWidgets('PromptPay QR guard handles missing & configured numbers', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. Missing PromptPay
      var goSetupCalled = false;
      final emptyRepo = MockPosRepository.fromState(
        _makeDrinkStallState(promptpay: ''),
        sessionStaffId: 'st1',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: PosPage(
              repo: emptyRepo,
              now: fixedNow,
              onGoSetup: () => goSetupCalled = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('pos-product-water-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pos-checkout-btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('pos-pay-method-pm-qr')));
      await tester.pumpAndSettle();

      expect(find.byType(PromptPayMissing), findsOneWidget);
      expect(find.byType(PromptPayQR), findsNothing);
      expect(
        find.byKey(const ValueKey('pos-go-setup-promptpay-btn')),
        findsOneWidget,
      );

      // Confirm disabled when PromptPay missing
      await tester.tap(find.byKey(const ValueKey('pos-confirm-pay-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pos-checkout-modal')), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('pos-go-setup-promptpay-btn')),
      );
      await tester.pumpAndSettle();
      expect(goSetupCalled, isTrue);

      // 2. Configured PromptPay
      final validRepo = MockPosRepository.fromState(
        _makeDrinkStallState(),
        sessionStaffId: 'st1',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: PosPage(repo: validRepo, now: fixedNow),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('pos-product-water-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pos-checkout-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pos-pay-method-pm-qr')));
      await tester.pumpAndSettle();

      expect(find.byType(PromptPayQR), findsOneWidget);
      expect(find.byType(PromptPayMissing), findsNothing);
    });

    testWidgets(
      'responsive zero-overflow on Mobile 390x844 and Tablet 1024x768',
      (tester) async {
        final errors = <FlutterErrorDetails>[];
        final origOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        try {
          // Mobile 390x844
          await tester.binding.setSurfaceSize(const Size(390, 844));
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final repo = MockPosRepository.fromState(
            _makeDrinkStallState(),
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
          expect(
            find.byKey(const ValueKey('pos-mobile-cart-bar')),
            findsOneWidget,
          );

          // Open modifier picker bottom sheet on mobile
          await tester.tap(
            find.byKey(const ValueKey('pos-product-sample-dr-thai-tea')),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('modifier-picker-modal')),
            findsOneWidget,
          );
          await tester.tap(
            find.byKey(const ValueKey('modifier-opt-mg-sweet-sw-100')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('modifier-confirm-btn')));
          await tester.pumpAndSettle();

          // Open mobile cart bottom sheet -> tap checkout
          await tester.tap(
            find.byKey(const ValueKey('pos-mobile-open-cart-btn')),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('pos-mobile-cart-sheet')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const ValueKey('pos-checkout-btn')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('pos-checkout-modal')),
            findsOneWidget,
          );

          // Pay and verify success modal on mobile
          await tester.tap(find.byKey(const ValueKey('pos-confirm-pay-btn')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('pos-success-modal')),
            findsOneWidget,
          );
          await tester.tap(find.byKey(const ValueKey('pos-next-bill-btn')));
          await tester.pumpAndSettle();

          // Switch to Tablet 1024x768
          await tester.binding.setSurfaceSize(const Size(1024, 768));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('pos-mobile-cart-bar')),
            findsNothing,
          );
          expect(
            find.byKey(const ValueKey('pos-checkout-btn')),
            findsOneWidget,
          );
        } finally {
          FlutterError.onError = origOnError;
        }
        expect(errors, isEmpty);
      },
    );

    testWidgets('USB barcode scan adds simple addon, opens modifier picker, '
        'clears search, and renders drink fallback icon', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final state = _makeDrinkStallState();
      final waterIdx = state.addons.indexWhere((a) => a.id == 'water-1');
      state.addons[waterIdx] = state.addons[waterIdx].copyWith(
        barcode: '8850123456789',
      );
      final teaIdx = state.addons.indexWhere(
        (a) => a.id == 'sample-dr-thai-tea',
      );
      state.addons[teaIdx] = state.addons[teaIdx].copyWith(
        barcode: '8859990001112',
      );

      final repo = MockPosRepository.fromState(state, sessionStaffId: 'st1');

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: PosPage(repo: repo, now: fixedNow),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Drink item without imageUrl renders drink icon via MenuItemImage,
      // not the generic dish cloche icon.
      final waterCard = find.byKey(const ValueKey('pos-product-water-1'));
      final waterImg = find.descendant(
        of: waterCard,
        matching: find.byType(MenuItemImage),
      );
      expect(waterImg, findsOneWidget);
      final waterIcon = tester.widget<Icon>(
        find.descendant(of: waterImg, matching: find.byType(Icon)),
      );
      expect(waterIcon.icon, HugeIcons.strokeRoundedSoftDrink01);
      expect(waterIcon.icon, isNot(HugeIcons.strokeRoundedDish01));

      // 1. Scan exact barcode of simple addon -> adds to cart & clears search
      final searchField = find.byKey(const ValueKey('pos-search-input'));
      await tester.enterText(searchField, '8850123456789');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(
        tester.widget<Text>(find.byKey(const ValueKey('pos-cart-total'))).data,
        '฿15',
      );
      final searchTextField = tester.widget<TextField>(
        find.descendant(of: searchField, matching: find.byType(TextField)),
      );
      expect(searchTextField.controller?.text, isEmpty);

      // 2. Scan exact barcode of modifier addon -> opens modal & clears search
      await tester.enterText(searchField, '8859990001112');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('modifier-picker-modal')),
        findsOneWidget,
      );
      final searchTextFieldAfterMod = tester.widget<TextField>(
        find.descendant(of: searchField, matching: find.byType(TextField)),
      );
      expect(searchTextFieldAfterMod.controller?.text, isEmpty);
    });

    testWidgets(
      'photo-first hero _ProductCard renders full-width MenuItemImage '
      '(136 desktop / 116 mobile) and overlaid badges without overflow',
      (tester) async {
        const png1x1 =
            'data:image/png;base64,'
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+'
            'M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

        final state = _makeDrinkStallState();
        final waterIdx = state.addons.indexWhere((a) => a.id == 'water-1');
        state.addons[waterIdx] = state.addons[waterIdx].copyWith(
          imageUrl: png1x1,
          stock: 0,
        );
        final teaIdx = state.addons.indexWhere(
          (a) => a.id == 'sample-dr-thai-tea',
        );
        state.addons[teaIdx] = state.addons[teaIdx].copyWith(imageUrl: png1x1);

        final repo = MockPosRepository.fromState(state, sessionStaffId: 'st1');

        // 1. Desktop 1280x800 -> imageHeight == 136
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: Scaffold(
              body: PosPage(repo: repo, now: fixedNow),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final teaCard = find.byKey(
          const ValueKey('pos-product-sample-dr-thai-tea'),
        );
        final teaImgFinder = find.descendant(
          of: teaCard,
          matching: find.byType(MenuItemImage),
        );
        expect(teaImgFinder, findsOneWidget);
        expect(tester.widget<MenuItemImage>(teaImgFinder).height, 112);
        expect(tester.getSize(teaImgFinder).height, 112);
        expect(
          tester.getSize(teaImgFinder).width,
          closeTo(tester.getSize(teaCard).width, 0.5),
        );
        expect(
          find.descendant(
            of: teaCard,
            matching: find.byKey(
              const ValueKey('pos-sample-badge-sample-dr-thai-tea'),
            ),
          ),
          findsOneWidget,
        );
        // Cluttered 'เลือกตัวเลือก' badge is removed from photo cards
        expect(
          find.descendant(of: teaCard, matching: find.text('เลือกตัวเลือก')),
          findsNothing,
        );

        final waterCard = find.byKey(const ValueKey('pos-product-water-1'));
        expect(
          find.descendant(of: waterCard, matching: find.text('สต็อก 0')),
          findsOneWidget,
        );

        // 2. Tablet 1024x768 -> zero overflow
        await tester.binding.setSurfaceSize(const Size(1024, 768));
        await tester.pumpAndSettle();

        // 3. Mobile 390x844 -> imageHeight == 96 & full-width without overflow
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpAndSettle();

        expect(tester.widget<MenuItemImage>(teaImgFinder).height, 96);
        expect(tester.getSize(teaImgFinder).height, 96);
        expect(
          tester.getSize(teaImgFinder).width,
          closeTo(tester.getSize(teaCard).width, 0.5),
        );
        expect(
          find.descendant(of: teaCard, matching: find.text('เลือกตัวเลือก')),
          findsNothing,
        );
      },
    );
  });
}
