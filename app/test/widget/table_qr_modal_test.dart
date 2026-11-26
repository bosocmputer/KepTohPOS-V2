import 'package:app/core/theme/app_theme.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/sale/presentation/widgets/table_qr_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

const ShopConfig _kShop = ShopConfig(
  name: 'ร้านชาบูบุฟเฟต์ QR',
  businessType: BusinessType.buffetQr,
);

void main() {
  testWidgets(
    'TableQrModal auto-issues token, copies, prints, and confirms regenerate',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              final args = call.arguments as Map<dynamic, dynamic>;
              copiedText = args['text'] as String?;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final issueCalls = <bool>[];
      final printedUrls = <String>[];
      var seq = 0;
      final fixedNow = DateTime(2026, 11, 26, 12, 30);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: TableQrModal(
              shop: _kShop,
              tableName: 'A1',
              packageName: 'บุฟเฟต์เนื้อพรีเมียม',
              openedAt: DateTime(2026, 11, 26, 12),
              eatUntil: DateTime(2026, 11, 26, 13, 30),
              fixedNow: fixedNow,
              sessionId: 'sess-a1',
              baseOrigin: 'https://pos.keptoh.app',
              onIssueToken: ({regenerate = false}) async {
                issueCalls.add(regenerate);
                seq++;
                return regenerate ? 'tok-new-$seq' : 'tok-init-$seq';
              },
              onPrintTicket: (url) async => printedUrls.add(url),
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Auto-issues initial token (regenerate: false)
      expect(issueCalls, <bool>[false]);
      const expectedUrl = 'https://pos.keptoh.app/qr/?t=tok-init-1';
      expect(find.byType(QrImageView), findsOneWidget);
      expect(find.text('โต๊ะ A1'), findsOneWidget);
      expect(find.text('บุฟเฟต์เนื้อพรีเมียม'), findsOneWidget);
      expect(find.text(expectedUrl), findsOneWidget);
      expect(find.textContaining('เหลือ 1 ชม.'), findsOneWidget);

      // Copy link writes exact URL to Clipboard and shows feedback
      await tester.tap(find.byKey(const ValueKey('table-qr-copy-btn')));
      await tester.pump();
      expect(copiedText, expectedUrl);
      expect(find.text('คัดลอกลิงก์ QR แล้ว'), findsWidgets);

      // Print invokes onPrintTicket with exact QR URL
      await tester.tap(find.byKey(const ValueKey('table-qr-print-btn')));
      await tester.pumpAndSettle();
      expect(printedUrls, <String>[expectedUrl]);

      // Tapping Regenerate shows Confirm warning first without issuing yet
      await tester.tap(find.byKey(const ValueKey('table-qr-regenerate-btn')));
      await tester.pumpAndSettle();
      expect(find.textContaining('QR เดิมจะใช้งานไม่ได้ทันที'), findsOneWidget);
      expect(issueCalls, <bool>[false]);

      // Cancelling keeps original token
      await tester.tap(
        find.byKey(const ValueKey('table-qr-regenerate-cancel-btn')),
      );
      await tester.pumpAndSettle();
      expect(issueCalls, <bool>[false]);
      expect(find.text(expectedUrl), findsOneWidget);

      // Confirming calls onIssueToken(regenerate: true) and updates URL
      await tester.tap(find.byKey(const ValueKey('table-qr-regenerate-btn')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('table-qr-regenerate-confirm-btn')),
      );
      await tester.pumpAndSettle();

      expect(issueCalls, <bool>[false, true]);
      expect(
        find.text('https://pos.keptoh.app/qr/?t=tok-new-2'),
        findsOneWidget,
      );
    },
  );

  testWidgets('TableQrModal shows ไม่จำกัดเวลา when eatUntil is null', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(brightness: Brightness.light),
        home: Scaffold(
          body: TableQrModal(
            shop: _kShop,
            tableName: 'B2',
            packageName: 'บุฟเฟต์ไม่จำกัดเวลา',
            openedAt: DateTime(2026, 11, 26, 12),
            sessionId: 'sess-b2',
            baseOrigin: 'https://keptoh.app',
            onIssueToken: ({regenerate = false}) async => 'tok-unlimited',
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('ไม่จำกัดเวลา'), findsOneWidget);
    expect(find.text('https://keptoh.app/qr/?t=tok-unlimited'), findsOneWidget);
  });
}
