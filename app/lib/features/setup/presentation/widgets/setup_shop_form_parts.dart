import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/thai_tax.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:flutter/material.dart';

/// Owner-only VAT-registered switch; guards mirror the server rule (13-digit
/// tax id to turn on; VAT mode must be 'none' to turn off).
class SetupVatRegisteredSwitch extends StatefulWidget {
  const new({required this.shop, required this.onChanged, super.key});

  final ShopConfig shop;
  final ValueChanged<ShopConfig> onChanged;

  @override
  State<SetupVatRegisteredSwitch> createState() => _State();
}

class _State extends State<SetupVatRegisteredSwitch> {
  String _error = '';

  void _toggle(bool on) {
    final taxOk = isValidTaxId(widget.shop.taxId);
    final String err;
    if (on && !taxOk) {
      err = 'กรอกเลขประจำตัวผู้เสียภาษี 13 หลักก่อน';
    } else if (!on && widget.shop.vatMode != 'none') {
      err = "ตั้งโหมด VAT ของร้านเป็น 'ไม่มี VAT' ก่อน";
    } else {
      err = '';
    }
    setState(() => _error = err);
    if (err.isEmpty) widget.onChanged(widget.shop.copyWith(vatRegistered: on));
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSwitch(
          key: const ValueKey('setup-vat-registered-switch'),
          value: widget.shop.vatRegistered,
          label: 'จดทะเบียนภาษีมูลค่าเพิ่ม (VAT) แล้ว',
          subtitle:
              'เปิดเมื่อร้านได้ ภ.พ.20 แล้วเท่านั้น '
              '— ใบกำกับภาษีจะออกได้หลังเปิด',
          onChanged: _toggle,
        ),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppDimensions.space1),
            child: Text(
              _error,
              key: const ValueKey('setup-vat-registered-error'),
              style: tt.labelSmall?.copyWith(color: context.tokens.danger),
            ),
          ),
        const SizedBox(height: AppDimensions.space3),
      ],
    );
  }
}

/// Sample bill for the live receipt preview next to the shop form.
BillRecord buildShopPreviewBill(ShopConfig shop) {
  AddonLineInput ad(String id, String n, String cat, int p, int q) =>
      AddonLineInput(
        addon: AddonItem(
          id: id,
          name: n,
          category: cat,
          price: p,
          cost: 0,
          stock: 10,
        ),
        qty: q,
      );

  final isDrink = shop.businessType == BusinessType.drinkStall;
  final isGeneral = shop.businessType == BusinessType.generalPos;
  if (isDrink || isGeneral) {
    final items = isDrink
        ? [
            ad('ad1', 'ชาไทยเย็น (หวานน้อย)', 'เครื่องดื่ม', 4500, 2),
            ad('ad2', 'อเมริกาโน่เย็น', 'เครื่องดื่ม', 5500, 1),
          ]
        : [
            ad('ad1', 'ข้าวกะเพราหมูสับไข่ดาว', 'อาหาร', 6500, 2),
            ad('ad2', 'น้ำเปล่า', 'เครื่องดื่ม', 1500, 2),
          ];
    final order = calcOrder(shop, null, 0, 0, 0, items);
    final received = order.total <= 20000
        ? 20000
        : ((order.total / 10000).ceil() * 10000);
    return BillRecord(
      id: 'pv',
      no: 'B261105-001',
      date: '2026-11-05',
      at: '2026-11-05T18:30:00',
      tableId: '-',
      tableName: 'ขายหน้าร้าน',
      staffId: 'st1',
      staffName: 'น้องมุก',
      packageId: '',
      lines: order.lines,
      subtotal: order.subtotal,
      service: order.service,
      vat: order.vat,
      rounding: order.rounding,
      total: order.total,
      heads: order.heads,
      methodId: 'pm1',
      methodName: 'เงินสด',
      methodType: 'cash',
      received: received,
      change: received - order.total,
      vatMode: shop.vatMode,
      vatRate: shop.vatRate,
    );
  }

  const pkg = PackageItem(
    id: 'pk1',
    name: 'บุฟเฟต์หมูกระทะ',
    adultPrice: 19900,
    childPrice: 9900,
  );
  final order = calcOrder(shop, pkg, 3, 1, 0, [
    ad('ad1', 'เบียร์สิงห์ ขวดใหญ่', 'เครื่องดื่ม', 9000, 2),
    ad('ad2', 'น้ำแข็งถัง', 'เครื่องดื่ม', 2000, 1),
  ]);
  final received = order.total <= 100000
      ? 100000
      : ((order.total / 10000).ceil() * 10000);
  return BillRecord(
    id: 'pv',
    no: 'B261105-001',
    date: '2026-11-05',
    at: '2026-11-05T18:30:00',
    tableId: 't1',
    tableName: 'A1',
    staffId: 'st1',
    staffName: 'น้องมุก',
    packageId: 'pk1',
    lines: order.lines,
    subtotal: order.subtotal,
    service: order.service,
    vat: order.vat,
    rounding: order.rounding,
    total: order.total,
    heads: order.heads,
    methodId: 'pm1',
    methodName: 'เงินสด',
    methodType: 'cash',
    received: received,
    change: received - order.total,
    vatMode: shop.vatMode,
    vatRate: shop.vatRate,
  );
}
