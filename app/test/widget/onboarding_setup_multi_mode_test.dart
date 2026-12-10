import 'dart:io';

import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/printer/printer_hub.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/onboarding/data/device_session.dart';
import 'package:app/features/onboarding/presentation/onboarding_shell.dart';
import 'package:app/features/onboarding/presentation/owner_shop_step.dart';
import 'package:app/features/setup/presentation/pages/setup_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeDeviceSession implements DeviceSession {
  String? createdShopName;
  String? createdOwnerName;
  String? createdPin;
  BusinessType? createdBusinessType;
  bool? createdSeedTemplate;
  String? pairedShopIdArg;

  @override
  Future<List<OwnedShop>> ownerShops() async => const <OwnedShop>[];

  @override
  Future<String> createShop({
    required String shopName,
    required String ownerName,
    required String pin,
    BusinessType businessType = BusinessType.buffetClassic,
    bool seedTemplate = true,
  }) async {
    createdShopName = shopName;
    createdOwnerName = ownerName;
    createdPin = pin;
    createdBusinessType = businessType;
    createdSeedTemplate = seedTemplate;
    return 'shop-new-1';
  }

  @override
  Future<void> pairThisDevice(String shopId, String deviceName) async {
    pairedShopIdArg = shopId;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MockPosRepository _buildRepo({
  required DateTime fixedNow,
  bool closeAllShiftsAndTables = true,
}) {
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
  final repo = MockPosRepository.fromJsonStrings(
    jsonByName,
    now: fixedNow,
    sessionStaffId: 'st1',
  );
  if (closeAllShiftsAndTables) {
    final copy = repo.state.copy();
    copy.openTables.clear();
    for (final sh in copy.shifts) {
      sh.closedAt ??= fixedNow.toUtc().toIso8601String();
    }
    repo.importStateJson(
      MockPosRepository(initialState: copy).exportStateJson(),
    );
  }
  return repo;
}

Widget _wrapApp(Widget home) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.build(brightness: Brightness.light),
  home: Scaffold(body: home),
);

Future<void> _enterPinTwice(WidgetTester tester, String pin) async {
  for (var round = 0; round < 2; round++) {
    for (final ch in pin.split('')) {
      final keyFinder = find.descendant(
        of: find.byKey(const ValueKey('owner-pin-pad')),
        matching: find.text(ch),
      );
      await tester.ensureVisible(keyFinder);
      await tester.tap(keyFinder);
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }
}

void main() {
  final fixedNow = DateTime(2026, 11, 4, 12);

  group('OwnerShopStep multi-mode onboarding', () {
    testWidgets('renders 4 business type cards and forwards drink_stall + '
        'seedTemplate=true on mobile', (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final session = _FakeDeviceSession();
      String? pairedId;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(brightness: Brightness.light),
          home: OnboardingShell(
            child: OwnerShopStep(
              session: session,
              onPaired: (id) => pairedId = id,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('onboarding-mode-drink_stall')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('onboarding-mode-general_pos')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('onboarding-mode-buffet_classic')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('onboarding-mode-buffet_qr')),
        findsOneWidget,
      );

      final checkbox = tester.widget<Checkbox>(
        find.byKey(const ValueKey('onboarding-seed-template-checkbox')),
      );
      expect(checkbox.value, isTrue);
      expect(
        find.textContaining('นำเข้าชุดเมนู Template พร้อมขายทันที'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('shop-name-input')),
        'ร้านชาไทยป้าแจ๋ว',
      );
      await tester.enterText(
        find.byKey(const ValueKey('owner-name-input')),
        'ป้าแจ๋ว',
      );
      await tester.pump();

      final drinkCard = find.byKey(
        const ValueKey('onboarding-mode-drink_stall'),
      );
      await tester.ensureVisible(drinkCard);
      await tester.tap(drinkCard);
      await tester.pumpAndSettle();

      final nextBtn = find.byKey(const ValueKey('shop-next-btn'));
      await tester.ensureVisible(nextBtn);
      await tester.tap(nextBtn);
      await tester.pumpAndSettle();

      await _enterPinTwice(tester, '1234');

      expect(session.createdShopName, 'ร้านชาไทยป้าแจ๋ว');
      expect(session.createdOwnerName, 'ป้าแจ๋ว');
      expect(session.createdPin, '1234');
      expect(session.createdBusinessType, BusinessType.drinkStall);
      expect(session.createdSeedTemplate, isTrue);
      expect(pairedId, 'shop-new-1');
    });

    testWidgets(
      'unchecking seed template forwards seedTemplate=false on tablet',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 768));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final session = _FakeDeviceSession();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: OnboardingShell(
              child: OwnerShopStep(session: session, onPaired: (_) {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('shop-name-input')),
          'กาแฟสดหน้าปากซอย',
        );
        await tester.enterText(
          find.byKey(const ValueKey('owner-name-input')),
          'ต้น',
        );
        await tester.tap(
          find.byKey(const ValueKey('onboarding-mode-drink_stall')),
        );
        await tester.pump();

        final cb = find.byKey(
          const ValueKey('onboarding-seed-template-checkbox'),
        );
        await tester.ensureVisible(cb);
        await tester.tap(cb);
        await tester.pump();

        final nextBtn = find.byKey(const ValueKey('shop-next-btn'));
        await tester.ensureVisible(nextBtn);
        await tester.tap(nextBtn);
        await tester.pumpAndSettle();

        await _enterPinTwice(tester, '5678');

        expect(session.createdBusinessType, BusinessType.drinkStall);
        expect(session.createdSeedTemplate, isFalse);
      },
    );
  });

  group('SetupGuideCard checklist', () {
    setUp(() {
      PrinterHub.resetForTest(null, const PrinterSettings());
      SetupGuideCard.resetSkipPrinterForTest();
    });

    testWidgets('auto-checks promptpay & shift, collapses/expands, dismisses, '
        'and hides when dismissed', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var dismissed = false;
      final baseState = _buildRepo(fixedNow: fixedNow).state.copy()
        ..shop = const ShopConfig(name: 'ร้านตัวอย่าง')
        ..packages.clear()
        ..packages.add(
          const PackageItem(
            id: 'sample-1',
            name: 'แพ็กเกจตัวอย่าง',
            adultPrice: 29900,
            childPrice: 15900,
            isSample: true,
          ),
        )
        ..addons.clear()
        ..tables.clear()
        ..openTables.clear()
        ..shifts.clear()
        ..sales.clear();

      await tester.pumpWidget(
        _wrapApp(
          SetupGuideCard(
            posState: baseState,
            onGoShopSetup: () {},
            onGoMenuSetup: () {},
            onOpenShiftOrSell: () {},
            onDismiss: () => dismissed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('setup-guide-card')), findsOneWidget);
      expect(find.text('เริ่มต้นใช้งานร้านของคุณ (0/4)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('setup-guide-step-1-done')),
        findsNothing,
      );

      // Add PromptPay -> 1/4
      final withPromptpay = baseState.copy()
        ..shop = baseState.shop.copyWith(promptpay: '0812345678');
      await tester.pumpWidget(
        _wrapApp(
          SetupGuideCard(
            posState: withPromptpay,
            onGoShopSetup: () {},
            onGoMenuSetup: () {},
            onOpenShiftOrSell: () {},
            onDismiss: () => dismissed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('เริ่มต้นใช้งานร้านของคุณ (1/4)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('setup-guide-step-1-done')),
        findsOneWidget,
      );

      // Open shift -> 2/4
      final withShift = withPromptpay.copy();
      openShift(withShift, staffId: 'st1', floatAmount: 100000, now: fixedNow);
      await tester.pumpWidget(
        _wrapApp(
          SetupGuideCard(
            posState: withShift,
            onGoShopSetup: () {},
            onGoMenuSetup: () {},
            onOpenShiftOrSell: () {},
            onDismiss: () => dismissed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('เริ่มต้นใช้งานร้านของคุณ (2/4)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('setup-guide-step-4-done')),
        findsOneWidget,
      );

      // Collapse and expand
      await tester.tap(find.byKey(const ValueKey('setup-guide-toggle-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('setup-guide-step-1')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('setup-guide-toggle-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('setup-guide-step-1')), findsOneWidget);

      // Dismiss callback
      await tester.tap(find.byKey(const ValueKey('setup-guide-dismiss-btn')));
      await tester.pumpAndSettle();
      expect(dismissed, isTrue);

      // Hidden when setupGuideDismissed == true
      final hiddenState = withShift.copy()
        ..shop = withShift.shop.copyWith(setupGuideDismissed: true);
      await tester.pumpWidget(
        _wrapApp(
          SetupGuideCard(
            posState: hiddenState,
            onGoShopSetup: () {},
            onGoMenuSetup: () {},
            onOpenShiftOrSell: () {},
            onDismiss: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('setup-guide-card')), findsNothing);
    });

    testWidgets('starts collapsed in compact 1-line bar on mobile (< 640) and '
        'quick-counter modes, and expands on tap', (tester) async {
      final drinkState = _buildRepo(fixedNow: fixedNow).state.copy()
        ..shop = const ShopConfig(
          name: 'ร้านน้ำปั่น',
          businessType: BusinessType.drinkStall,
        )
        ..addons.clear()
        ..shifts.clear()
        ..sales.clear();

      // 1. Desktop quick-counter mode (/pos): starts collapsed
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _wrapApp(
          SetupGuideCard(
            key: const ValueKey('guide-drink-desktop'),
            posState: drinkState,
            onGoShopSetup: () {},
            onGoMenuSetup: () {},
            onOpenShiftOrSell: () {},
            onDismiss: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('setup-guide-compact-bar')),
        findsOneWidget,
      );
      expect(find.text('ตั้งค่าร้านเริ่มต้น (0/4)'), findsOneWidget);
      expect(find.byKey(const ValueKey('setup-guide-step-1')), findsNothing);

      // Tap compact bar to expand
      await tester.tap(find.byKey(const ValueKey('setup-guide-compact-bar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('setup-guide-step-1')), findsOneWidget);

      // 2. Mobile viewport (< 640) even in buffet_classic: starts collapsed
      await tester.binding.setSurfaceSize(const Size(390, 844));
      final buffetState = _buildRepo(fixedNow: fixedNow).state.copy()
        ..shop = const ShopConfig(name: 'ร้านหมูกระทะ')
        ..packages.clear()
        ..shifts.clear()
        ..sales.clear();
      await tester.pumpWidget(
        _wrapApp(
          SetupGuideCard(
            key: const ValueKey('guide-buffet-mobile'),
            posState: buffetState,
            onGoShopSetup: () {},
            onGoMenuSetup: () {},
            onOpenShiftOrSell: () {},
            onDismiss: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('setup-guide-compact-bar')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('setup-guide-step-1')), findsNothing);
    });

    testWidgets(
      'buffet_qr checks real qrMenuItems for step 2 and skip-printer lets user '
      'complete 4/4',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final state = _buildRepo(fixedNow: fixedNow).state.copy()
          ..shop = const ShopConfig(
            name: 'ร้านชาบู QR',
            promptpay: '0812345678',
            businessType: BusinessType.buffetQr,
          )
          ..packages.clear()
          ..packages.add(
            const PackageItem(
              id: 'sample-pk',
              name: 'แพ็กเกจตัวอย่าง',
              adultPrice: 29900,
              childPrice: 15900,
              isSample: true,
            ),
          )
          ..qrMenuItems.clear()
          ..qrMenuItems.add(
            const QrMenuItem(id: 'qr-real-1', name: 'สันคอหมูสไลด์'),
          )
          ..shifts.clear()
          ..sales.clear();

        await tester.pumpWidget(
          _wrapApp(
            SetupGuideCard(
              posState: state,
              onGoShopSetup: () {},
              onGoMenuSetup: () {},
              onOpenShiftOrSell: () {},
              onDismiss: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Step 1 (promptpay) + Step 2 (real qrMenuItem) done -> 2/4
        expect(find.text('เริ่มต้นใช้งานร้านของคุณ (2/4)'), findsOneWidget);
        expect(
          find.text('เพิ่มแพ็กเกจหรือเมนู QR จริงของร้าน'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('setup-guide-step-2-done')),
          findsOneWidget,
        );

        // Tap "ข้ามขั้นนี้" on Step 3 -> 3/4 and shows skipped label
        final skipBtn = find.byKey(
          const ValueKey('setup-guide-skip-printer-btn'),
        );
        expect(skipBtn, findsOneWidget);
        await tester.tap(skipBtn);
        await tester.pumpAndSettle();

        expect(find.text('เริ่มต้นใช้งานร้านของคุณ (3/4)'), findsOneWidget);
        expect(find.text('ข้ามแล้ว (ไม่ใช้เครื่องพิมพ์)'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('setup-guide-step-3-done')),
          findsOneWidget,
        );
        expect(skipBtn, findsNothing);

        // Open shift -> 4/4 -> card hides automatically
        final allDoneState = state.copy();
        openShift(
          allDoneState,
          staffId: 'st1',
          floatAmount: 100000,
          now: fixedNow,
        );
        await tester.pumpWidget(
          _wrapApp(
            SetupGuideCard(
              posState: allDoneState,
              onGoShopSetup: () {},
              onGoMenuSetup: () {},
              onOpenShiftOrSell: () {},
              onDismiss: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('setup-guide-card')), findsNothing);
      },
    );
  });

  group('SetupPage POS Mode Switcher & Clear Sample Data', () {
    testWidgets(
      'locks mode switching with Thai guard banner and shortcut buttons '
      'when shift/table open',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildRepo(
          fixedNow: fixedNow,
          closeAllShiftsAndTables: false,
        );
        // Ensure both an open shift and an open table exist
        if (openShiftOf(repo.state) == null) {
          await repo.openCashShift(
            staffId: 'st1',
            floatAmount: 100000,
            now: fixedNow,
          );
        }
        if (repo.state.openTables.isEmpty) {
          await repo.sendOrderRound(
            table: repo.state.tables.first,
            cart: TableTotals(a: 2),
            staff: repo.state.staff.first,
            timing: 'after',
            packageId: repo.state.packages.first.id,
            notes: '',
            now: fixedNow,
          );
        }

        var wentShift = false;
        var wentTables = false;

        await tester.pumpWidget(
          _wrapApp(
            SetupPage(
              repo: repo,
              onGoShift: () => wentShift = true,
              onGoTables: () => wentTables = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('setup-mode-switcher-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('setup-mode-guard-banner')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('setup-mode-go-shift-btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('setup-mode-go-tables-btn')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('setup-mode-go-shift-btn')));
        await tester.tap(
          find.byKey(const ValueKey('setup-mode-go-tables-btn')),
        );
        await tester.pumpAndSettle();
        expect(wentShift, isTrue);
        expect(wentTables, isTrue);

        // Mode cannot be switched while locked
        await tester.tap(
          find.byKey(const ValueKey('setup-mode-card-drink_stall')),
        );
        await tester.tap(find.byKey(const ValueKey('setup-mode-apply-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('setup-mode-switch-confirm')),
          findsNothing,
        );
        expect(repo.state.shop.businessType, BusinessType.buffetClassic);
      },
    );

    testWidgets('switches mode with non-destructive confirm modal '
        'and optional seed checkbox', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = _buildRepo(fixedNow: fixedNow);
      final billsBefore = repo.state.sales.length;

      await tester.pumpWidget(_wrapApp(SetupPage(repo: repo)));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('setup-mode-guard-banner')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey('setup-mode-card-drink_stall')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('setup-mode-apply-btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('setup-mode-switch-confirm')),
        findsOneWidget,
      );
      expect(
        find.textContaining('ข้อมูลเมนู โต๊ะ และบิลเดิมทั้งหมดจะไม่ถูกลบ'),
        findsOneWidget,
      );
      final seedCb = tester.widget<Checkbox>(
        find.byKey(const ValueKey('setup-mode-seed-checkbox')),
      );
      expect(seedCb.value, isFalse);
      expect(
        find.text('นำเข้าชุดเมนู Template พร้อมขายของโหมดใหม่ด้วย'),
        findsOneWidget,
      );

      // Opt in to seed ready-to-sell drink_stall template items
      await tester.tap(find.byKey(const ValueKey('setup-mode-seed-checkbox')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('setup-mode-confirm-yes-btn')),
      );
      await tester.pumpAndSettle();

      expect(repo.state.shop.businessType, BusinessType.drinkStall);
      expect(repo.state.sales.length, billsBefore);
      final thaiTea = repo.state.addons.firstWhere((a) => a.name == 'ชาไทย');
      expect(thaiTea.isSample, isFalse);
      expect(thaiTea.cost, 0);
    });

    testWidgets('clears sample data via confirm modal and shows Thai guard '
        'when sample table is open', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = _buildRepo(fixedNow: fixedNow);
      await repo.seedBusinessTemplate(
        BusinessType.buffetClassic,
        asSample: true,
      );
      final nonSamplePkgCount = repo.state.packages
          .where((p) => !p.isSample)
          .length;
      expect(repo.state.packages.any((p) => p.isSample), isTrue);
      expect(repo.state.tables.any((t) => t.isSample), isTrue);

      await tester.pumpWidget(_wrapApp(SetupPage(repo: repo)));
      await tester.pumpAndSettle();

      final clearBtn = find.byKey(const ValueKey('setup-clear-sample-btn'));
      expect(clearBtn, findsOneWidget);
      await tester.ensureVisible(clearBtn);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('setup-clear-sample-confirm')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('setup-clear-sample-confirm-yes-btn')),
      );
      await tester.pumpAndSettle();

      expect(repo.state.packages.any((p) => p.isSample), isFalse);
      expect(repo.state.addons.any((a) => a.isSample), isFalse);
      expect(repo.state.tables.any((t) => t.isSample), isFalse);
      expect(repo.state.packages.length, nonSamplePkgCount);

      // Re-seed and open a sample table -> clearSampleData must show guard
      await repo.seedBusinessTemplate(
        BusinessType.buffetClassic,
        asSample: true,
      );
      final sampleTable = repo.state.tables.firstWhere((t) => t.isSample);
      await repo.sendOrderRound(
        table: sampleTable,
        cart: TableTotals(a: 2),
        staff: repo.state.staff.first,
        timing: 'after',
        packageId: repo.state.packages.first.id,
        notes: '',
        now: fixedNow,
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(clearBtn);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('setup-clear-sample-confirm-yes-btn')),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('ยังมีโต๊ะตัวอย่างเปิดใช้งานอยู่'),
        findsOneWidget,
      );
      expect(repo.state.tables.any((t) => t.isSample), isTrue);
    });

    testWidgets(
      'general_pos shows table-map switch and saves generalPosUseTables on '
      'toggle ON and OFF',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildRepo(fixedNow: fixedNow);
        await tester.pumpWidget(_wrapApp(SetupPage(repo: repo)));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('setup-mode-card-general_pos')),
        );
        await tester.pumpAndSettle();

        final sw = find.byKey(
          const ValueKey('setup-general-use-tables-switch'),
        );
        expect(sw, findsOneWidget);
        expect(
          find.byKey(const ValueKey('setup-general-tables-info-note')),
          findsNothing,
        );

        await tester.tap(sw);
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('setup-mode-apply-btn')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('setup-mode-confirm-yes-btn')),
        );
        await tester.pumpAndSettle();

        expect(repo.state.shop.businessType, BusinessType.generalPos);
        expect(repo.state.shop.generalPosUseTables, isTrue);

        // Toggle back OFF and verify apply button sets false
        await tester.tap(sw);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('setup-mode-apply-btn')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('setup-mode-confirm-yes-btn')),
        );
        await tester.pumpAndSettle();

        expect(repo.state.shop.businessType, BusinessType.generalPos);
        expect(repo.state.shop.generalPosUseTables, isFalse);
      },
    );

    testWidgets(
      'clearSampleData banner remains visible when only qrMenuItems has sample '
      'items and displays QR menu count',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildRepo(fixedNow: fixedNow)
          ..update((s) {
            s.packages.removeWhere((p) => p.isSample);
            s.addons.removeWhere((a) => a.isSample);
            s.tables.removeWhere((t) => t.isSample);
            s.qrMenuItems
              ..clear()
              ..addAll(const <QrMenuItem>[
                QrMenuItem(
                  id: 'qr-s1',
                  name: 'หมูสามชั้นตัวอย่าง',
                  isSample: true,
                ),
                QrMenuItem(
                  id: 'qr-s2',
                  name: 'เนื้อริบอายตัวอย่าง',
                  isSample: true,
                ),
              ]);
          });

        await tester.pumpWidget(_wrapApp(SetupPage(repo: repo)));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('setup-clear-sample-btn')),
          findsOneWidget,
        );
        expect(find.text('ข้อมูลตัวอย่างในร้าน (2 รายการ)'), findsOneWidget);
        expect(find.text('2 เมนู QR'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const ValueKey('setup-clear-sample-btn')),
        );
        await tester.tap(find.byKey(const ValueKey('setup-clear-sample-btn')));
        await tester.pumpAndSettle();

        expect(find.textContaining('2 เมนู QR'), findsWidgets);
        await tester.tap(
          find.byKey(const ValueKey('setup-clear-sample-confirm-yes-btn')),
        );
        await tester.pumpAndSettle();

        expect(repo.state.qrMenuItems.any((m) => m.isSample), isFalse);
        expect(
          find.byKey(const ValueKey('setup-clear-sample-btn')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'SetupNavSidebar wraps cleanly at 1280x800 in buffet_qr mode without '
      'clipping suppliers tab',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildRepo(fixedNow: fixedNow)
          ..update(
            (s) =>
                s.shop = s.shop.copyWith(businessType: BusinessType.buffetQr),
          );

        await tester.pumpWidget(_wrapApp(SetupPage(repo: repo)));
        await tester.pumpAndSettle();

        final suppliersTab = find.byKey(const ValueKey('setup-tab-suppliers'));
        expect(suppliersTab, findsOneWidget);
        final rect = tester.getRect(suppliersTab);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(1280));
        expect(find.byKey(const ValueKey('setup-tab-qrMenu')), findsOneWidget);
      },
    );

    testWidgets('drink_stall (non-buffet_qr) mode shows เมนู QR count in '
        'clear-samples confirm dialog when sample qrMenuItems exist', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = _buildRepo(fixedNow: fixedNow)
        ..update((s) {
          s.shop = s.shop.copyWith(businessType: BusinessType.drinkStall);
          s.packages.removeWhere((p) => p.isSample);
          s.addons.removeWhere((a) => a.isSample);
          s.tables.removeWhere((t) => t.isSample);
          s.qrMenuItems
            ..clear()
            ..addAll(const <QrMenuItem>[
              QrMenuItem(
                id: 'qr-s1',
                name: 'หมูสามชั้นตัวอย่าง',
                isSample: true,
              ),
              QrMenuItem(
                id: 'qr-s2',
                name: 'เนื้อริบอายตัวอย่าง',
                isSample: true,
              ),
            ]);
        });

      await tester.pumpWidget(_wrapApp(SetupPage(repo: repo)));
      await tester.pumpAndSettle();

      final clearBtn = find.byKey(const ValueKey('setup-clear-sample-btn'));
      expect(clearBtn, findsOneWidget);
      await tester.ensureVisible(clearBtn);
      await tester.tap(clearBtn);
      await tester.pumpAndSettle();

      final confirm = find.byKey(const ValueKey('setup-clear-sample-confirm'));
      expect(confirm, findsOneWidget);
      expect(
        find.descendant(
          of: confirm,
          matching: find.textContaining('2 เมนู QR'),
        ),
        findsOneWidget,
      );
    });
  });

  group('SetupTemplateImportCard selective ready-to-sell import', () {
    testWidgets(
      'imports ready-to-sell items (isSample=false, cost=0), unchecks tables '
      'by default when tables exist, skips duplicates, and hides sample banner',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildRepo(fixedNow: fixedNow)
          ..update((s) {
            s.packages.clear();
            s.addons.clear();
            s.qrMenuItems.clear();
            // Shop already has 1 table -> tables checkbox should default false
            s.tables
              ..clear()
              ..add(
                const DiningTable(
                  id: 't-own-1',
                  name: 'A1',
                  seats: 4,
                  zone: 'ในร้าน',
                ),
              );
          });

        await tester.pumpWidget(_wrapApp(SetupPage(repo: repo)));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('setup-template-import-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('setup-clear-sample-btn')),
          findsNothing,
        );
        expect(
          find.textContaining('สินค้าที่นำเข้าจะตั้งต้นทุนเป็น 0฿'),
          findsOneWidget,
        );

        final tablesCb = tester.widget<Checkbox>(
          find.byKey(const ValueKey('setup-template-include-tables')),
        );
        expect(tablesCb.value, isFalse);

        final importBtn = find.byKey(
          const ValueKey('setup-template-import-btn'),
        );
        await tester.ensureVisible(importBtn);
        await tester.tap(importBtn);
        await tester.pumpAndSettle();

        expect(repo.state.tables.length, 1);
        expect(repo.state.packages.length, 2);
        expect(repo.state.addons.length, 3);
        expect(repo.state.packages.every((p) => !p.isSample), isTrue);
        expect(
          repo.state.addons.every((a) => !a.isSample && a.cost == 0),
          isTrue,
        );
        expect(
          find.byKey(const ValueKey('setup-clear-sample-btn')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('setup-template-import-result')),
          findsOneWidget,
        );
        expect(find.textContaining('นำเข้าเพิ่ม 5 รายการ'), findsWidgets);

        // Tap import again -> all 5 items skipped, no duplicates added
        await tester.ensureVisible(importBtn);
        await tester.tap(importBtn);
        await tester.pumpAndSettle();

        expect(repo.state.packages.length, 2);
        expect(repo.state.addons.length, 3);
        expect(
          find.textContaining('มีรายการในชุด Template นี้อยู่ครบแล้ว'),
          findsWidgets,
        );
      },
    );

    testWidgets(
      'buffet_qr with 0 tables defaults tables checkbox to true and allows '
      'unchecking tables while importing QR menu',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _buildRepo(fixedNow: fixedNow)
          ..update((s) {
            s.shop = s.shop.copyWith(businessType: BusinessType.buffetQr);
            s.packages.clear();
            s.addons.clear();
            s.tables.clear();
            s.qrMenuItems.clear();
          });

        await tester.pumpWidget(_wrapApp(SetupPage(repo: repo)));
        await tester.pumpAndSettle();

        final tablesCbFinder = find.byKey(
          const ValueKey('setup-template-include-tables'),
        );
        expect(tester.widget<Checkbox>(tablesCbFinder).value, isTrue);

        await tester.ensureVisible(tablesCbFinder);
        await tester.tap(tablesCbFinder);
        await tester.pumpAndSettle();
        expect(tester.widget<Checkbox>(tablesCbFinder).value, isFalse);

        final importBtn = find.byKey(
          const ValueKey('setup-template-import-btn'),
        );
        await tester.ensureVisible(importBtn);
        await tester.tap(importBtn);
        await tester.pumpAndSettle();

        expect(repo.state.tables, isEmpty);
        expect(repo.state.packages.length, 2);
        expect(repo.state.addons.length, 3);
        expect(repo.state.qrMenuItems.length, 12);
        expect(repo.state.qrMenuItems.every((q) => !q.isSample), isTrue);
      },
    );
  });
}
