import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/sale/presentation/widgets/receipt_card.dart';
import 'package:app/features/setup/presentation/pages/setup_page.dart';
import 'package:app/features/stock/presentation/cubit/stock_cubit.dart';
import 'package:app/features/stock/presentation/widgets/purchase_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

BillRecord _buildReceiptBill(List<OrderLineItem> lines) => BillRecord(
  id: 'b-note',
  no: '00001-POS01-000001',
  date: '2026-11-27',
  at: '2026-11-27T12:30:00',
  tableId: '-',
  tableName: '',
  queueNo: 1,
  staffId: 'st1',
  staffName: 'มุก',
  packageId: '',
  lines: lines,
  service: 0,
  rounding: 0,
  change: 0,
  subtotal: 4500,
  vat: 0,
  total: 4500,
  heads: HeadsCount(a: 1),
  methodId: 'pm-cash',
  methodName: 'เงินสด',
  methodType: 'cash',
  received: 5000,
);

PosState _buildShopState(BusinessType businessType) => PosState(
  startDate: '2026-11-27',
  shop: ShopConfig(name: 'ร้านทดสอบ', businessType: businessType),
  packages: const <PackageItem>[],
  addons: <AddonItem>[
    AddonItem(
      id: 'ad-tea',
      name: 'ชาไทย',
      category: 'เครื่องดื่ม',
      price: 4500,
      cost: 1500,
      stock: 20,
      stockMode: 'recipe',
    ),
  ],
  suppliers: const <SupplierItem>[SupplierItem(id: 'sup1', name: 'ตลาดสด')],
  ingredients: const <IngredientItem>[
    IngredientItem(
      id: 'ing1',
      name: 'ผงชาไทย',
      unit: 'กก.',
      lastCost: 22000,
      par: 1,
      supplierId: 'sup1',
      category: 'วัตถุดิบ',
      use: 0,
    ),
  ],
  addonRecipes: const <AddonRecipeItem>[
    AddonRecipeItem(
      id: 'rec1',
      addonId: 'ad-tea',
      ingredientId: 'ing1',
      qty: 0.025,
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

Widget _wrap(Widget child) => MaterialApp(
  theme: AppTheme.build(brightness: Brightness.light),
  home: Scaffold(body: child),
);

void main() {
  group('Quick UX Polish', () {
    testWidgets(
      '1) ReceiptCard shows trimmed item note with and without modifiers',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(900, 1600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const shop = ShopConfig(
          name: 'ร้านชานม',
          businessType: BusinessType.drinkStall,
        );
        final bill = _buildReceiptBill(const <OrderLineItem>[
          OrderLineItem(
            type: 'addon',
            id: 'ad1',
            name: 'ชาไทย',
            qty: 1,
            price: 4500,
            note: '  ไม่รับหลอด  ',
          ),
          OrderLineItem(
            type: 'addon',
            id: 'ad2',
            name: 'กาแฟเย็น',
            qty: 1,
            price: 5500,
            modifiers: <SelectedModifier>[
              SelectedModifier(
                groupId: 'g-sweet',
                groupName: 'ความหวาน',
                optionId: 'o-50',
                optionName: 'หวาน 50%',
              ),
            ],
            note: 'ไม่รับหลอด',
          ),
          OrderLineItem(
            type: 'addon',
            id: 'ad3',
            name: 'น้ำเปล่า',
            qty: 1,
            price: 1500,
            note: '   ',
          ),
        ]);

        await tester.pumpWidget(
          _wrap(
            SingleChildScrollView(
              child: ReceiptCard(shop: shop, bill: bill),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('หมายเหตุ: ไม่รับหลอด'), findsNWidgets(2));
        expect(find.textContaining('หวาน 50%'), findsOneWidget);
        expect(find.text('หมายเหตุ: '), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '2) PurchaseModal uses mode-aware hint copy for non-buffet and buffet',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const nonBuffetHint =
            'ซื้อวัตถุดิบซ้ำทุกวัน กดครั้งเดียวแล้วแก้เฉพาะตัวเลข';
        const buffetHint =
            'ร้านบุฟเฟต์/หมูกระทะซื้อของซ้ำทุกวัน '
            'กดครั้งเดียวแล้วแก้เฉพาะตัวเลข';

        for (final type in const <BusinessType>[
          BusinessType.drinkStall,
          BusinessType.generalPos,
        ]) {
          final repo = MockPosRepository.fromState(
            _buildShopState(type),
            sessionStaffId: 'st1',
          );
          final cubit = StockCubit(repo, now: DateTime(2026, 11, 27, 12));
          addTearDown(cubit.close);

          await tester.pumpWidget(
            _wrap(
              PurchaseModal(
                state: cubit.state,
                initialDate: '2026-11-27',
                initialSupplierId: 'sup1',
                initialLines: const <PurchaseModalLineDraft>[
                  PurchaseModalLineDraft(ingId: 'ing1', qty: '1', total: '100'),
                ],
                onSave: ({
                  required date,
                  required supplierId,
                  required note,
                  required lines,
                  editId,
                }) {},
                onClose: () {},
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text(nonBuffetHint), findsOneWidget);
          expect(find.textContaining('หมูกระทะ'), findsNothing);
          expect(tester.takeException(), isNull);
        }

        for (final type in const <BusinessType>[
          BusinessType.buffetClassic,
          BusinessType.buffetQr,
        ]) {
          final repo = MockPosRepository.fromState(
            _buildShopState(type),
            sessionStaffId: 'st1',
          );
          final cubit = StockCubit(repo, now: DateTime(2026, 11, 27, 12));
          addTearDown(cubit.close);

          await tester.pumpWidget(
            _wrap(
              PurchaseModal(
                state: cubit.state,
                initialDate: '2026-11-27',
                initialSupplierId: 'sup1',
                initialLines: const <PurchaseModalLineDraft>[
                  PurchaseModalLineDraft(ingId: 'ing1', qty: '1', total: '100'),
                ],
                onSave: ({
                  required date,
                  required supplierId,
                  required note,
                  required lines,
                  editId,
                }) {},
                onClose: () {},
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text(buffetHint), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    for (final (label, size) in const <(String, Size)>[
      ('Desktop 1280x800', Size(1280, 800)),
      ('Tablet 1024x768', Size(1024, 768)),
    ]) {
      testWidgets('3) Setup addons stock column shows "ตัดตามสูตร (1)" without '
          'truncation or overflow on $label', (tester) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final repo = MockPosRepository.fromState(
          _buildShopState(BusinessType.drinkStall),
          sessionStaffId: 'st1',
        );

        await tester.pumpWidget(
          _wrap(SetupPage(repo: repo, initialTab: 'addons')),
        );
        await tester.pumpAndSettle();

        final pillTextFinder = find.text('ตัดตามสูตร (1)');
        expect(pillTextFinder, findsOneWidget);

        final colBoxFinder = find
            .ancestor(
              of: pillTextFinder,
              matching: find.byWidgetPredicate(
                (w) => w is SizedBox && w.width == 148,
              ),
            )
            .first;
        expect(colBoxFinder, findsOneWidget);

        final textWidget = tester.widget<Text>(pillTextFinder);
        final painter = TextPainter(
          text: TextSpan(text: textWidget.data, style: textWidget.style),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        final renderedSize = tester.getSize(pillTextFinder);
        expect(renderedSize.width + 0.5, greaterThanOrEqualTo(painter.width));

        expect(tester.takeException(), isNull);
      });
    }
  });
}
