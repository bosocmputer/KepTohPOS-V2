import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:app/core/printer/printer_models.dart';
import 'package:app/core/printer/shop_logo_picker.dart';
import 'package:app/core/printer/slip_canvas.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/utils/thai_tax.dart';
import 'package:app/domain/domain.dart';

SlipCanvas _bill(
  (ShopConfig, BillRecord, PaperWidth, bool, String?, ui.Image?, String?) arg,
) {
  final (s, b, w, cp, r, lg, tableQrUrl) = arg;
  final c = SlipCanvas(w);
  final vr = (b.voidReason ?? '').trim();
  final why = vr.isEmpty ? 'ไม่ระบุ' : vr;
  if (b.voided) {
    c.banner(
      '[ ยกเลิกบิล / VOID ]',
      'ยกเลิกโดย ${b.voidBy ?? "-"} · เหตุผล $why',
    );
  }
  const abb = 'ใบเสร็จรับเงิน/ใบกำกับภาษีอย่างย่อ';
  var doc = b.isTaxInvoice ? abb : 'ใบเสร็จรับเงิน';
  if (b.isFullInvoice) doc = 'ใบกำกับภาษี/ใบเสร็จรับเงิน';
  if (b.isSlipPreview) doc = 'ใบแจ้งยอดค่าอาหาร (ยังไม่ได้ชำระเงิน)';
  final copyTag = cp && !b.isSlipPreview ? ' [สำเนา]' : '';
  final d = dkey(DateTime.parse(b.at).toLocal());
  c
    ..header(s, lg, b.taxLines(s, replacesNo: r))
    ..div()
    ..txt('$doc$copyTag', 23, 3);
  if (b.queueNo != null) {
    c.banner('คิว #${padInt(b.queueNo!)}', 'ขายหน้าร้าน');
  }
  if (b.isFullInvoice) {
    final tid = b.buyerTaxId ?? '';
    final br = branchLabel(b.buyerBranch ?? '00000');
    c
      ..txt('ผู้ซื้อ: ${b.buyerName ?? "-"}', 20, 1)
      ..txt(b.buyerAddress ?? '')
      ..txt(tid.isNotEmpty ? 'เลขประจำตัวผู้เสียภาษี: $tid ($br)' : '');
  }
  final svc = 'ค่าบริการ (${fmtQ(s.servicePct)}%)';
  final isBuffet = ShopModeProfile.fromShop(s).useBuffetPackages;
  final isCounterSale =
      b.heads.a + b.heads.c + b.heads.f == 0 && b.tableId == '-';
  c
    ..row('เลขที่ ${b.no}', isCounterSale ? b.tableName : 'โต๊ะ ${b.tableName}')
    ..row('${thDate(d)} · ${thTime(b.at)} น.', 'แคชเชียร์: ${b.staffName}', 19);
  if (isBuffet && !isCounterSale) {
    c.meta((s, b.heads, b.eatUntil, b.timeLimitMin, 'ลูกค้า', ''));
  }
  c
    ..div()
    ..items(b.lines)
    ..div()
    ..row('ยอดรวม', bahtSmart(b.subtotal));
  if (b.discount > 0) c.row('ส่วนลด', '-${bahtSmart(b.discount)}');
  if (b.service > 0) c.row(svc, baht(b.service, 2));
  final vm = b.vatMode ?? s.vatMode;
  final vRate = b.vatRate ?? s.vatRate;
  if (vm != 'none' && b.vat > 0) {
    final mode = vm == 'included' ? 'รวมในราคา' : 'แยกนอก';
    c
      ..row('มูลค่าก่อนภาษี', baht(b.total - b.vat, 2))
      ..row('VAT ${fmtQ(vRate)}% ($mode)', baht(b.vat, 2));
  }
  if (b.rounding != 0) c.row('ปัดเศษ', baht(b.rounding, 2));
  final wait = 'สถานะ: รอชำระเงิน (${b.methodName})';
  final pL = b.isSlipPreview ? wait : 'ชำระโดย ${b.methodName}';
  final isCash = b.methodType == 'cash' && !b.isSlipPreview;
  final info = b.bankAccountInfo ?? '';
  c
    ..row('รวมทั้งสิ้น', bahtSmart(b.total), 27, b.voided ? 11 : 3)
    ..row(pL, isCash ? 'รับเงิน ${baht(b.received, 2)}' : '', 19);
  if (info.isNotEmpty) c.row('บัญชีรับโอน', info, 19, 2);
  if (isCash) c.row('เงินทอน', bahtSmart(b.change), 20, 2);
  final pp = s.promptpay.trim();
  if (!b.voided && pp.isNotEmpty && (b.methodType == 'qr' || b.isSlipPreview)) {
    c
      ..txt('สแกน QR พร้อมเพย์เพื่อชำระเงิน', 20, 3)
      ..txt('พร้อมเพย์ $pp · ยอดโอน ${bahtSmart(b.total)}', 18, 2)
      ..qr(promptPayPayload(pp, b.total));
  }
  final qrUrl = tableQrUrl?.trim() ?? '';
  if (!b.voided && qrUrl.isNotEmpty) {
    c
      ..div()
      ..txt('สแกน QR สั่งอาหาร', 22, 3)
      ..qr(qrUrl, 190)
      ..txt('สแกนสั่งอาหารได้พร้อมกันหลายคน', 18, 2);
  }
  if (s.receiptFooter.isNotEmpty) c.div();
  return c..txt(s.receiptFooter, 19, 2);
}

Future<Uint8List> renderBillEscPos({
  required ShopConfig shop,
  required BillRecord bill,
  required PaperWidth paperWidth,
  bool isCopy = false,
  String? replacesNo,
  bool printLogo = true,
  String? logoDataUrl,
  String? tableQrUrl,
}) =>
    resolveShopLogo(shop, printLogo: printLogo, logoDataUrl: logoDataUrl).then(
      (lg) =>
          _bill((shop, bill, paperWidth, isCopy, replacesNo, lg, tableQrUrl))
              .out(),
    );

Future<Uint8List> renderReceiptPngBytes({
  required ShopConfig shop,
  required BillRecord bill,
  required PaperWidth paperWidth,
  bool isCopy = false,
  String? replacesNo,
  bool printLogo = true,
  String? logoDataUrl,
  String? tableQrUrl,
}) =>
    resolveShopLogo(shop, printLogo: printLogo, logoDataUrl: logoDataUrl).then(
      (lg) =>
          _bill((shop, bill, paperWidth, isCopy, replacesNo, lg, tableQrUrl))
              .out(png: true),
    );

Future<Uint8List> renderTableSummaryEscPos({
  required ShopConfig shop,
  required TableSummarySlip summary,
  required PaperWidth paperWidth,
  bool printLogo = true,
  String? logoDataUrl,
}) => resolveShopLogo(shop, printLogo: printLogo, logoDataUrl: logoDataUrl)
    .then((lg) {
      final s = summary;
      final vs = s.voidedCount > 0 ? ' · ยกเลิก ${s.voidedCount}' : '';
      final late = s.timer.late ? s.timer.text : '';
      final m = (
        shop,
        s.heads,
        s.eatUntil,
        s.timeLimitMin,
        'ลูกค้าสุทธิ',
        late,
      );
      final isBuffet = ShopModeProfile.fromShop(shop).useBuffetPackages;
      final c = SlipCanvas(paperWidth)
        ..header(shop, lg)
        ..div()
        ..txt('ใบสรุปยอดโต๊ะ (ไม่ใช่ใบกำกับภาษี)', 23, 3)
        ..row('โต๊ะ ${s.tableName}', 'เปิดโต๊ะ ${thTime(s.openedAt)} น.');
      if (isBuffet) c.meta(m);
      c
        ..div()
        ..txt('รายการบิลย่อย (${s.bills.length} บิล$vs)', 19, 1);
      for (final b in s.bills) {
        final tag = b.voided ? ' [ยกเลิก]' : '';
        final lbl = '#${b.no} (${thTime(b.at)} น.) · ${b.methodName}$tag';
        c.row(lbl, bahtSmart(b.total), 19, b.voided ? 10 : 2);
      }
      final netL = 'รวมสุทธิทั้งโต๊ะ (${s.activeBillCount} บิล)';
      return (c
            ..div()
            ..txt('รายการอาหารและเครื่องดื่มรวม', 19, 1)
            ..items(s.mergedLines)
            ..div()
            ..row(netL, bahtSmart(s.total), 25, 3))
          .out();
    });

Future<Uint8List> renderQueueTicketEscPos({
  required ShopConfig shop,
  required BillRecord bill,
  required PaperWidth paperWidth,
}) {
  final c = SlipCanvas(paperWidth);
  if (bill.queueNo != null) {
    c.banner('คิว #${padInt(bill.queueNo!)}', 'ใบคิวชง / ออเดอร์');
  } else {
    c.banner('ใบคิวชง / ออเดอร์');
  }
  c
    ..row('#${bill.no}', '${thTime(bill.at)} น.', 19, 2)
    ..div();
  for (final l in bill.lines) {
    c.txt('${l.qty}x ${l.name}', 25, 1);
    for (final m in l.modifiers) {
      final line = m.groupName.isNotEmpty
          ? '• ${m.groupName}: ${m.optionName}'
          : '• ${m.optionName}';
      c.txt(line, 20);
    }
    if (l.note.trim().isNotEmpty) {
      c.txt('หมายเหตุ: ${l.note.trim()}', 20, 1);
    }
  }
  final shopName = shop.name.isNotEmpty ? shop.name : 'เก็บโต๊ะ POS';
  return (c
        ..div()
        ..txt(shopName, 19, 2))
      .out();
}

SlipCanvas _tableQrTicket({
  required ShopConfig shop,
  required String tableName,
  required String packageName,
  required DateTime openedAt,
  required String qrUrl,
  required PaperWidth paperWidth,
  DateTime? eatUntil,
  ui.Image? logo,
}) {
  final shopName = shop.name.isNotEmpty ? shop.name : 'เก็บโต๊ะ POS';
  final pkg = packageName.trim();
  final c = SlipCanvas(paperWidth)
    ..logo(logo)
    ..txt(shopName, 26, 3)
    ..banner('โต๊ะ $tableName', pkg.isNotEmpty ? pkg : null)
    ..row(
      'เปิดโต๊ะ',
      '${thTime(openedAt.toUtc().toIso8601String())} น.',
      19,
      2,
    );
  if (eatUntil != null) {
    c.row(
      'ทานได้ถึง',
      '${thTime(eatUntil.toUtc().toIso8601String())} น.',
      19,
      2,
    );
  }
  c
    ..div()
    ..qr(qrUrl, 220)
    ..txt('สแกน QR เพื่อสั่งอาหารได้พร้อมกันหลายคน', 19, 3)
    ..txt(qrUrl, 15, 2);
  if (shop.receiptFooter.isNotEmpty) {
    c
      ..div()
      ..txt(shop.receiptFooter, 18, 2);
  }
  return c;
}

Future<Uint8List> renderTableQrTicketEscPos({
  required ShopConfig shop,
  required String tableName,
  required String packageName,
  required DateTime openedAt,
  required String qrUrl,
  required PaperWidth paperWidth,
  DateTime? eatUntil,
  bool printLogo = true,
  String? logoDataUrl,
}) =>
    resolveShopLogo(shop, printLogo: printLogo, logoDataUrl: logoDataUrl).then(
      (lg) => _tableQrTicket(
        shop: shop,
        tableName: tableName,
        packageName: packageName,
        openedAt: openedAt,
        eatUntil: eatUntil,
        qrUrl: qrUrl,
        paperWidth: paperWidth,
        logo: lg,
      ).out(),
    );

Future<Uint8List> renderTableQrTicketPngBytes({
  required ShopConfig shop,
  required String tableName,
  required String packageName,
  required DateTime openedAt,
  required String qrUrl,
  required PaperWidth paperWidth,
  DateTime? eatUntil,
  bool printLogo = true,
  String? logoDataUrl,
}) =>
    resolveShopLogo(shop, printLogo: printLogo, logoDataUrl: logoDataUrl).then(
      (lg) => _tableQrTicket(
        shop: shop,
        tableName: tableName,
        packageName: packageName,
        openedAt: openedAt,
        eatUntil: eatUntil,
        qrUrl: qrUrl,
        paperWidth: paperWidth,
        logo: lg,
      ).out(png: true),
    );

SlipCanvas _kitchenTicket({
  required ShopConfig shop,
  required String tableName,
  required QrOrderRecord order,
  required PaperWidth paperWidth,
}) {
  final c = SlipCanvas(paperWidth)
    ..txt('ใบสั่งครัว', 24, 3)
    ..banner('โต๊ะ $tableName', 'รอบที่ #${order.orderNo}')
    ..row(
      'เวลาสั่ง',
      '${thTime(order.createdAt.toUtc().toIso8601String())} น.',
      19,
      2,
    );
  if (order.submittedBy.trim().isNotEmpty) {
    c.row('ผู้สั่ง', order.submittedBy.trim(), 19, 2);
  }
  c.div();
  for (final line in order.items) {
    c.row(line.itemName, 'x${line.qty}', 25, 3);
  }
  if (order.note.trim().isNotEmpty) {
    c
      ..div()
      ..banner('หมายเหตุ', order.note.trim());
  }
  final shopName = shop.name.isNotEmpty ? shop.name : 'เก็บโต๊ะ POS';
  return c
    ..div()
    ..txt(shopName, 19, 2);
}

Future<Uint8List> renderKitchenTicketEscPos({
  required ShopConfig shop,
  required String tableName,
  required QrOrderRecord order,
  required PaperWidth paperWidth,
}) => _kitchenTicket(
  shop: shop,
  tableName: tableName,
  order: order,
  paperWidth: paperWidth,
).out();

Future<Uint8List> renderKitchenTicketPngBytes({
  required ShopConfig shop,
  required String tableName,
  required QrOrderRecord order,
  required PaperWidth paperWidth,
}) => _kitchenTicket(
  shop: shop,
  tableName: tableName,
  order: order,
  paperWidth: paperWidth,
).out(png: true);

Future<Uint8List> renderTestPrintEscPos({
  required ShopConfig shop,
  required PaperWidth paperWidth,
  required String connectionLabel,
  bool printLogo = true,
  String? logoDataUrl,
}) => resolveShopLogo(shop, printLogo: printLogo, logoDataUrl: logoDataUrl)
    .then((lg) {
      final now = DateTime.now();
      final dt =
          '${thDate(dkey(now))} ${thTime(now.toUtc().toIso8601String())} น.';
      final rawPp = shop.promptpay.trim();
      final pp = rawPp.isNotEmpty ? rawPp : '0812345678';
      final sName = shop.name.isNotEmpty ? shop.name : 'KepToh POS Demo';
      const th1 =
          'ทดสอบภาษาไทย: กขคง จฉชซ ญฎฏฐ ฒณดต ถทธน บปผฝ พฟภม ยรลว ศษสห ฬอฮ';
      const th2 =
          'วรรณยุกต์ไม่ลอย: น้ำจิ้มสุกี้ หมูกระทะ กุ้งแม่น้ำเผา ฿1,289.50';
      return (SlipCanvas(paperWidth)
            ..logo(lg)
            ..banner('เก็บโต๊ะ POS — ทดสอบเครื่องพิมพ์', sName)
            ..row('ช่องทาง', connectionLabel, 20, 2)
            ..row('ขนาดกระดาษ', paperWidth.label, 19, 2)
            ..row('เวลาทดสอบ', dt, 19, 2)
            ..div()
            ..txt(th1, 20)
            ..txt(th2, 21, 1)
            ..div()
            ..qr(promptPayPayload(pp, 8900), 185)
            ..txt('พร้อมพิมพ์ใบเสร็จหน้าร้าน KepToh POS', 20, 3))
          .out();
    });
