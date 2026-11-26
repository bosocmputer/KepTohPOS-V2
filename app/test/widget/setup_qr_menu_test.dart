import 'dart:io';

import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/media/menu_image_picker.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/setup/presentation/pages/setup_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

MockPosRepository _buildRepo({
  required DateTime fixedNow,
  required BusinessType businessType,
  List<QrMenuItem> qrMenuItems = const <QrMenuItem>[],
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
  return MockPosRepository.fromJsonStrings(
    jsonByName,
    now: fixedNow,
    sessionStaffId: 'st1',
  )..update((s) {
    s.shop = s.shop.copyWith(businessType: businessType);
    s.qrMenuItems
      ..clear()
      ..addAll(qrMenuItems);
  });
}

Widget _wrap(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.build(brightness: Brightness.light),
  home: Scaffold(body: child),
);

void main() {
  final fixedNow = DateTime(2026, 11, 26, 12);

  testWidgets(
    'SetupPage hides qrMenu tab for buffetClassic and shows it for buffetQr',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final classicRepo = _buildRepo(
        fixedNow: fixedNow,
        businessType: BusinessType.buffetClassic,
      );
      await tester.pumpWidget(
        _wrap(
          SetupPage(key: const ValueKey('setup-classic'), repo: classicRepo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('setup-tab-qrMenu')), findsNothing);
      expect(find.text('เมนูสั่งผ่าน QR'), findsNothing);

      final qrRepo = _buildRepo(
        fixedNow: fixedNow,
        businessType: BusinessType.buffetQr,
        qrMenuItems: const <QrMenuItem>[
          QrMenuItem(
            id: 'qrm-1',
            name: 'หมูสามชั้นสไลซ์',
            category: 'เนื้อสัตว์',
            maxPerRound: 4,
            isSample: true,
          ),
        ],
      );
      await tester.pumpWidget(
        _wrap(SetupPage(key: const ValueKey('setup-qr'), repo: qrRepo)),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('setup-tab-qrMenu')), findsOneWidget);
      expect(find.text('เมนูสั่งผ่าน QR'), findsOneWidget);

      // Switching away from buffetQr while on qrMenu resets active tab to shop
      await tester.tap(find.byKey(const ValueKey('setup-tab-qrMenu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('setup-qr-menu-panel')), findsOneWidget);

      qrRepo.update(
        (s) =>
            s.shop = s.shop.copyWith(businessType: BusinessType.buffetClassic),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('setup-tab-qrMenu')), findsNothing);
      expect(find.byKey(const ValueKey('setup-qr-menu-panel')), findsNothing);
    },
  );

  testWidgets(
    'SetupPage QR Menu supports 1-click toggle, satang priceExtra, and edit',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = _buildRepo(
        fixedNow: fixedNow,
        businessType: BusinessType.buffetQr,
        qrMenuItems: const <QrMenuItem>[
          QrMenuItem(
            id: 'qrm-1',
            name: 'หมูสามชั้นสไลซ์',
            category: 'เนื้อสัตว์',
            description: 'สไลซ์บางพิเศษ',
            maxPerRound: 4,
            isSample: true,
            sortOrder: 1,
          ),
        ],
      );
      final firstPkg = repo.state.packages.first;

      await tester.pumpWidget(
        _wrap(SetupPage(repo: repo, initialTab: 'qrMenu')),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('setup-qr-menu-panel')), findsOneWidget);
      expect(find.text('หมูสามชั้นสไลซ์'), findsOneWidget);
      expect(find.text('ตัวอย่าง'), findsOneWidget);
      expect(find.text('มีของ'), findsOneWidget);

      // 1-click toggle availability: true -> false
      final availSwitch = find.byKey(const ValueKey('qr-menu-avail-qrm-1'));
      await tester.ensureVisible(availSwitch);
      await tester.tap(availSwitch);
      await tester.pumpAndSettle();

      expect(repo.state.qrMenuItems.first.available, isFalse);
      expect(find.text('หมด'), findsOneWidget);

      // Add a new QR menu item with satang priceExtra, maxPerRound & packages
      await tester.tap(find.byKey(const ValueKey('add-qr-menu-btn')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('qr-menu-name-input')),
        'เนื้อวากิว A5',
      );
      await tester.enterText(
        find.byKey(const ValueKey('qr-menu-category-input')),
        'พรีเมียม',
      );
      await tester.enterText(
        find.byKey(const ValueKey('qr-menu-desc-input')),
        'ลายหินอ่อนนุ่มละลาย',
      );

      final pkgChip = find.byKey(ValueKey('qr-menu-pkg-${firstPkg.id}'));
      await tester.ensureVisible(pkgChip);
      await tester.tap(pkgChip);
      await tester.pump();

      await tester.enterText(
        find.byKey(const ValueKey('qr-menu-max-input')),
        '8',
      );
      await tester.enterText(
        find.byKey(const ValueKey('qr-menu-price-input')),
        '49.50',
      );
      await tester.pump();

      final saveBtn = find.byKey(const ValueKey('setup-modal-save-btn'));
      await tester.ensureVisible(saveBtn);
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();

      expect(repo.state.qrMenuItems, hasLength(2));
      final added = repo.state.qrMenuItems.firstWhere(
        (x) => x.name == 'เนื้อวากิว A5',
      );
      expect(added.category, 'พรีเมียม');
      expect(added.description, 'ลายหินอ่อนนุ่มละลาย');
      expect(added.maxPerRound, 8);
      expect(added.priceExtra, 4950);
      expect(added.packageIds, <String>[firstPkg.id]);
      expect(added.available, isTrue);

      // Edit existing item
      final editBtn = find.byKey(const ValueKey('qr-menu-edit-qrm-1'));
      await tester.ensureVisible(editBtn);
      await tester.tap(editBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('qr-menu-name-input')),
        'หมูสามชั้นคุโรบูตะ',
      );
      await tester.enterText(
        find.byKey(const ValueKey('qr-menu-max-input')),
        '6',
      );
      await tester.enterText(
        find.byKey(const ValueKey('qr-menu-price-input')),
        '20',
      );
      await tester.pump();

      final saveEditBtn = find.byKey(const ValueKey('setup-modal-save-btn'));
      await tester.ensureVisible(saveEditBtn);
      await tester.tap(saveEditBtn);
      await tester.pumpAndSettle();

      final edited = repo.state.qrMenuItems.firstWhere((x) => x.id == 'qrm-1');
      expect(edited.name, 'หมูสามชั้นคุโรบูตะ');
      expect(edited.maxPerRound, 6);
      expect(edited.priceExtra, 2000);
    },
  );

  testWidgets('SetupQrMenuPanel renders MenuItemImage and '
      'SetupQrMenuModal renders MenuImagePickerField', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repo = _buildRepo(
      fixedNow: fixedNow,
      businessType: BusinessType.buffetQr,
      qrMenuItems: const <QrMenuItem>[
        QrMenuItem(
          id: 'qrm-img-1',
          name: 'หมูสามชั้นสไลซ์',
          category: 'เนื้อสัตว์',
          maxPerRound: 4,
          sortOrder: 1,
        ),
      ],
    );

    await tester.pumpWidget(_wrap(SetupPage(repo: repo, initialTab: 'qrMenu')));
    await tester.pumpAndSettle();

    expect(find.byType(MenuItemImage), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('add-qr-menu-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('setup-qr-menu-modal')), findsOneWidget);
    expect(find.byType(MenuImagePickerField), findsOneWidget);
  });
}
