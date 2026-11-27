import 'package:app/core/printer/printer_hub_modal.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:flutter/material.dart';

/// Post-sale confirmation card displaying the large queue number, bill summary,
/// receipt/queue-ticket print actions, and "ขายบิลถัดไป" button.
class PosSuccessModal extends StatelessWidget {
  const new({
    required this.shop,
    required this.bill,
    required this.onNextBill,
    super.key,
  });

  final ShopConfig shop;
  final BillRecord bill;
  final VoidCallback onNextBill;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final isCash = bill.methodType == 'cash';
    final profile = ShopModeProfile.fromShop(shop);

    return Modal(
      key: const ValueKey('pos-success-modal'),
      title: 'ชำระเงินสำเร็จ',
      sub: 'เลขที่ ${bill.no} · ${thTime(bill.at)} น.',
      onClose: onNextBill,
      footer: [
        Btn(
          key: const ValueKey('pos-print-receipt-btn'),
          icon: 'printer',
          label: 'พิมพ์ใบเสร็จ',
          onPressed: () => printBillWithHub(context, shop: shop, bill: bill),
        ),
        if (profile.useQueueNumber)
          Btn(
            key: const ValueKey('pos-print-queue-btn'),
            icon: 'receipt',
            label: 'พิมพ์ใบคิวชง',
            onPressed: () =>
                printQueueTicketWithHub(context, shop: shop, bill: bill),
          ),
        Btn(
          key: const ValueKey('pos-next-bill-btn'),
          kind: BtnKind.primary,
          icon: 'check',
          label: 'ขายบิลถัดไป',
          onPressed: onNextBill,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (bill.queueNo != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space4,
                vertical: AppDimensions.space4,
              ),
              decoration: BoxDecoration(
                color: t.primarySoft,
                borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                border: Border.all(
                  color: t.primary,
                  width: AppDimensions.borderBold,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    'หมายเลขคิวออเดอร์',
                    style: tt.labelMedium?.copyWith(
                      color: t.primaryInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: AppDimensions.space1),
                  Text(
                    'คิว #${padInt(bill.queueNo!)}',
                    key: const ValueKey('pos-queue-number'),
                    style: tt.displaySmall?.copyWith(
                      color: t.primaryInk,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppDimensions.space4),
          ],
          Container(
            padding: const EdgeInsets.all(AppDimensions.space3_5),
            decoration: BoxDecoration(
              color: t.surface2,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              border: Border.all(color: t.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _InfoLine(
                  label: 'ยอดสุทธิ (${bill.methodName})',
                  value: bahtSmart(bill.total),
                  bold: true,
                ),
                if (isCash) ...[
                  _InfoLine(
                    label: 'รับเงินมา',
                    value: bahtSmart(bill.received),
                  ),
                  _InfoLine(
                    label: 'เงินทอน',
                    value: bahtSmart(bill.change),
                    bold: true,
                    valueColor: t.successInk,
                  ),
                ],
                if (bill.discount > 0)
                  _InfoLine(
                    label: 'ส่วนลด',
                    value: '-${bahtSmart(bill.discount)}',
                    valueColor: t.danger,
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppDimensions.space3),
          Text(
            'รายการสินค้า (${bill.lines.length})',
            style: tt.labelMedium?.copyWith(
              color: t.muted,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppDimensions.space2),
          for (final l in bill.lines) _SuccessLineTile(line: l),
        ],
      ),
    );
  }
}

class _SuccessLineTile extends StatelessWidget {
  const new({required this.line});

  final OrderLineItem line;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final modSummary = formatModifierSummary(line.modifiers);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${line.qty}x ${line.name}',
                  style: tt.bodyMedium?.copyWith(
                    color: t.ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                bahtSmart(line.qty * line.price),
                style: tt.bodyMedium?.copyWith(
                  color: t.ink,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          if (modSummary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(
                left: AppDimensions.space3,
                top: AppDimensions.spaceHalf,
              ),
              child: Text(
                modSummary,
                style: tt.bodySmall?.copyWith(color: t.muted),
              ),
            ),
          if (line.note.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(
                left: AppDimensions.space3,
                top: AppDimensions.spaceHalf,
              ),
              child: Text(
                'หมายเหตุ: ${line.note.trim()}',
                style: tt.bodySmall?.copyWith(
                  color: t.primaryInk,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const new({
    required this.label,
    required this.value,
    this.bold = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool bold;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space1_5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: tt.bodySmall?.copyWith(
                color: bold ? t.ink : t.muted,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: (bold ? tt.titleMedium : tt.bodyMedium)?.copyWith(
              color: valueColor ?? t.ink,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
