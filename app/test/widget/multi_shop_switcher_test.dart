import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:app/core/data/local/connection_monitor.dart';
import 'package:app/core/data/local/local_db.dart';
import 'package:app/core/data/local/outbox_queue.dart';
import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/di/injection.dart';
import 'package:app/core/sync/sync_center.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/auth/presentation/cubit/auth_cubit.dart';
import 'package:app/features/auth/presentation/pages/login_page.dart';
import 'package:app/features/auth/presentation/widgets/switch_shop_dialog.dart';
import 'package:app/features/onboarding/data/device_session.dart';
import 'package:app/features/onboarding/presentation/onboarding_app.dart';
import 'package:app/features/onboarding/presentation/onboarding_shell.dart';
import 'package:app/features/onboarding/presentation/owner_shop_step.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeDeviceSession implements DeviceSession {
  new({
    List<OwnedShop> shops = const <OwnedShop>[],
    this.isOwnerSignedIn = true,
    String? email = 'owner@keptoh.app',
  }) : shops = List<OwnedShop>.from(shops),
       _ownerEmail = email;

  final List<OwnedShop> shops;
  @override
  final bool isOwnerSignedIn;
  final String? _ownerEmail;
  final ValueNotifier<bool> _busy = ValueNotifier<bool>(false);

  String? pairedShopIdArg;
  String? createdShopName;
  String? createdOwnerName;
  String? createdPin;
  BusinessType? createdBusinessType;
  bool? createdSeedTemplate;
  int switchShopCalls = 0;
  int leaveShopSignOutCalls = 0;
  String? verifiedStaffId;
  String? verifiedPin;
  PinSignInResult nextVerifyResult = PinSignInResult.success;
  final List<String> archivedShopIds = <String>[];
  Exception? archiveError;

  @override
  ValueListenable<bool> get busy => _busy;

  @override
  String? get ownerEmail => isOwnerSignedIn ? _ownerEmail : null;

  @override
  Future<String?> pairedShopId() async => null;

  @override
  Future<List<OwnedShop>> ownerShops() async => List<OwnedShop>.from(shops);

  @override
  Future<void> archiveShop(String shopId) async {
    if (archiveError != null) throw archiveError!;
    archivedShopIds.add(shopId);
    shops.removeWhere((s) => s.id == shopId);
  }

  @override
  Future<void> pairThisDevice(String shopId, String deviceName) async {
    pairedShopIdArg = shopId;
  }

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
    return 'shop-created-1';
  }

  @override
  Future<PinSignInResult> verifyOwnerPin(String staffId, String pin) async {
    verifiedStaffId = staffId;
    verifiedPin = pin;
    return nextVerifyResult;
  }

  @override
  Future<void> switchShop() async {
    switchShopCalls++;
  }

  @override
  Future<void> leaveShop({bool signOutOwner = true}) async {
    if (signOutOwner) {
      leaveShopSignOutCalls++;
    } else {
      switchShopCalls++;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MockPosRepository _loadRepo() {
  final fixedNow = DateTime(2026, 11, 4, 12);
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
  return MockPosRepository.fromJsonStrings(jsonByName, now: fixedNow);
}

Future<void> _tapPadDigits(
  WidgetTester tester,
  Key padKey,
  String digits,
) async {
  for (final ch in digits.split('')) {
    final keyFinder = find.descendant(
      of: find.byKey(padKey),
      matching: find.text(ch),
    );
    await tester.ensureVisible(keyFinder);
    await tester.tap(keyFinder);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() async {
    await sl.reset();
  });

  group('OwnerShopStep multi-shop & add new shop flow', () {
    const existingShops = <OwnedShop>[
      OwnedShop(id: 's-buffet', name: 'หมูกระทะริมน้ำ'),
      OwnedShop(
        id: 's-drink',
        name: 'ชาไทยหน้ามอ',
        businessType: BusinessType.drinkStall,
      ),
      OwnedShop(
        id: 's-pos',
        name: 'ตามสั่งแม่ศรี',
        businessType: BusinessType.generalPos,
      ),
    ];

    for (final (label, size) in <(String, Size)>[
      ('mobile', const Size(390, 844)),
      ('desktop', const Size(1280, 800)),
    ]) {
      testWidgets(
        'renders shop list with Thai businessType badges and add-new-shop '
        'button on $label without overflow',
        (tester) async {
          await tester.binding.setSurfaceSize(size);
          addTearDown(() => tester.binding.setSurfaceSize(null));

          final session = _FakeDeviceSession(shops: existingShops);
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

          expect(find.byKey(const ValueKey('no-shop-hint')), findsNothing);
          expect(find.text('หมูกระทะริมน้ำ'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('shop-type-badge-s-buffet')),
            findsOneWidget,
          );
          expect(find.text(BusinessType.buffetClassic.label), findsOneWidget);
          expect(find.text(BusinessType.drinkStall.label), findsOneWidget);
          expect(find.text(BusinessType.generalPos.label), findsOneWidget);
          expect(
            find.byKey(const ValueKey('add-new-shop-btn')),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const ValueKey('use-shop-s-drink')));
          await tester.pumpAndSettle();

          expect(session.pairedShopIdArg, 's-drink');
          expect(pairedId, 's-drink');
        },
      );
    }

    testWidgets(
      'tapping + เพิ่มร้านค้าใหม่ opens create form, resets state on back, '
      'and creates + pairs new shop',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 768));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final session = _FakeDeviceSession(shops: existingShops);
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

        final addBtn = find.byKey(const ValueKey('add-new-shop-btn'));
        await tester.ensureVisible(addBtn);
        await tester.tap(addBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('no-shop-hint')), findsNothing);
        expect(
          find.byKey(const ValueKey('back-to-shop-list-btn')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey('shop-name-input')),
          'ร้านที่ต้องถูกรีเซ็ต',
        );
        await tester.enterText(
          find.byKey(const ValueKey('owner-name-input')),
          'เจ้าของชั่วคราว',
        );
        await tester.pump();

        final backBtn = find.byKey(const ValueKey('back-to-shop-list-btn'));
        await tester.ensureVisible(backBtn);
        await tester.tap(backBtn);
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('use-shop-s-buffet')), findsOneWidget);

        // Re-open create form: previous inputs must be cleared.
        await tester.ensureVisible(addBtn);
        await tester.tap(addBtn);
        await tester.pumpAndSettle();

        final shopField = tester.widget<AppTextInput>(
          find.byKey(const ValueKey('shop-name-input')),
        );
        final ownerField = tester.widget<AppTextInput>(
          find.byKey(const ValueKey('owner-name-input')),
        );
        expect(shopField.value, isEmpty);
        expect(ownerField.value, isEmpty);

        await tester.enterText(
          find.byKey(const ValueKey('shop-name-input')),
          'สาขาใหม่พาราไดซ์',
        );
        await tester.enterText(
          find.byKey(const ValueKey('owner-name-input')),
          'บอส',
        );
        await tester.pump();

        final qrCard = find.byKey(const ValueKey('onboarding-mode-buffet_qr'));
        await tester.ensureVisible(qrCard);
        await tester.tap(qrCard);
        await tester.pumpAndSettle();

        final nextBtn = find.byKey(const ValueKey('shop-next-btn'));
        await tester.ensureVisible(nextBtn);
        await tester.tap(nextBtn);
        await tester.pumpAndSettle();

        await _tapPadDigits(tester, const ValueKey('owner-pin-pad'), '2468');
        await _tapPadDigits(tester, const ValueKey('owner-pin-pad'), '2468');

        expect(session.createdShopName, 'สาขาใหม่พาราไดซ์');
        expect(session.createdOwnerName, 'บอส');
        expect(session.createdPin, '2468');
        expect(session.createdBusinessType, BusinessType.buffetQr);
        expect(session.pairedShopIdArg, 'shop-created-1');
        expect(pairedId, 'shop-created-1');
      },
    );
  });

  group('OwnerShopStep archive shop flow', () {
    const existingShops = <OwnedShop>[
      OwnedShop(id: 's-buffet', name: 'หมูกระทะริมน้ำ'),
      OwnedShop(
        id: 's-drink',
        name: 'ชาไทยหน้ามอ',
        businessType: BusinessType.drinkStall,
      ),
    ];

    testWidgets(
      'requires exact shop name match to confirm archive and reloads list',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final session = _FakeDeviceSession(shops: existingShops);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: OnboardingShell(
              child: OwnerShopStep(session: session, onPaired: (_) {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final deleteBtn = find.byKey(
          const ValueKey('archive-shop-btn-s-drink'),
        );
        expect(deleteBtn, findsOneWidget);
        await tester.ensureVisible(deleteBtn);
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('archive-shop-dialog')),
          findsOneWidget,
        );
        expect(
          find.text(
            'ร้านจะถูกซ่อนและยกเลิกการเชื่อมต่อเครื่อง POS ทั้งหมด '
            '(ประวัติบิลเดิมยังคงถูกเก็บไว้ตามกฎหมาย)',
          ),
          findsOneWidget,
        );

        // Confirm button disabled initially and when typed name mismatches
        final confirmBtnFinder = find.byKey(
          const ValueKey('archive-shop-confirm-btn'),
        );
        expect(tester.widget<Btn>(confirmBtnFinder).disabled, isTrue);

        await tester.enterText(
          find.byKey(const ValueKey('archive-shop-name-input')),
          'ชาไทยผิดชื่อ',
        );
        await tester.pump();
        expect(tester.widget<Btn>(confirmBtnFinder).disabled, isTrue);
        expect(session.archivedShopIds, isEmpty);

        // Exact shop name enables confirm button
        await tester.enterText(
          find.byKey(const ValueKey('archive-shop-name-input')),
          'ชาไทยหน้ามอ',
        );
        await tester.pump();
        expect(tester.widget<Btn>(confirmBtnFinder).disabled, isFalse);

        await tester.tap(confirmBtnFinder);
        await tester.pumpAndSettle();

        expect(session.archivedShopIds, <String>['s-drink']);
        expect(find.byKey(const ValueKey('archive-shop-dialog')), findsNothing);
        expect(find.text('ชาไทยหน้ามอ'), findsNothing);
        expect(find.text('หมูกระทะริมน้ำ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'archiving the last remaining shop reveals the create-shop form',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(768, 1024));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final session = _FakeDeviceSession(
          shops: const <OwnedShop>[
            OwnedShop(id: 's-only', name: 'ร้านเดียวที่มี'),
          ],
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: OnboardingShell(
              child: OwnerShopStep(session: session, onPaired: (_) {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('archive-shop-btn-s-only')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('archive-shop-name-input')),
          'ร้านเดียวที่มี',
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey('archive-shop-confirm-btn')),
        );
        await tester.pumpAndSettle();

        expect(session.archivedShopIds, <String>['s-only']);
        expect(find.byKey(const ValueKey('shop-name-input')), findsOneWidget);
        expect(find.text('สร้างร้านของคุณ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'shows server error inside archive dialog and keeps shop in list',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(390, 844));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final session = _FakeDeviceSession(shops: existingShops)
          ..archiveError = const PostgrestException(
            message: 'ไม่สามารถลบร้านได้ขณะมีกะเปิดอยู่ กรุณาปิดกะทั้งหมดก่อน',
          );

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: OnboardingShell(
              child: OwnerShopStep(session: session, onPaired: (_) {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('archive-shop-btn-s-buffet')),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('archive-shop-name-input')),
          'หมูกระทะริมน้ำ',
        );
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey('archive-shop-confirm-btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('archive-shop-error')),
          findsOneWidget,
        );
        expect(
          find.text('ไม่สามารถลบร้านได้ขณะมีกะเปิดอยู่ กรุณาปิดกะทั้งหมดก่อน'),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('archive-shop-cancel-btn')));
        await tester.pumpAndSettle();
        expect(find.text('หมูกระทะริมน้ำ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('OnboardingApp switchShopFlow routing', () {
    testWidgets('enters ownerShop directly when owner is signed in', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final session = _FakeDeviceSession(
        shops: const <OwnedShop>[
          OwnedShop(
            id: 's1',
            name: 'ร้านสาขา 1',
            businessType: BusinessType.buffetQr,
          ),
        ],
      );

      await tester.pumpWidget(
        OnboardingApp(session: session, switchShopFlow: true),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('use-shop-s1')), findsOneWidget);
      expect(find.byKey(const ValueKey('choose-owner-btn')), findsNothing);
    });

    testWidgets('enters ownerLogin directly when owner is signed out', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final session = _FakeDeviceSession(isOwnerSignedIn: false);

      await tester.pumpWidget(
        OnboardingApp(session: session, switchShopFlow: true),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('owner-line-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('owner-google-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('choose-owner-btn')), findsNothing);
    });
  });

  group('LoginPage switch shop button & SwitchShopDialog security flow', () {
    testWidgets('hides switch-shop button when onSwitchShop is null', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = _loadRepo();
      final authCubit = AuthCubit(repo, now: DateTime(2026, 11, 4, 12));
      addTearDown(authCubit.close);

      await tester.pumpWidget(
        BlocProvider<AuthCubit>.value(
          value: authCubit,
          child: MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: const LoginPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('login-switch-shop-btn')), findsNothing);
    });

    testWidgets(
      'shows switch-shop button when onSwitchShop is provided and invokes it',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 768));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _loadRepo();
        final authCubit = AuthCubit(repo, now: DateTime(2026, 11, 4, 12));
        addTearDown(authCubit.close);
        var tapped = 0;

        await tester.pumpWidget(
          BlocProvider<AuthCubit>.value(
            value: authCubit,
            child: MaterialApp(
              theme: AppTheme.build(brightness: Brightness.light),
              home: LoginPage(onSwitchShop: () async => tapped++),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final btn = find.byKey(const ValueKey('login-switch-shop-btn'));
        expect(btn, findsOneWidget);
        await tester.tap(btn);
        await tester.pumpAndSettle();
        expect(tapped, 1);
      },
    );

    testWidgets('blocks switching when pending outbox entries exist', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = _loadRepo();
      final db = LocalDb(NativeDatabase.memory());
      addTearDown(db.close);
      final rows = StreamController<List<OutboxEntry>>.broadcast();
      addTearDown(rows.close);

      final center = SyncCenter(
        queue: OutboxQueue(db, shopId: 's1'),
        monitor: ConnectionMonitor(
          reachable: ValueNotifier<bool>(true),
          hasNetwork: const Stream<bool>.empty(),
          pendingCount: const Stream<int>.empty(),
        ),
        sendNow: () async {},
        shop: () => repo.state,
        entries: rows.stream,
      );
      sl.registerSingleton<SyncCenter>(center, dispose: (c) => c.dispose());
      rows.add(<OutboxEntry>[
        OutboxEntry(
          seq: 1,
          id: 'out-1',
          shopId: 's1',
          fn: 'settle_bill',
          params: jsonEncode(<String, dynamic>{'p_bill_id': 'b1'}),
          createdAt: DateTime(2026, 11, 8, 12),
          attempts: 0,
          rejected: false,
        ),
      ]);
      await tester.pump();

      final session = _FakeDeviceSession();
      final authCubit = AuthCubit(repo, now: DateTime(2026, 11, 4, 12));
      addTearDown(authCubit.close);

      await tester.pumpWidget(
        BlocProvider<AuthCubit>.value(
          value: authCubit,
          child: MaterialApp(
            theme: AppTheme.build(brightness: Brightness.light),
            home: Builder(
              builder: (ctx) => LoginPage(
                onSwitchShop: () => handleSwitchShopFromLogin(
                  ctx,
                  session: session,
                  repository: repo,
                  runAppFn: (_) async {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('login-switch-shop-btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('sync-guard-dialog')), findsOneWidget);
      expect(find.byKey(const ValueKey('switch-shop-dialog')), findsNothing);
      expect(session.switchShopCalls, 0);
    });

    testWidgets(
      'verifies owner PIN via server callback, handles invalid/locked, '
      'and switches shop on success',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 768));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _loadRepo();
        final session = _FakeDeviceSession();
        final authCubit = AuthCubit(repo, now: DateTime(2026, 11, 4, 12));
        addTearDown(authCubit.close);
        Widget? launchedApp;

        await tester.pumpWidget(
          BlocProvider<AuthCubit>.value(
            value: authCubit,
            child: MaterialApp(
              theme: AppTheme.build(brightness: Brightness.light),
              home: Builder(
                builder: (ctx) => LoginPage(
                  onSwitchShop: () => handleSwitchShopFromLogin(
                    ctx,
                    session: session,
                    repository: repo,
                    runAppFn: (app) async => launchedApp = app,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('login-switch-shop-btn')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('switch-shop-dialog')),
          findsOneWidget,
        );

        // 1. Invalid PIN
        session.nextVerifyResult = PinSignInResult.invalid;
        await _tapPadDigits(
          tester,
          const ValueKey('switch-shop-pin-pad'),
          '9999',
        );
        expect(find.byKey(const ValueKey('switch-shop-error')), findsOneWidget);
        expect(session.switchShopCalls, 0);

        // 2. Locked PIN
        session.nextVerifyResult = PinSignInResult.locked;
        await _tapPadDigits(
          tester,
          const ValueKey('switch-shop-pin-pad'),
          '8888',
        );
        expect(
          find.text('ใส่ PIN ผิดหลายครั้ง กรุณาลองใหม่ภายหลัง'),
          findsOneWidget,
        );
        expect(session.switchShopCalls, 0);

        // 3. Valid PIN
        session.nextVerifyResult = PinSignInResult.success;
        await _tapPadDigits(
          tester,
          const ValueKey('switch-shop-pin-pad'),
          '1234',
        );

        final expectedOwner = repo.state.staff.firstWhere(
          (s) => s.active && s.role == 'owner',
        );
        expect(session.verifiedStaffId, expectedOwner.id);
        expect(session.verifiedPin, '1234');
        expect(session.switchShopCalls, 1);
        expect(launchedApp, isA<OnboardingApp>());
        expect((launchedApp! as OnboardingApp).switchShopFlow, isTrue);
      },
    );

    testWidgets(
      'forgot-PIN fallback confirms and calls leaveShop(signOutOwner: true)',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 768));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _loadRepo();
        final session = _FakeDeviceSession();
        final authCubit = AuthCubit(repo, now: DateTime(2026, 11, 4, 12));
        addTearDown(authCubit.close);
        Widget? launchedApp;

        await tester.pumpWidget(
          BlocProvider<AuthCubit>.value(
            value: authCubit,
            child: MaterialApp(
              theme: AppTheme.build(brightness: Brightness.light),
              home: Builder(
                builder: (ctx) => LoginPage(
                  onSwitchShop: () => handleSwitchShopFromLogin(
                    ctx,
                    session: session,
                    repository: repo,
                    runAppFn: (app) async => launchedApp = app,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('login-switch-shop-btn')));
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('switch-shop-forgot-pin-btn')),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('switch-shop-leave-confirm-btn')),
        );
        await tester.pumpAndSettle();

        expect(session.leaveShopSignOutCalls, 1);
        expect(launchedApp, isA<OnboardingApp>());
      },
    );

    testWidgets(
      'no active owner staff uses owner sign-out directly as primary action',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1024, 768));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = _loadRepo()
          ..update((s) {
            s.staff.removeWhere((m) => m.role == 'owner');
          });
        final session = _FakeDeviceSession();
        final authCubit = AuthCubit(repo, now: DateTime(2026, 11, 4, 12));
        addTearDown(authCubit.close);
        Widget? launchedApp;

        await tester.pumpWidget(
          BlocProvider<AuthCubit>.value(
            value: authCubit,
            child: MaterialApp(
              theme: AppTheme.build(brightness: Brightness.light),
              home: Builder(
                builder: (ctx) => LoginPage(
                  onSwitchShop: () => handleSwitchShopFromLogin(
                    ctx,
                    session: session,
                    repository: repo,
                    runAppFn: (app) async => launchedApp = app,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('login-switch-shop-btn')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('switch-shop-pin-pad')), findsNothing);
        await tester.tap(
          find.byKey(const ValueKey('switch-shop-forgot-pin-btn')),
        );
        await tester.pumpAndSettle();

        expect(session.leaveShopSignOutCalls, 1);
        expect(launchedApp, isA<OnboardingApp>());
      },
    );
  });
}
