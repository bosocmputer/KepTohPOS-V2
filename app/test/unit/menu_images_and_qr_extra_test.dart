import 'dart:typed_data';

import 'package:app/core/media/menu_image_picker.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/sale/presentation/bloc/sale_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons/hugeicons.dart';

PosState _makeBuffetQrState({String timing = 'after'}) {
  final now = DateTime.utc(2026, 11, 26, 12);
  final state = PosState(
    startDate: '2026-11-26',
    shop: ShopConfig(
      name: 'ร้านบุฟเฟต์ QR',
      businessType: BusinessType.buffetQr,
      payTiming: timing,
      vatRate: 0,
      rounding: 'none',
    ),
    packages: const <PackageItem>[
      PackageItem(
        id: 'pkg-1',
        name: 'บุฟเฟต์ 299',
        adultPrice: 29900,
        childPrice: 14900,
        timeLimit: 90,
      ),
    ],
    addons: <AddonItem>[
      AddonItem(
        id: 'ad-1',
        name: 'น้ำอัดลม',
        category: 'เครื่องดื่ม',
        price: 2500,
        cost: 1200,
        stock: 50,
        imageUrl: '/images/templates/soft-drink.webp',
        barcode: '8851234567890',
      ),
    ],
    suppliers: const <SupplierItem>[],
    ingredients: const <IngredientItem>[],
    tables: const <DiningTable>[
      DiningTable(id: 't1', name: 'T01', seats: 4, zone: 'ในร้าน'),
    ],
    staff: const <StaffMember>[
      StaffMember(id: 'st1', name: 'เจ้าของร้าน', role: 'owner', pin: '1111'),
    ],
    payments: const <PaymentMethod>[
      PaymentMethod(id: 'pm-cash', name: 'เงินสด', type: 'cash'),
    ],
    expenseTypes: const <ExpenseType>[],
    fixedCosts: const <FixedCostItem>[],
  );
  openShift(state, staffId: 'st1', floatAmount: 100000, now: now);
  return state;
}

void main() {
  group('Domain model serialization (imageUrl, barcode, settledBillId)', () {
    test(
      'AddonItem parses snake_case and camelCase, copies and serializes',
      () {
        final fromSnake = AddonItem.fromJson(const <String, dynamic>{
          'id': 'ad-1',
          'name': 'ชาไทย',
          'category': 'ชา',
          'price': 4500,
          'cost': 1500,
          'stock': 20,
          'image_url': '/images/templates/thai-tea.webp',
          'barcode': '8850001112223',
        });
        expect(fromSnake.imageUrl, '/images/templates/thai-tea.webp');
        expect(fromSnake.barcode, '8850001112223');

        final copied = fromSnake.copy();
        expect(copied.imageUrl, '/images/templates/thai-tea.webp');
        expect(copied.barcode, '8850001112223');

        final updated = fromSnake.copyWith(
          imageUrl: 'https://cdn.example.com/menu-images/shop/img.webp',
          barcode: '8859998887776',
        );
        expect(
          updated.imageUrl,
          'https://cdn.example.com/menu-images/shop/img.webp',
        );
        expect(updated.barcode, '8859998887776');

        final json = updated.toJson();
        expect(
          json['imageUrl'],
          'https://cdn.example.com/menu-images/shop/img.webp',
        );
        expect(json['barcode'], '8859998887776');

        final roundTrip = AddonItem.fromJson(json);
        expect(roundTrip.imageUrl, updated.imageUrl);
        expect(roundTrip.barcode, updated.barcode);
      },
    );

    test('QrMenuItem imageUrl and QrOrderRecord settledBillId round-trip', () {
      final menu = QrMenuItem.fromJson(const <String, dynamic>{
        'id': 'qrm-1',
        'category': 'เนื้อวัว',
        'name': 'เนื้อริบอายสไลด์',
        'price_extra': 8900,
        'image_url': '/images/templates/ribeye-beef-slice.webp',
      });
      expect(menu.imageUrl, '/images/templates/ribeye-beef-slice.webp');
      final menu2 = menu.copyWith(
        imageUrl: '/images/templates/fresh-shrimp.webp',
      );
      expect(menu2.toJson()['imageUrl'], '/images/templates/fresh-shrimp.webp');
      expect(QrMenuItem.fromJson(menu2.toJson()).imageUrl, menu2.imageUrl);

      final order = QrOrderRecord.fromJson(const <String, dynamic>{
        'id': 'ord-1',
        'session_id': 'sess-1',
        'table_id': 't1',
        'table_name': 'T01',
        'order_no': 1,
        'status': 'served',
        'settled_bill_id': 'bill-123',
        'created_at': '2026-11-26T12:00:00Z',
        'updated_at': '2026-11-26T12:05:00Z',
        'items': <Map<String, dynamic>>[],
      });
      expect(order.settledBillId, 'bill-123');
      expect(order.toJson()['settledBillId'], 'bill-123');

      final updatedOrder = order.copyWith(settledBillId: 'bill-456');
      expect(updatedOrder.settledBillId, 'bill-456');
      expect(
        QrOrderRecord.fromJson(updatedOrder.toJson()).settledBillId,
        'bill-456',
      );
    });

    test('OpenTableState sessionId parses, copies, and serializes', () {
      final o = OpenTableState.fromJson(const <String, dynamic>{
        'openedAt': '2026-11-26T12:00:00Z',
        'packageId': 'pkg-1',
        'session_id': 'sess-99',
        'timing': 'after',
      });
      expect(o.sessionId, 'sess-99');
      expect(o.copy().sessionId, 'sess-99');
      expect(o.copyWith(notes: 'ริมหน้าต่าง').sessionId, 'sess-99');
      expect(o.toJson()['sessionId'], 'sess-99');
    });
  });

  group('seedBusinessTemplateInState template images', () {
    PosState emptyState() => PosState(
      startDate: '2026-11-26',
      shop: const ShopConfig(name: 'ทดสอบ'),
      packages: <PackageItem>[],
      addons: <AddonItem>[],
      suppliers: const <SupplierItem>[],
      ingredients: const <IngredientItem>[],
      tables: <DiningTable>[],
      staff: const <StaffMember>[],
      payments: const <PaymentMethod>[],
      expenseTypes: const <ExpenseType>[],
      fixedCosts: const <FixedCostItem>[],
    );

    test('populates /images/templates/*.webp for all 4 business types', () {
      final drink = emptyState();
      seedBusinessTemplateInState(drink, BusinessType.drinkStall);
      expect(drink.addons.length, 8);
      for (final a in drink.addons) {
        expect(a.imageUrl, startsWith('/images/templates/'));
        expect(a.imageUrl, endsWith('.webp'));
        expect(a.isSample, isFalse);
        expect(a.cost, 0);
      }

      final general = emptyState();
      seedBusinessTemplateInState(general, BusinessType.generalPos);
      expect(general.addons.length, 8);
      for (final a in general.addons) {
        expect(a.imageUrl, startsWith('/images/templates/'));
        expect(a.imageUrl, endsWith('.webp'));
        expect(a.isSample, isFalse);
        expect(a.cost, 0);
      }

      final classic = emptyState();
      seedBusinessTemplateInState(classic, BusinessType.buffetClassic);
      expect(classic.addons.length, 3);
      for (final a in classic.addons) {
        expect(a.imageUrl, startsWith('/images/templates/'));
        expect(a.imageUrl, endsWith('.webp'));
        expect(a.isSample, isFalse);
        expect(a.cost, 0);
      }

      final qr = emptyState();
      seedBusinessTemplateInState(qr, BusinessType.buffetQr);
      expect(qr.addons.length, 3);
      expect(qr.qrMenuItems.length, 12);
      for (final q in qr.qrMenuItems) {
        expect(q.imageUrl, startsWith('/images/templates/'));
        expect(q.imageUrl, endsWith('.webp'));
        expect(q.isSample, isFalse);
      }

      final allUniqueSlugs = <String>{
        ...drink.addons.map((e) => e.imageUrl),
        ...general.addons.map((e) => e.imageUrl),
        ...classic.addons.map((e) => e.imageUrl),
        ...qr.qrMenuItems.map((e) => e.imageUrl),
      };
      expect(allUniqueSlugs.length, 29);

      final bacon = qr.qrMenuItems.firstWhere((q) => q.name == 'เบคอนรมควัน');
      final ribeye = qr.qrMenuItems.firstWhere(
        (q) => q.name == 'เนื้อริบอายสไลด์',
      );
      expect(bacon.priceExtra, 5900);
      expect(ribeye.priceExtra, 7900);
      for (final q in qr.qrMenuItems.where(
        (q) => q.name != 'เบคอนรมควัน' && q.name != 'เนื้อริบอายสไลด์',
      )) {
        expect(q.priceExtra, 0);
      }
    });

    test('deduplicates across mode switches and repeated seeding', () {
      final state = emptyState();
      final first = seedBusinessTemplateInState(state, BusinessType.buffetQr);
      expect(first['addons'], 3);
      expect(first['qr_menu_items'], 12);

      final reseed = seedBusinessTemplateInState(state, BusinessType.buffetQr);
      expect(reseed['packages'], 0);
      expect(reseed['addons'], 0);
      expect(reseed['tables'], 0);
      expect(reseed['qr_menu_items'], 0);
      expect(reseed['skipped'], 25);

      final switched = seedBusinessTemplateInState(
        state,
        BusinessType.generalPos,
      );
      expect(switched['addons'], 7);
      expect(switched['skipped'], 1);
      expect(
        state.addons
            .where((a) => a.name.trim().toLowerCase() == 'น้ำเปล่า')
            .length,
        1,
      );
      expect(state.addons.length, 10);
    });
  });

  group('QR price_extra > 0 billing parity (Audit #2)', () {
    test('timing=after includes price_extra > 0, excludes cancelled/0/settled, '
        'and prevents double-charging across two settle calls', () {
      final now = DateTime.utc(2026, 11, 26, 12, 10);
      final st = _makeBuffetQrState();
      final table = st.tables.first;
      final staff = st.staff.first;
      final cash = st.payments.first;

      sendRound(
        st,
        table,
        TableTotals(a: 2),
        staff,
        'after',
        'pkg-1',
        '',
        sessionId: 'sess-t1',
        now: now,
      );

      st.qrOrders.addAll(<QrOrderRecord>[
        // Valid extra order #1: 2x wagyu (+89฿) + 1x free pork (0฿)
        QrOrderRecord(
          id: 'ord-1',
          sessionId: 'sess-t1',
          tableId: 't1',
          tableName: 'T01',
          orderNo: 1,
          status: 'served',
          createdAt: now,
          updatedAt: now,
          items: const <QrOrderLine>[
            QrOrderLine(
              id: 'oi-1',
              menuItemId: 'm-wagyu',
              itemName: 'วากิวพรีเมียม',
              qty: 2,
              priceExtra: 8900,
            ),
            QrOrderLine(
              id: 'oi-2',
              menuItemId: 'm-pork',
              itemName: 'สามชั้นสไลด์',
              qty: 3,
            ),
          ],
        ),
        // Valid extra order #2: 1x wagyu (+89฿) -> aggregates to qty=3
        QrOrderRecord(
          id: 'ord-2',
          sessionId: 'sess-t1',
          tableId: 't1',
          tableName: 'T01',
          orderNo: 2,
          status: 'pending',
          createdAt: now,
          updatedAt: now,
          items: const <QrOrderLine>[
            QrOrderLine(
              id: 'oi-3',
              menuItemId: 'm-wagyu',
              itemName: 'วากิวพรีเมียม',
              qty: 1,
              priceExtra: 8900,
            ),
          ],
        ),
        // Cancelled order -> must be excluded
        QrOrderRecord(
          id: 'ord-cancelled',
          sessionId: 'sess-t1',
          tableId: 't1',
          tableName: 'T01',
          orderNo: 3,
          status: 'cancelled',
          createdAt: now,
          updatedAt: now,
          items: const <QrOrderLine>[
            QrOrderLine(
              id: 'oi-4',
              menuItemId: 'm-lobster',
              itemName: 'ล็อบสเตอร์',
              qty: 1,
              priceExtra: 49900,
            ),
          ],
        ),
        // Already settled order -> must be excluded
        QrOrderRecord(
          id: 'ord-settled',
          sessionId: 'sess-t1',
          tableId: 't1',
          tableName: 'T01',
          orderNo: 4,
          status: 'served',
          settledBillId: 'old-bill',
          createdAt: now,
          updatedAt: now,
          items: const <QrOrderLine>[
            QrOrderLine(
              id: 'oi-5',
              menuItemId: 'm-uni',
              itemName: 'อูนิ',
              qty: 1,
              priceExtra: 25000,
            ),
          ],
        ),
      ]);

      final open = st.openTables['t1']!;
      final extras = qrExtraLinesForOpenTable(st, open, tableId: 't1');
      expect(extras.length, 1);
      expect(extras.first.name, 'วากิวพรีเมียม');
      expect(extras.first.qty, 3);
      expect(extras.first.price, 8900);

      // 2 * 29900 + 3 * 8900 = 59800 + 26700 = 86500
      expect(tableDue(st, open, tableId: 't1'), 86500);

      // POS Slip preview includes QR extra line & matching total
      final slip = buildTablePosSlip(st, 't1', now: now);
      expect(slip, isNotNull);
      expect(slip!.total, 86500);
      expect(
        slip.lines.any((l) => l.name == 'วากิวพรีเมียม' && l.qty == 3),
        isTrue,
      );

      // SaleState reflects due + payOrder + canPay
      final saleState = SaleState.blankCart(st, 't1', now: now);
      expect(saleState.qrExtraLines.length, 1);
      expect(saleState.due, 86500);
      expect(saleState.payOrder.total, 86500);
      expect(saleState.canPay, isTrue);

      // First settle charges 86500 and marks ord-1 & ord-2 settledBillId
      final first = settle(
        st,
        table,
        TableTotals(),
        staff,
        timing: 'after',
        pkgId: 'pkg-1',
        method: cash,
        received: 90000,
        billId: 'bill-1',
        now: now,
      );
      expect(first.total, 86500);
      expect(
        st.qrOrders.firstWhere((o) => o.id == 'ord-1').settledBillId,
        'bill-1',
      );
      expect(
        st.qrOrders.firstWhere((o) => o.id == 'ord-2').settledBillId,
        'bill-1',
      );
      expect(tableDue(st, open, tableId: 't1'), 0);

      // Add another addon and settle again -> must NOT double-charge wagyu!
      final second = settle(
        st,
        table,
        TableTotals(ad: const <String, int>{'ad-1': 1}),
        staff,
        timing: 'after',
        pkgId: 'pkg-1',
        method: cash,
        received: 5000,
        billId: 'bill-2',
        now: now,
      );
      expect(second.total, 2500);
      expect(second.lines.any((l) => l.name == 'วากิวพรีเมียม'), isFalse);
    });

    test(
      'timing=before charges QR price_extra > 0 after initial buffet payment '
      'and prevents double-charging',
      () {
        final now = DateTime.utc(2026, 11, 26, 13);
        final st = _makeBuffetQrState(timing: 'before');
        final table = st.tables.first;
        final staff = st.staff.first;
        final cash = st.payments.first;

        // 1. Customer pays buffet upfront (2 adults = 59800)
        final initial = settle(
          st,
          table,
          TableTotals(a: 2),
          staff,
          timing: 'before',
          pkgId: 'pkg-1',
          method: cash,
          received: 60000,
          billId: 'bill-init',
          sessionId: 'sess-before-1',
          now: now,
        );
        expect(initial.total, 59800);
        final open = st.openTables['t1']!;
        expect(tableDue(st, open, tableId: 't1'), 0);

        // 2. Customer orders a paid QR extra while eating (+120฿)
        st.qrOrders.add(
          QrOrderRecord(
            id: 'ord-b1',
            sessionId: 'sess-before-1',
            tableId: 't1',
            tableName: 'T01',
            orderNo: 1,
            status: 'served',
            createdAt: now,
            updatedAt: now,
            items: const <QrOrderLine>[
              QrOrderLine(
                id: 'oi-b1',
                menuItemId: 'm-scallop',
                itemName: 'หอยเชลล์ฮอกไกโด',
                qty: 1,
                priceExtra: 12000,
              ),
            ],
          ),
        );

        expect(tableDue(st, open, tableId: 't1'), 12000);
        final slip = buildTablePosSlip(st, 't1', now: now);
        expect(slip!.total, 12000);

        final saleState = SaleState.blankCart(st, 't1', now: now);
        expect(saleState.due, 12000);
        expect(saleState.payOrder.total, 12000);
        expect(saleState.canPay, isTrue);

        // 3. Settle QR extra only (empty cart) -> charges 12000, marks settled
        final extraBill = settle(
          st,
          table,
          TableTotals(),
          staff,
          timing: 'before',
          pkgId: 'pkg-1',
          method: cash,
          received: 12000,
          billId: 'bill-extra',
          now: now,
        );
        expect(extraBill.total, 12000);
        expect(tableDue(st, open, tableId: 't1'), 0);
        expect(
          st.qrOrders.firstWhere((o) => o.id == 'ord-b1').settledBillId,
          'bill-extra',
        );

        // 4. Subsequent addon settlement does NOT double-charge scallop
        final nextBill = settle(
          st,
          table,
          TableTotals(ad: const <String, int>{'ad-1': 1}),
          staff,
          timing: 'before',
          pkgId: 'pkg-1',
          method: cash,
          received: 2500,
          billId: 'bill-addon',
          now: now,
        );
        expect(nextBill.total, 2500);
      },
    );
  });

  group('Menu image helpers & fallback icons', () {
    test('uploadMenuImage falls back to previewDataUrl in mock mode', () async {
      final picked = PickedMenuImage(
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
        mimeType: 'image/webp',
        ext: 'webp',
        previewDataUrl: 'data:image/webp;base64,AQID',
      );
      final url = await uploadMenuImage(picked: picked, shopId: 'shop-1');
      expect(url, 'data:image/webp;base64,AQID');
    });

    test('extractUploadedMenuImagePath guards shop scope and templates', () {
      expect(
        extractUploadedMenuImagePath(
          '/images/templates/thai-tea.webp',
          shopId: 'shop-1',
        ),
        isNull,
      );
      expect(
        extractUploadedMenuImagePath(
          'https://x.supabase.co/storage/v1/object/public/menu-images/other-shop/a.webp',
          shopId: 'shop-1',
        ),
        isNull,
      );
      expect(
        extractUploadedMenuImagePath(
          'https://x.supabase.co/storage/v1/object/public/menu-images/shop-1/abc.webp?t=1',
          shopId: 'shop-1',
        ),
        'shop-1/abc.webp',
      );
    });

    test('menuCategoryIcon varies by category/name', () {
      expect(
        menuCategoryIcon('กาแฟ', 'อเมริกาโน่'),
        HugeIcons.strokeRoundedCoffee01,
      );
      expect(
        menuCategoryIcon('ชา', 'ชาไทย'),
        HugeIcons.strokeRoundedSoftDrink01,
      );
      expect(
        menuCategoryIcon('ขนม', 'บราวนี่'),
        HugeIcons.strokeRoundedIceCream01,
      );
      expect(
        menuCategoryIcon('เนื้อหมู', 'สามชั้น'),
        HugeIcons.strokeRoundedSteak,
      );
      expect(
        menuCategoryIcon('อาหารจานเดียว', 'ข้าวกะเพรา'),
        HugeIcons.strokeRoundedDish01,
      );
    });
  });
}
