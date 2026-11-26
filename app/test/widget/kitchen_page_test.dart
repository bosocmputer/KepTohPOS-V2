import 'package:app/core/data/mock_pos_repository.dart';
import 'package:app/core/layout/app_shell.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/kitchen/presentation/cubit/kitchen_cubit.dart';
import 'package:app/features/kitchen/presentation/pages/kitchen_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

MockPosRepository _buildQrRepo({
  required DateTime now,
  List<QrOrderRecord> orders = const <QrOrderRecord>[],
  List<QrServiceRequestRecord> requests = const <QrServiceRequestRecord>[],
}) => MockPosRepository.createFallback(now: now)
  ..update((s) {
    s.shop = s.shop.copyWith(businessType: BusinessType.buffetQr);
    s.qrOrders
      ..clear()
      ..addAll(orders);
    s.qrServiceRequests
      ..clear()
      ..addAll(requests);
  });

QrOrderRecord _sampleOrder({
  required String id,
  required String tableName,
  required int orderNo,
  required DateTime createdAt,
  String status = 'pending',
  String submittedBy = 'ลูกค้า A',
  String note = '',
  List<QrOrderLine>? items,
}) => QrOrderRecord(
  id: id,
  sessionId: 'sess-$tableName',
  tableId: 't-$tableName',
  tableName: tableName,
  orderNo: orderNo,
  status: status,
  submittedBy: submittedBy,
  note: note,
  createdAt: createdAt,
  updatedAt: createdAt,
  items:
      items ??
      const <QrOrderLine>[
        QrOrderLine(id: 'l1', itemName: 'หมูสามชั้นสไลซ์', qty: 3),
        QrOrderLine(
          id: 'l2',
          itemName: 'กุ้งแม่น้ำพรีเมียม',
          qty: 1,
          priceExtra: 5900,
        ),
      ],
);

Widget _pumpKitchenHarness(MockPosRepository repo, DateTime now) =>
    RepositoryProvider<PosRepository>.value(
      value: repo,
      child: MaterialApp(
        theme: AppTheme.build(brightness: Brightness.light),
        home: Scaffold(
          body: BlocProvider<KitchenCubit>(
            create: (_) => KitchenCubit(repo: repo, now: now),
            child: const KitchenPage(),
          ),
        ),
      ),
    );

void main() {
  final fixedNow = DateTime(2026, 11, 26, 19, 30);

  group('KitchenPage', () {
    testWidgets(
      'displays open service requests strip and resolves request on tap',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = _buildQrRepo(
          now: fixedNow,
          requests: <QrServiceRequestRecord>[
            QrServiceRequestRecord(
              id: 'req-soup',
              sessionId: 's1',
              tableId: 't1',
              tableName: 'A1',
              kind: 'soup',
              status: 'open',
              createdAt: fixedNow.subtract(const Duration(minutes: 2)),
            ),
            QrServiceRequestRecord(
              id: 'req-bill',
              sessionId: 's2',
              tableId: 't2',
              tableName: 'B2',
              kind: 'bill',
              status: 'open',
              createdAt: fixedNow.subtract(const Duration(minutes: 1)),
            ),
          ],
        );
        addTearDown(repo.dispose);

        await tester.pumpWidget(_pumpKitchenHarness(repo, fixedNow));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('kitchen-service-requests-strip')),
          findsOneWidget,
        );
        expect(find.text('ขอเติมน้ำซุป'), findsOneWidget);
        expect(find.text('ขอเช็กบิล'), findsOneWidget);
        expect(find.text('2 นาทีที่แล้ว'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('resolve-service-req-soup')),
        );
        await tester.pumpAndSettle();

        expect(
          repo.state.qrServiceRequests
              .firstWhere((r) => r.id == 'req-soup')
              .status,
          'done',
        );
        expect(find.text('ขอเติมน้ำซุป'), findsNothing);
        expect(find.text('ขอเช็กบิล'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('resolve-service-req-bill')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('kitchen-service-requests-strip')),
          findsNothing,
        );
      },
    );

    testWidgets('progresses order pending -> preparing -> served across tabs', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1024, 768);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final repo = _buildQrRepo(
        now: fixedNow,
        orders: <QrOrderRecord>[
          _sampleOrder(
            id: 'ord-1',
            tableName: 'A1',
            orderNo: 1,
            createdAt: fixedNow.subtract(const Duration(minutes: 4)),
            note: 'ขอแยกผักไม่ใส่หอม',
          ),
        ],
      );
      addTearDown(repo.dispose);

      await tester.pumpWidget(_pumpKitchenHarness(repo, fixedNow));
      await tester.pumpAndSettle();

      expect(find.text('โต๊ะ A1'), findsOneWidget);
      expect(find.text('หมูสามชั้นสไลซ์'), findsOneWidget);
      expect(find.text('x3'), findsOneWidget);
      expect(find.text('ขอแยกผักไม่ใส่หอม'), findsOneWidget);

      // pending -> preparing
      await tester.tap(find.byKey(const ValueKey('kitchen-start-ord-1')));
      await tester.pumpAndSettle();

      expect(
        repo.state.qrOrders.firstWhere((o) => o.id == 'ord-1').status,
        'preparing',
      );
      expect(find.byKey(const ValueKey('kitchen-order-ord-1')), findsNothing);

      // Switch to กำลังทำ tab -> mark served
      await tester.tap(find.byKey(const ValueKey('kitchen-tab-preparing')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('kitchen-order-ord-1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kitchen-serve-ord-1')));
      await tester.pumpAndSettle();

      expect(
        repo.state.qrOrders.firstWhere((o) => o.id == 'ord-1').status,
        'served',
      );

      // Switch to เสิร์ฟแล้ว tab -> order is shown
      await tester.tap(find.byKey(const ValueKey('kitchen-tab-served')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('kitchen-order-ord-1')), findsOneWidget);
    });

    testWidgets(
      'cancel guardrail opens Confirm dialog before cancelling order',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = _buildQrRepo(
          now: fixedNow,
          orders: <QrOrderRecord>[
            _sampleOrder(
              id: 'ord-cancel',
              tableName: 'C3',
              orderNo: 2,
              createdAt: fixedNow.subtract(const Duration(minutes: 3)),
            ),
          ],
        );
        addTearDown(repo.dispose);

        await tester.pumpWidget(_pumpKitchenHarness(repo, fixedNow));
        await tester.pumpAndSettle();

        // Tap cancel -> dismiss keeps order pending
        await tester.tap(
          find.byKey(const ValueKey('kitchen-cancel-ord-cancel')),
        );
        await tester.pumpAndSettle();

        expect(find.text('ยกเลิกออเดอร์รอบที่ #2'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('kitchen-cancel-dismiss-ord-cancel')),
        );
        await tester.pumpAndSettle();

        expect(
          repo.state.qrOrders.firstWhere((o) => o.id == 'ord-cancel').status,
          'pending',
        );

        // Tap cancel again -> confirm updates status to cancelled
        await tester.tap(
          find.byKey(const ValueKey('kitchen-cancel-ord-cancel')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('kitchen-cancel-confirm-ord-cancel')),
        );
        await tester.pumpAndSettle();

        expect(
          repo.state.qrOrders.firstWhere((o) => o.id == 'ord-cancel').status,
          'cancelled',
        );
      },
    );

    testWidgets(
      'shows live new-order banner when stream emits new pending order',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = _buildQrRepo(now: fixedNow);
        addTearDown(repo.dispose);

        await tester.pumpWidget(_pumpKitchenHarness(repo, fixedNow));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('kitchen-new-order-banner')),
          findsNothing,
        );

        repo.update((s) {
          s.qrOrders.add(
            _sampleOrder(
              id: 'ord-live-1',
              tableName: 'D4',
              orderNo: 1,
              createdAt: fixedNow,
            ),
          );
        });
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('kitchen-new-order-banner')),
          findsOneWidget,
        );
        expect(find.text('มีออเดอร์ใหม่เข้า 1 รายการ'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('kitchen-dismiss-alert-btn')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('kitchen-new-order-banner')),
          findsNothing,
        );
      },
    );

    testWidgets('renders with zero RenderFlex overflow at Mobile (390x844) '
        'and Tablet (1024x768)', (tester) async {
      final errors = <FlutterErrorDetails>[];
      final prevHandler = FlutterError.onError;
      FlutterError.onError = errors.add;
      addTearDown(() => FlutterError.onError = prevHandler);

      final repo = _buildQrRepo(
        now: fixedNow,
        orders: <QrOrderRecord>[
          _sampleOrder(
            id: 'ord-m1',
            tableName: 'VIP-1',
            orderNo: 1,
            createdAt: fixedNow.subtract(const Duration(minutes: 8)),
            note: 'ขอเนื้อไม่ติดมัน น้ำจิ้มสุกี้เพิ่ม 2 ถ้วย',
          ),
          _sampleOrder(
            id: 'ord-m2',
            tableName: 'A2',
            orderNo: 2,
            createdAt: fixedNow.subtract(const Duration(minutes: 5)),
          ),
          _sampleOrder(
            id: 'ord-m3',
            tableName: 'B5',
            orderNo: 3,
            createdAt: fixedNow.subtract(const Duration(minutes: 1)),
          ),
        ],
        requests: <QrServiceRequestRecord>[
          QrServiceRequestRecord(
            id: 'req-m1',
            sessionId: 's1',
            tableId: 't1',
            tableName: 'VIP-1',
            kind: 'grill',
            status: 'open',
            createdAt: fixedNow.subtract(const Duration(minutes: 3)),
          ),
        ],
      );
      addTearDown(repo.dispose);

      for (final size in const <Size>[Size(390, 844), Size(1024, 768)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        await tester.pumpWidget(_pumpKitchenHarness(repo, fixedNow));
        await tester.pumpAndSettle();
      }
      addTearDown(tester.view.reset);

      expect(errors, isEmpty);
    });

    testWidgets(
      'AppShell for buffetQr removes Phase B banner and shows kitchen nav '
      'badge equal to pendingOrders + openServiceRequests',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final repo = _buildQrRepo(
          now: fixedNow,
          orders: <QrOrderRecord>[
            _sampleOrder(
              id: 'ord-b1',
              tableName: 'A1',
              orderNo: 1,
              createdAt: fixedNow,
            ),
            _sampleOrder(
              id: 'ord-b2',
              tableName: 'A2',
              orderNo: 1,
              createdAt: fixedNow,
            ),
            _sampleOrder(
              id: 'ord-b3',
              tableName: 'A3',
              orderNo: 1,
              createdAt: fixedNow,
              status: 'preparing',
            ),
          ],
          requests: <QrServiceRequestRecord>[
            QrServiceRequestRecord(
              id: 'req-b1',
              sessionId: 's1',
              tableId: 't1',
              tableName: 'A1',
              kind: 'soup',
              status: 'open',
              createdAt: fixedNow,
            ),
            QrServiceRequestRecord(
              id: 'req-b2',
              sessionId: 's2',
              tableId: 't2',
              tableName: 'A2',
              kind: 'staff',
              status: 'done',
              createdAt: fixedNow,
            ),
          ],
        );
        addTearDown(repo.dispose);

        final modeProfile = ShopModeProfile.forType(BusinessType.buffetQr);

        await tester.pumpWidget(
          RepositoryProvider<PosRepository>.value(
            value: repo,
            child: MaterialApp(
              theme: AppTheme.build(brightness: Brightness.light),
              home: AppShell(
                activeViewId: 'tables',
                modeProfile: modeProfile,
                initialDrawerOpen: true,
                onNavigate: (_) {},
                child: const SizedBox.shrink(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Phase B placeholder banner must be completely gone
        expect(find.byKey(const ValueKey('qr-phase-b-banner')), findsNothing);

        // Kitchen nav item visible with badge = 2 pending + 1 open = 3
        expect(
          find.byKey(const ValueKey('drawer-nav-kitchen')),
          findsOneWidget,
        );
        final drawerBadge = find.byKey(const ValueKey('nav-badge-kitchen'));
        expect(drawerBadge, findsOneWidget);
        expect(
          find.descendant(of: drawerBadge, matching: find.text('3')),
          findsOneWidget,
        );

        // Mobile bottom nav also shows kitchen item and badge = 3
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('bottom-nav-kitchen')),
          findsOneWidget,
        );
        final bottomBadge = find.byKey(
          const ValueKey('bottom-nav-badge-kitchen'),
        );
        expect(bottomBadge, findsOneWidget);
        expect(
          find.descendant(of: bottomBadge, matching: find.text('3')),
          findsOneWidget,
        );

        // Resolving 1 service request reactively updates badge from 3 -> 2
        await repo.resolveQrServiceRequest('req-b1');
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: bottomBadge, matching: find.text('2')),
          findsOneWidget,
        );
      },
    );
  });
}
