import 'package:app/core/printer/printer_hub.dart';
import 'package:app/domain/domain.dart';
import 'package:flutter_test/flutter_test.dart';

const ShopConfig _kQrShop = ShopConfig(
  name: 'ร้านชาบู QR เก็บโต๊ะ',
  branch: 'สาขาอารีย์',
  phone: '089-111-2222',
  businessType: BusinessType.buffetQr,
  receiptFooter: 'ขอบคุณที่ใช้บริการ',
);

final QrOrderRecord _kQrOrder = QrOrderRecord(
  id: 'ord-1',
  sessionId: 'sess-a1',
  tableId: 't1',
  tableName: 'A1',
  orderNo: 3,
  status: 'pending',
  submittedBy: 'ลูกค้า A',
  note: 'ไม่ใส่ผักชี ขอเผ็ดน้อย',
  createdAt: DateTime.utc(2026, 11, 26, 12, 15),
  updatedAt: DateTime.utc(2026, 11, 26, 12, 15),
  items: const <QrOrderLine>[
    QrOrderLine(
      id: 'ln-1',
      menuItemId: 'm1',
      itemName: 'หมูสามชั้นสไลซ์',
      category: 'เนื้อสัตว์',
      qty: 3,
    ),
    QrOrderLine(
      id: 'ln-2',
      menuItemId: 'm2',
      itemName: 'กุ้งแม่น้ำสด',
      category: 'ทะเล',
      qty: 2,
      priceExtra: 5900,
    ),
  ],
);

void _expectValidEscPosRaster(List<int> bytes, {required int expectedXLow}) {
  expect(bytes.length, greaterThan(1000));
  // ESC @ (init) + GS v 0 m (raster header)
  expect(bytes.sublist(0, 6), <int>[0x1B, 0x40, 0x1D, 0x76, 0x30, 0x00]);
  expect(bytes[6], expectedXLow);
  expect(bytes[7], 0);
  // ESC d 4 (feed) + GS V 66 0 (partial cut)
  expect(bytes.sublist(bytes.length - 7), <int>[
    0x1B,
    0x64,
    0x04,
    0x1D,
    0x56,
    0x42,
    0x00,
  ]);
}

void main() {
  test('renderTableQrTicketEscPos produces valid ESC/POS raster bytes for 80mm & 58mm', () async {
    final bytes80 = await renderTableQrTicketEscPos(
      shop: _kQrShop,
      tableName: 'A1',
      packageName: 'บุฟเฟต์พรีเมียม 399',
      openedAt: DateTime.utc(2026, 11, 26, 11),
      eatUntil: DateTime.utc(2026, 11, 26, 12, 30),
      qrUrl: 'https://keptoh.app/qr/?t=sample-token-80mm',
      paperWidth: PaperWidth.mm80,
      printLogo: false,
    );
    _expectValidEscPosRaster(bytes80, expectedXLow: 72);

    final bytes58 = await renderTableQrTicketEscPos(
      shop: _kQrShop,
      tableName: 'B2',
      packageName: 'บุฟเฟต์ไม่จำกัดเวลา',
      openedAt: DateTime.utc(2026, 11, 26, 11),
      qrUrl: 'https://keptoh.app/qr/?t=sample-token-58mm',
      paperWidth: PaperWidth.mm58,
      printLogo: false,
    );
    _expectValidEscPosRaster(bytes58, expectedXLow: 48);
  });

  test('renderKitchenTicketEscPos produces valid ESC/POS raster bytes for 80mm & 58mm', () async {
    final bytes80 = await renderKitchenTicketEscPos(
      shop: _kQrShop,
      tableName: 'A1',
      order: _kQrOrder,
      paperWidth: PaperWidth.mm80,
    );
    _expectValidEscPosRaster(bytes80, expectedXLow: 72);

    final bytes58 = await renderKitchenTicketEscPos(
      shop: _kQrShop,
      tableName: 'A1',
      order: _kQrOrder,
      paperWidth: PaperWidth.mm58,
    );
    _expectValidEscPosRaster(bytes58, expectedXLow: 48);
  });
}
