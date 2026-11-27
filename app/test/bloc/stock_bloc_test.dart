import 'dart:io';

import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/stock/presentation/bloc/stock_count_bloc.dart';
import 'package:app/features/stock/presentation/cubit/stock_cubit.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';

PosRepository _buildFullStockRepo(DateTime fixedNow) {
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

void main() {
  final fixedNow = DateTime(2026, 11, 4, 12);

  group('StockCountBloc', () {
    blocTest<StockCountBloc, StockCountState>(
      'steps through items with StockCountNextPressed, keeps activeId while '
      'typing, allows decimal on กก., and strips decimal on discrete units',
      build: () => StockCountBloc(
        repository: _buildFullStockRepo(fixedNow),
        now: fixedNow,
      ),
      act: (bloc) {
        bloc
          ..add(const StockCountValueChanged('10.2')) // i1 (กก.)
          ..add(const StockCountNextPressed()) // -> i2
          ..add(const StockCountItemSelected('i10')) // i10 (แพ็ค, discrete)
          ..add(const StockCountValueChanged('8.5')); // '.' stripped -> '85'
      },
      expect: () => <Matcher>[
        isA<StockCountState>()
            .having((s) => s.currentIngredientId, 'active i1', 'i1')
            .having((s) => s.currentValue, 'i1 value', '10.2')
            .having((s) => s.doneDueCount, 'doneDueCount', 1)
            .having((s) => s.canSave, 'canSave', isFalse),
        isA<StockCountState>().having(
          (s) => s.currentIngredientId,
          'advanced to i2',
          'i2',
        ),
        isA<StockCountState>().having(
          (s) => s.currentIngredientId,
          'selected i10',
          'i10',
        ),
        isA<StockCountState>()
            .having((s) => s.currentIngredientId, 'still i10', 'i10')
            .having((s) => s.currentValue, 'stripped dot', '85'),
      ],
    );

    test('canSave becomes true only when all 11 due items are counted, '
        'StockCountSaved rounds and closes the day, and only manager/owner can '
        'reopen', () async {
      final repo = _buildFullStockRepo(fixedNow);
      final bloc = StockCountBloc(repository: repo, now: fixedNow);
      addTearDown(bloc.close);

      expect(bloc.state.dueIngredients.length, 11);
      expect(bloc.state.canSave, isFalse);

      // Count first 10 due items -> still cannot save
      for (var i = 0; i < 10; i++) {
        bloc
          ..add(const StockCountValueChanged('5.46'))
          ..add(const StockCountNextPressed());
      }
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.doneDueCount, 10);
      expect(bloc.state.canSave, isFalse);

      // Count the 11th due item (i12 = ไข่ไก่, ฟอง)
      bloc.add(const StockCountValueChanged('40'));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.doneDueCount, 11);
      expect(bloc.state.canSave, isTrue);

      // Save and close day
      bloc.add(const StockCountSaved());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.isClosed, isTrue);
      expect(repo.state.counts['2026-11-04']!['i1'], 5.5); // rounded 1 dec
      expect(repo.state.counts['2026-11-04']!['i12'], 40);

      final cashier = repo.state.staff.firstWhere((s) => s.role == 'cashier');
      final manager = repo.state.staff.firstWhere((s) => s.role == 'manager');

      // Cashier cannot reopen
      bloc.add(StockCountDayReopened(staff: cashier));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.isClosed, isTrue);

      // Manager can reopen
      bloc.add(StockCountDayReopened(staff: manager));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.isClosed, isFalse);
    });
  });

  group('StockCubit permissions & filters (Rule 4)', () {
    test('cashier can add purchases and daily expenses, but only manager/owner '
        'can edit or delete purchases and expenses', () async {
      final repo = _buildFullStockRepo(fixedNow);
      final cubit = StockCubit(repo, now: fixedNow);
      addTearDown(cubit.close);

      final cashier = repo.state.staff.firstWhere((s) => s.role == 'cashier');
      final owner = repo.state.staff.firstWhere((s) => s.role == 'owner');

      // Cashier adds a purchase on 2026-11-04
      final addedPur = await cubit.submitPurchase(
        date: '2026-11-04',
        supplierId: 's1',
        lines: const <PurchaseLine>[
          PurchaseLine(ingId: 'i1', qty: 5, total: 95000),
        ],
        staff: cashier,
        note: 'รับช่วงเช้า',
      );
      expect(addedPur, isTrue);
      final purId = cubit.state.dayPurchases.last.id;

      // Cashier cannot edit or delete that purchase
      expect(
        await cubit.submitPurchase(
          date: '2026-11-04',
          supplierId: 's1',
          lines: const <PurchaseLine>[
            PurchaseLine(ingId: 'i1', qty: 8, total: 150000),
          ],
          staff: cashier,
          editId: purId,
        ),
        isFalse,
      );
      expect(
        await cubit.removePurchase(purchaseId: purId, staff: cashier),
        isFalse,
      );

      // Owner can edit and delete that purchase
      expect(
        await cubit.submitPurchase(
          date: '2026-11-04',
          supplierId: 's1',
          lines: const <PurchaseLine>[
            PurchaseLine(ingId: 'i1', qty: 8, total: 150000),
          ],
          staff: owner,
          editId: purId,
        ),
        isTrue,
      );
      expect(
        await cubit.removePurchase(purchaseId: purId, staff: owner),
        isTrue,
      );

      // Cashier adds a daily expense on 2026-11-04
      final addedExp = await cubit.submitExpenses(
        date: '2026-11-04',
        lines: const <ExpenseDraftLine>[
          ExpenseDraftLine(typeId: 'et1', amount: 25000, note: 'น้ำแข็ง'),
        ],
        staff: cashier,
      );
      expect(addedExp, isTrue);
      final expId = cubit.state.dayExpenses.last.id;

      // Cashier cannot edit or delete daily expense
      expect(
        await cubit.submitExpenses(
          date: '2026-11-04',
          lines: const <ExpenseDraftLine>[
            ExpenseDraftLine(typeId: 'et1', amount: 30000, note: 'แก้ยอด'),
          ],
          staff: cashier,
          editId: expId,
        ),
        isFalse,
      );
      expect(
        await cubit.removeExpense(expenseId: expId, staff: cashier),
        isFalse,
      );

      // Owner can edit and delete daily expense
      expect(
        await cubit.submitExpenses(
          date: '2026-11-04',
          lines: const <ExpenseDraftLine>[
            ExpenseDraftLine(typeId: 'et1', amount: 30000, note: 'แก้ยอด'),
          ],
          staff: owner,
          editId: expId,
        ),
        isTrue,
      );
      expect(
        cubit.state.dayExpenses.firstWhere((e) => e.id == expId).amount,
        30000,
      );
      expect(await cubit.removeExpense(expenseId: expId, staff: owner), isTrue);
    });

    blocTest<StockCubit, StockState>(
      'filters balance rows by location, StockStatus, and searchQuery',
      build: () => StockCubit(_buildFullStockRepo(fixedNow), now: fixedNow),
      act: (cubit) {
        cubit
          ..toggleLocationFilter('freezer') // i6, i7, i8 (3 items)
          ..setSearchQuery('กุ้ง') // i6 only
          ..clearFilters()
          ..setSearchQuery('');
      },
      expect: () => <Matcher>[
        isA<StockState>()
            .having((s) => s.filteredBalanceRows.length, 'freezer count', 3)
            .having((s) => s.activeFilterCount, 'activeFilterCount', 1),
        isA<StockState>()
            .having((s) => s.filteredBalanceRows.length, 'search กุ้ง', 1)
            .having((s) => s.filteredBalanceRows.first.ing.id, 'id', 'i6'),
        isA<StockState>().having(
          (s) => s.activeFilterCount,
          'activeFilterCount',
          0,
        ),
        isA<StockState>().having(
          (s) => s.filteredBalanceRows.length,
          'all 15 items',
          15,
        ),
      ],
    );

    test(
      'defaults activeTab to products only when non-buffet and no ingredients, '
      'and adjusts addon stock for owner/manager while blocking cashier',
      () async {
        final buffetRepo = _buildFullStockRepo(fixedNow);
        final buffetCubit = StockCubit(buffetRepo, now: fixedNow);
        addTearDown(buffetCubit.close);
        expect(buffetCubit.state.activeTab, 'count');
        expect(buffetCubit.state.isProductsOnlyMode, isFalse);

        final drinkState = PosState(
          startDate: '2026-11-04',
          shop: const ShopConfig(
            name: 'ร้านชานม',
            businessType: BusinessType.drinkStall,
          ),
          packages: const <PackageItem>[],
          addons: <AddonItem>[
            AddonItem(
              id: 'a1',
              name: 'ชาไทย',
              category: 'ชา',
              price: 4500,
              cost: 1500,
              stock: 10,
            ),
          ],
          suppliers: const <SupplierItem>[],
          ingredients: const <IngredientItem>[],
          tables: const <DiningTable>[],
          staff: const <StaffMember>[
            StaffMember(id: 'st1', name: 'เจ้าของ', role: 'owner', pin: '1111'),
            StaffMember(
              id: 'st3',
              name: 'แคชเชียร์',
              role: 'cashier',
              pin: '3333',
            ),
          ],
          payments: const <PaymentMethod>[],
          expenseTypes: const <ExpenseType>[],
          fixedCosts: const <FixedCostItem>[],
        );
        final drinkRepo = MockPosRepository.fromState(
          drinkState,
          sessionStaffId: 'st1',
        );
        final drinkCubit = StockCubit(drinkRepo, now: fixedNow);
        addTearDown(drinkCubit.close);
        expect(drinkCubit.state.activeTab, 'products');
        expect(drinkCubit.state.isProductsOnlyMode, isTrue);

        final owner = drinkRepo.state.staff.firstWhere(
          (s) => s.role == 'owner',
        );
        final cashier = drinkRepo.state.staff.firstWhere(
          (s) => s.role == 'cashier',
        );

        final added = await drinkCubit.adjustAddonStock(
          addonId: 'a1',
          mode: 'add',
          qty: 24,
          staff: owner,
          note: 'รับเข้าเช้า',
        );
        expect(added, isTrue);
        expect(drinkRepo.state.addons.first.stock, 34);
        expect(drinkCubit.state.toastMessage, contains('รับเข้า ชาไทย +24'));

        final setOk = await drinkCubit.adjustAddonStock(
          addonId: 'a1',
          mode: 'set',
          qty: 5,
          staff: owner,
          note: 'ตรวจนับ',
        );
        expect(setOk, isTrue);
        expect(drinkRepo.state.addons.first.stock, 5);
        expect(drinkCubit.state.toastMessage, contains('ปรับยอด ชาไทย เป็น 5'));

        final blocked = await drinkCubit.adjustAddonStock(
          addonId: 'a1',
          mode: 'add',
          qty: 10,
          staff: cashier,
        );
        expect(blocked, isFalse);
        expect(drinkRepo.state.addons.first.stock, 5);
        expect(drinkCubit.state.toastMessage, 'ไม่มีสิทธิ์ทำรายการนี้');
      },
    );
  });
}
