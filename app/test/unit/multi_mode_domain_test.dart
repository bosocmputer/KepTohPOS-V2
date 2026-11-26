import 'package:app/core/data/local/local_db.dart';
import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/sync/sync_center.dart';
import 'package:app/domain/domain.dart';
import 'package:app/domain/pos_command_exception.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ShopModeProfile capability matrix', () {
    test('buffet_classic enables tables & packages, hides pos', () {
      final p = ShopModeProfile.forType(BusinessType.buffetClassic);
      expect(p.useTables, isTrue);
      expect(p.useBuffetPackages, isTrue);
      expect(p.useQuickCounterPos, isFalse);
      expect(p.useModifiers, isFalse);
      expect(p.useQueueNumber, isFalse);
      expect(p.useQrSelfOrder, isFalse);
      expect(p.defaultRoute, '/tables');
      expect(p.visibleNavViews, const <String>[
        'tables',
        'bills',
        'stock',
        'shift',
        'dashboard',
        'reports',
        'setup',
      ]);
      expect(p.isViewEnabled('tables'), isTrue);
      expect(p.isViewEnabled('pos'), isFalse);
    });

    test('buffet_qr enables QR self-order alongside buffet capabilities', () {
      final p = ShopModeProfile.forType(BusinessType.buffetQr);
      expect(p.useTables, isTrue);
      expect(p.useBuffetPackages, isTrue);
      expect(p.useQuickCounterPos, isFalse);
      expect(p.useModifiers, isFalse);
      expect(p.useQueueNumber, isFalse);
      expect(p.useQrSelfOrder, isTrue);
      expect(p.defaultRoute, '/tables');
      expect(p.isViewEnabled('tables'), isTrue);
      expect(p.isViewEnabled('pos'), isFalse);
    });

    test(
      'drink_stall enables counter POS, modifiers, queueNo, hides tables',
      () {
        final p = ShopModeProfile.forType(BusinessType.drinkStall);
        expect(p.useTables, isFalse);
        expect(p.useBuffetPackages, isFalse);
        expect(p.useQuickCounterPos, isTrue);
        expect(p.useModifiers, isTrue);
        expect(p.useQueueNumber, isTrue);
        expect(p.useQrSelfOrder, isFalse);
        expect(p.defaultRoute, '/pos');
        expect(p.visibleNavViews, const <String>[
          'pos',
          'bills',
          'stock',
          'shift',
          'dashboard',
          'reports',
          'setup',
        ]);
        expect(p.isViewEnabled('pos'), isTrue);
        expect(p.isViewEnabled('tables'), isFalse);
      },
    );

    test('general_pos without tables defaults to /pos and hides tables', () {
      final p = ShopModeProfile.forType(BusinessType.generalPos);
      expect(p.useTables, isFalse);
      expect(p.useBuffetPackages, isFalse);
      expect(p.useQuickCounterPos, isTrue);
      expect(p.useModifiers, isTrue);
      expect(p.useQueueNumber, isFalse);
      expect(p.useQrSelfOrder, isFalse);
      expect(p.defaultRoute, '/pos');
      expect(p.isViewEnabled('pos'), isTrue);
      expect(p.isViewEnabled('tables'), isFalse);
    });

    test('general_pos with tables enables both /pos and /tables', () {
      final p = ShopModeProfile.forType(
        BusinessType.generalPos,
        generalPosUseTables: true,
      );
      expect(p.useTables, isTrue);
      expect(p.useBuffetPackages, isFalse);
      expect(p.useQuickCounterPos, isTrue);
      expect(p.useModifiers, isTrue);
      expect(p.useQueueNumber, isFalse);
      expect(p.useQrSelfOrder, isFalse);
      expect(p.defaultRoute, '/tables');
      expect(p.visibleNavViews, const <String>[
        'pos',
        'tables',
        'bills',
        'stock',
        'shift',
        'dashboard',
        'reports',
        'setup',
      ]);
      expect(p.isViewEnabled('pos'), isTrue);
      expect(p.isViewEnabled('tables'), isTrue);
    });
  });

  group('calculateCounterOrder & validateModifierSelection', () {
    const sweetGroup = ModifierGroup(
      id: 'mg-sweet',
      name: 'ระดับความหวาน',
      required: true,
      options: <ModifierOption>[
        ModifierOption(id: 'sw-50', name: 'หวานน้อย 50%'),
        ModifierOption(id: 'sw-100', name: 'หวานปกติ 100%'),
      ],
    );
    const toppingGroup = ModifierGroup(
      id: 'mg-top',
      name: 'ท็อปปิ้ง',
      multi: true,
      options: <ModifierOption>[
        ModifierOption(id: 'tp-pearl', name: 'ไข่มุก', priceDelta: 1000),
        ModifierOption(id: 'tp-jelly', name: 'บุก', priceDelta: 1500),
      ],
    );

    test('sums modifier priceDelta, qty, discount, VAT none/included/excluded & rounding', () {
      const item = CounterCartItem(
        addonId: 'dr1',
        addonName: 'ชาไทยเย็น',
        basePrice: 4500,
        cost: 1500,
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
      );
      expect(item.unitPrice, 5500);
      expect(item.lineTotal, 11000);
      expect(item.toRpcJson(), <String, dynamic>{
        'addon_id': 'dr1',
        'qty': 2,
        'modifiers': <Map<String, dynamic>>[
          <String, dynamic>{'group_id': 'mg-sweet', 'option_id': 'sw-50'},
          <String, dynamic>{'group_id': 'mg-top', 'option_id': 'tp-pearl'},
        ],
      });

      // VAT none, discount 10.00 THB (1000 satang) -> net 100.00 THB
      const shopNone = ShopConfig(rounding: 'none');
      final calcNone = calculateCounterOrder(
        shop: shopNone,
        items: const <CounterCartItem>[item],
        discount: 1000,
      );
      expect(calcNone.subtotal, 11000);
      expect(calcNone.discount, 1000);
      expect(calcNone.netSubtotal, 10000);
      expect(calcNone.vat, 0);
      expect(calcNone.rounding, 0);
      expect(calcNone.total, 10000);
      expect(calcNone.lines.single.modifiers.length, 2);

      // VAT included 7% on 107.00 THB (10700 satang) -> VAT = 700 satang
      const shopInc = ShopConfig(vatMode: 'included', rounding: 'none');
      final calcInc = calculateCounterOrder(
        shop: shopInc,
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'dr2',
            addonName: 'กาแฟ',
            basePrice: 10700,
            qty: 1,
          ),
        ],
      );
      expect(calcInc.total, 10700);
      expect(calcInc.vat, 700);

      // VAT excluded 7% on 55.00 THB = 3.85 THB -> 58.85 THB;
      // rounding 'none' keeps 5885, rounding 'down' rounds to 5800 (-85).
      const shopExc = ShopConfig(vatMode: 'excluded', rounding: 'none');
      final calcExcNoRound = calculateCounterOrder(
        shop: shopExc,
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'dr3',
            addonName: 'ลาเต้',
            basePrice: 5500,
            qty: 1,
          ),
        ],
      );
      expect(calcExcNoRound.vat, 385);
      expect(calcExcNoRound.rounding, 0);
      expect(calcExcNoRound.total, 5885);

      final calcExcDown = calculateCounterOrder(
        shop: shopExc,
        items: const <CounterCartItem>[
          CounterCartItem(
            addonId: 'dr3',
            addonName: 'ลาเต้',
            basePrice: 5500,
            qty: 1,
          ),
        ],
        roundingOverride: 'down',
      );
      expect(calcExcDown.rounding, -85);
      expect(calcExcDown.total, 5800);
      // Matches order_calc.dart: VAT recomputed from rounded total.
      expect(calcExcDown.vat, (2 * 5800 * 700 + 10700) ~/ (2 * 10700));
    });

    test('validateModifierSelection returns missing required group names', () {
      final addon = AddonItem(
        id: 'dr1',
        name: 'ชาไทยเย็น',
        category: 'ชา',
        price: 4500,
        cost: 1500,
        stock: 20,
        modifierGroups: const <ModifierGroup>[sweetGroup, toppingGroup],
      );

      expect(
        validateModifierSelection(addon, const <SelectedModifier>[]),
        const <String>['ระดับความหวาน'],
      );
      expect(
        validateModifierSelection(addon, const <SelectedModifier>[
          SelectedModifier(
            groupId: 'mg-sweet',
            groupName: 'ระดับความหวาน',
            optionId: 'sw-50',
            optionName: 'หวานน้อย 50%',
          ),
        ]),
        isEmpty,
      );
    });
  });

  group('MockPosRepository multi-mode commands', () {
    MockPosRepository createDrinkStallRepo({bool withOpenShift = true}) {
      return MockPosRepository.createFallback(
        now: DateTime(2026, 11, 26, 10),
      )..update((s) {
        s.openTables.clear();
        for (final sh in s.shifts) {
          sh.closedAt ??= DateTime(2026, 11, 25, 22).toUtc().toIso8601String();
        }
        s.shop = s.shop.copyWith(
          businessType: BusinessType.drinkStall,
          vatMode: 'none',
          servicePct: 0,
          rounding: 'none',
        );
        s.addons.add(
          AddonItem(
            id: 'dr-tea',
            name: 'ชาไทยเย็น',
            category: 'ชา',
            price: 4500,
            cost: 1500,
            stock: 10,
            modifierGroups: const <ModifierGroup>[
              ModifierGroup(
                id: 'mg-sweet',
                name: 'ระดับความหวาน',
                required: true,
                options: <ModifierOption>[
                  ModifierOption(id: 'sw-50', name: 'หวานน้อย 50%'),
                ],
              ),
            ],
          ),
        );
        if (withOpenShift) {
          openShift(
            s,
            staffId: 'st1',
            floatAmount: 100000,
            now: DateTime(2026, 11, 26, 9),
          );
        }
      });
    }

    test(
      'sellCounterBill deducts stock and increments daily queueNo (1 -> 2)',
      () async {
        final repo = createDrinkStallRepo();
        const sweetMod = <SelectedModifier>[
          SelectedModifier(
            groupId: 'mg-sweet',
            groupName: 'ระดับความหวาน',
            optionId: 'sw-50',
            optionName: 'หวานน้อย 50%',
          ),
        ];
        final cashId = repo.state.payments
            .firstWhere((p) => p.type == 'cash')
            .id;

        final b1 = await repo.sellCounterBill(
          billId: 'cb-1',
          items: const <CounterCartItem>[
            CounterCartItem(
              addonId: 'dr-tea',
              addonName: 'ชาไทยเย็น',
              basePrice: 4500,
              cost: 1500,
              qty: 2,
              modifiers: sweetMod,
            ),
          ],
          methodId: cashId,
          received: 10000,
          discount: 500,
          at: DateTime(2026, 11, 26, 10, 5),
        );
        expect(b1.queueNo, 1);
        expect(b1.subtotal, 9000);
        expect(b1.discount, 500);
        expect(b1.total, 8500);
        expect(b1.change, 1500);
        expect(repo.state.addons.firstWhere((a) => a.id == 'dr-tea').stock, 8);

        final b2 = await repo.sellCounterBill(
          billId: 'cb-2',
          items: const <CounterCartItem>[
            CounterCartItem(
              addonId: 'dr-tea',
              addonName: 'ชาไทยเย็น',
              basePrice: 4500,
              cost: 1500,
              qty: 1,
              modifiers: sweetMod,
            ),
          ],
          methodId: cashId,
          received: 4500,
          at: DateTime(2026, 11, 26, 10, 10),
        );
        expect(b2.queueNo, 2);
        expect(repo.state.addons.firstWhere((a) => a.id == 'dr-tea').stock, 7);
      },
    );

    test(
      'sellCounterBill enforces guards '
      '(no shift, discount > subtotal, received < total, missing modifier)',
      () async {
        final repoNoShift = createDrinkStallRepo(withOpenShift: false);
        final cashId = repoNoShift.state.payments
            .firstWhere((p) => p.type == 'cash')
            .id;
        const validItems = <CounterCartItem>[
          CounterCartItem(
            addonId: 'dr-tea',
            addonName: 'ชาไทยเย็น',
            basePrice: 4500,
            qty: 1,
            modifiers: <SelectedModifier>[
              SelectedModifier(
                groupId: 'mg-sweet',
                groupName: 'ระดับความหวาน',
                optionId: 'sw-50',
                optionName: 'หวานน้อย 50%',
              ),
            ],
          ),
        ];

        await expectLater(
          () => repoNoShift.sellCounterBill(
            billId: 'cb-noshift',
            items: validItems,
            methodId: cashId,
            received: 5000,
          ),
          throwsA(isA<PosCommandException>()),
        );

        final repo = createDrinkStallRepo();

        // discount > subtotal
        await expectLater(
          () => repo.sellCounterBill(
            billId: 'cb-bad-disc',
            items: validItems,
            methodId: cashId,
            received: 5000,
            discount: 5000,
          ),
          throwsA(isA<PosCommandException>()),
        );

        // received < total
        await expectLater(
          () => repo.sellCounterBill(
            billId: 'cb-low-recv',
            items: validItems,
            methodId: cashId,
            received: 4000,
          ),
          throwsA(isA<PosCommandException>()),
        );

        // missing required modifier
        await expectLater(
          () => repo.sellCounterBill(
            billId: 'cb-missing-mod',
            items: const <CounterCartItem>[
              CounterCartItem(
                addonId: 'dr-tea',
                addonName: 'ชาไทยเย็น',
                basePrice: 4500,
                qty: 1,
              ),
            ],
            methodId: cashId,
            received: 5000,
          ),
          throwsA(isA<PosCommandException>()),
        );
      },
    );

    test('updateShopBusinessType blocks when shift or table is open, '
        'succeeds when both closed', () async {
      final repo =
          MockPosRepository.createFallback(now: DateTime(2026, 11, 26, 10))
            ..update((s) {
              s.openTables.clear();
              for (final sh in s.shifts) {
                sh.closedAt ??= DateTime(
                  2026,
                  11,
                  25,
                  22,
                ).toUtc().toIso8601String();
              }
              openShift(
                s,
                staffId: 'st1',
                floatAmount: 100000,
                now: DateTime(2026, 11, 26, 9),
              );
            });

      // Open shift -> blocked
      await expectLater(
        () =>
            repo.updateShopBusinessType(businessType: BusinessType.drinkStall),
        throwsA(isA<PosCommandException>()),
      );

      // Close shift, open a table -> blocked
      repo.update((s) {
        closeShift(s, staffId: 'st1', counted: 100000);
        s.openTables['t1'] = OpenTableState(
          openedAt: DateTime(2026, 11, 26, 10).toUtc().toIso8601String(),
          packageId: s.packages.first.id,
          timing: 'after',
        );
      });
      await expectLater(
        () =>
            repo.updateShopBusinessType(businessType: BusinessType.drinkStall),
        throwsA(isA<PosCommandException>()),
      );

      // Close table -> succeeds
      repo.update((s) => s.openTables.clear());
      await repo.updateShopBusinessType(
        businessType: BusinessType.generalPos,
        generalPosUseTables: true,
      );
      expect(repo.state.shop.businessType, BusinessType.generalPos);
      expect(repo.state.shop.generalPosUseTables, isTrue);
    });

    test(
      'seedBusinessTemplate & clearSampleData guard open sample tables/packages'
      ' and preserve sales',
      () async {
        final repo = MockPosRepository.createFallback(
          now: DateTime(2026, 11, 26, 10),
        )..update((s) => s.openTables.clear());
        final initialSalesCount = repo.state.sales.length;
        final nonSamplePkgCount = repo.state.packages.length;

        final seeded = await repo.seedBusinessTemplate(
          BusinessType.buffetClassic,
          asSample: true,
        );
        expect(seeded['packages'], greaterThan(0));
        expect(seeded['tables'], greaterThan(0));
        expect(repo.state.packages.any((p) => p.isSample), isTrue);

        final sampleTable = repo.state.tables.firstWhere((t) => t.isSample);
        final samplePkg = repo.state.packages.firstWhere((p) => p.isSample);

        // Open sample table -> blocked
        repo.update((s) {
          s.openTables[sampleTable.id] = OpenTableState(
            openedAt: DateTime(2026, 11, 26, 10).toUtc().toIso8601String(),
            packageId: s.packages.firstWhere((p) => !p.isSample).id,
            timing: 'after',
          );
        });
        await expectLater(
          repo.clearSampleData,
          throwsA(isA<PosCommandException>()),
        );

        // Open non-sample table with sample package -> blocked
        repo.update((s) {
          s.openTables
            ..clear()
            ..[s.tables.firstWhere((t) => !t.isSample).id] = OpenTableState(
              openedAt: DateTime(2026, 11, 26, 10).toUtc().toIso8601String(),
              packageId: samplePkg.id,
              timing: 'after',
            );
        });
        await expectLater(
          repo.clearSampleData,
          throwsA(isA<PosCommandException>()),
        );

        // Close open tables -> succeeds, deletes only isSample, preserves sales
        repo.update((s) => s.openTables.clear());
        final cleared = await repo.clearSampleData();
        expect(cleared['packages'], seeded['packages']);
        expect(cleared['tables'], seeded['tables']);
        expect(repo.state.packages.any((p) => p.isSample), isFalse);
        expect(repo.state.tables.any((t) => t.isSample), isFalse);
        expect(repo.state.addons.any((a) => a.isSample), isFalse);
        expect(repo.state.packages.length, nonSamplePkgCount);
        expect(repo.state.sales.length, initialSalesCount);
      },
    );

    test('seedBusinessTemplate defaults to isSample=false, cost=0, and '
        'supports selective section import with duplicate skipping', () async {
      final repo =
          MockPosRepository.createFallback(now: DateTime(2026, 11, 26, 10))
            ..update((s) {
              s.packages.clear();
              s.addons.clear();
              s.tables.clear();
              s.qrMenuItems.clear();
            });

      final first = await repo.seedBusinessTemplate(
        BusinessType.buffetQr,
        includeTables: false,
      );
      expect(first['tables'], 0);
      expect(first['packages'], 2);
      expect(first['addons'], 3);
      expect(first['qr_menu_items'], 12);
      expect(first['skipped'], 0);
      expect(repo.state.tables, isEmpty);
      expect(repo.state.packages.every((p) => !p.isSample), isTrue);
      expect(
        repo.state.addons.every((a) => !a.isSample && a.cost == 0),
        isTrue,
      );
      expect(repo.state.qrMenuItems.every((q) => !q.isSample), isTrue);

      final tablesOnly = await repo.seedBusinessTemplate(
        BusinessType.buffetQr,
        includePackages: false,
        includeAddons: false,
        includeQrMenu: false,
      );
      expect(tablesOnly['tables'], 8);
      expect(tablesOnly['packages'], 0);
      expect(tablesOnly['addons'], 0);
      expect(tablesOnly['qr_menu_items'], 0);
      expect(repo.state.tables.length, 8);
      expect(repo.state.tables.every((t) => !t.isSample), isTrue);

      final duplicate = await repo.seedBusinessTemplate(BusinessType.buffetQr);
      expect(duplicate['tables'], 0);
      expect(duplicate['packages'], 0);
      expect(duplicate['addons'], 0);
      expect(duplicate['qr_menu_items'], 0);
      expect(duplicate['skipped'], 25);
    });
  });

  group('Roles & SyncCenter multi-mode integration', () {
    test('allowedViewsFor hides tables in drink_stall '
        'and hides pos in buffet_classic', () {
      final buffetViews = allowedViewsFor(
        'owner',
        seesCosts: true,
        modeProfile: ShopModeProfile.forType(BusinessType.buffetClassic),
      ).map((v) => v.id).toList();
      expect(buffetViews, contains('tables'));
      expect(buffetViews, isNot(contains('pos')));

      final drinkViews = allowedViewsFor(
        'owner',
        seesCosts: true,
        modeProfile: ShopModeProfile.forType(BusinessType.drinkStall),
      ).map((v) => v.id).toList();
      expect(drinkViews, contains('pos'));
      expect(drinkViews, isNot(contains('tables')));
    });

    test('SyncCenter.billIdOf recognizes sell_counter_bill outbox entries', () {
      final entry = OutboxEntry(
        seq: 1,
        id: 'bill-counter-1',
        shopId: 'shop-1',
        fn: 'sell_counter_bill',
        params: '{"p_bill_id":"bill-counter-1"}',
        createdAt: DateTime(2026, 11, 26),
        attempts: 0,
        rejected: false,
      );
      expect(SyncCenter.billIdOf(entry), 'bill-counter-1');
    });
  });
}
