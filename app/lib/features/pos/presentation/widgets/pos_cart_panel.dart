import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/pos/presentation/cubit/quick_pos_state.dart';
import 'package:flutter/material.dart';

/// Cart panel displaying line items, modifiers, bill discount, totals, and the
/// checkout button for Quick Counter POS (`/pos`).
class PosCartPanel extends StatefulWidget {
  const new({
    required this.state,
    required this.onUpdateQty,
    required this.onRemoveItem,
    required this.onClearCart,
    required this.onDiscountChanged,
    required this.onCheckout,
    super.key,
    this.isBottomSheet = false,
  });

  final QuickPosState state;
  final void Function(int index, int delta) onUpdateQty;
  final void Function(int index) onRemoveItem;
  final VoidCallback onClearCart;
  final ValueChanged<String> onDiscountChanged;
  final VoidCallback onCheckout;
  final bool isBottomSheet;

  @override
  State<PosCartPanel> createState() => _PosCartPanelState();
}

class _PosCartPanelState extends State<PosCartPanel> {
  String _discountInput = '';

  @override
  void initState() {
    super.initState();
    if (widget.state.discount > 0) {
      _discountInput = bahtInputText(widget.state.discount);
    }
  }

  @override
  void didUpdateWidget(covariant PosCartPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state.cart.isEmpty &&
        widget.state.discount == 0 &&
        widget.state.discountError.isEmpty &&
        _discountInput.isNotEmpty) {
      _discountInput = '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final state = widget.state;
    final calc = state.calc;
    final canCheckout =
        state.cart.isNotEmpty && state.hasOpenShift && !state.isSubmitting;

    final listContent = state.cart.isEmpty
        ? const Center(
            child: SingleChildScrollView(
              child: Empty(
                title: 'ยังไม่มีสินค้าในตะกร้า',
                text: 'แตะรายการสินค้าเพื่อเพิ่มลงตะกร้า',
              ),
            ),
          )
        : ListView.separated(
            padding: const EdgeInsets.all(AppDimensions.space3),
            itemCount: state.cart.length,
            separatorBuilder: (_, _) =>
                const SizedBox(height: AppDimensions.space2),
            itemBuilder: (context, index) => _CartLineTile(
              index: index,
              item: state.cart[index],
              onUpdateQty: (delta) => widget.onUpdateQty(index, delta),
              onRemove: () => widget.onRemoveItem(index),
            ),
          );

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        border: widget.isBottomSheet
            ? null
            : Border(left: BorderSide(color: t.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space4,
              vertical: AppDimensions.space3,
            ),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.line)),
            ),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    'ตะกร้าสินค้า',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.titleMedium?.copyWith(
                      color: t.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AppDimensions.space2),
                Pill(
                  label: '${state.itemCount} รายการ',
                  tone: state.itemCount > 0
                      ? PillTone.orange
                      : PillTone.neutral,
                ),
                const Spacer(),
                if (state.cart.isNotEmpty)
                  Btn(
                    key: const ValueKey('pos-clear-cart-btn'),
                    kind: BtnKind.ghost,
                    icon: 'trash',
                    label: 'ล้าง',
                    onPressed: widget.onClearCart,
                  ),
              ],
            ),
          ),
          Expanded(child: listContent),
          Container(
            padding: const EdgeInsets.all(AppDimensions.space4),
            decoration: BoxDecoration(
              color: t.surface2,
              border: Border(top: BorderSide(color: t.line)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Field(
                  label: 'ส่วนลดท้ายบิล (บาท)',
                  child: AppTextInput(
                    key: const ValueKey('pos-discount-input'),
                    value: _discountInput,
                    placeholder: '0',
                    suffixText: 'บาท',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    onChanged: (v) {
                      setState(() => _discountInput = v);
                      widget.onDiscountChanged(v);
                    },
                  ),
                ),
                if (state.discountError.isNotEmpty) ...[
                  const SizedBox(height: AppDimensions.space1_5),
                  Text(
                    state.discountError,
                    key: const ValueKey('pos-discount-error'),
                    style: tt.labelSmall?.copyWith(
                      color: t.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: AppDimensions.space3),
                _SummaryRow(label: 'ยอดรวม', value: bahtSmart(calc.subtotal)),
                if (calc.discount > 0)
                  _SummaryRow(
                    label: 'ส่วนลด',
                    value: '-${bahtSmart(calc.discount)}',
                    valueColor: t.danger,
                  ),
                if (calc.service > 0)
                  _SummaryRow(
                    label:
                        'ค่าบริการ (${fmtQ(state.posState.shop.servicePct)}%)',
                    value: baht(calc.service, 2),
                  ),
                if (calc.vat > 0)
                  _SummaryRow(
                    label: 'VAT (${fmtQ(state.posState.shop.vatRate)}%)',
                    value: baht(calc.vat, 2),
                  ),
                if (calc.rounding != 0)
                  _SummaryRow(label: 'ปัดเศษ', value: baht(calc.rounding, 2)),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppDimensions.space2,
                  ),
                  child: Divider(height: 1, color: t.line),
                ),
                Row(
                  children: [
                    Text(
                      'ยอดสุทธิ',
                      style: tt.titleMedium?.copyWith(
                        color: t.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      bahtSmart(calc.total),
                      key: const ValueKey('pos-cart-total'),
                      style: tt.headlineMedium?.copyWith(
                        color: t.primaryInk,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppDimensions.space3),
                Btn(
                  key: const ValueKey('pos-checkout-btn'),
                  kind: BtnKind.primary,
                  size: BtnSize.lg,
                  block: true,
                  loading: state.isSubmitting,
                  disabled: !canCheckout,
                  onPressed: canCheckout ? widget.onCheckout : null,
                  child: Text(
                    state.cart.isEmpty
                        ? 'คิดเงิน'
                        : 'คิดเงิน · ${bahtSmart(calc.total)}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CartLineTile extends StatelessWidget {
  const new({
    required this.index,
    required this.item,
    required this.onUpdateQty,
    required this.onRemove,
  });

  final int index;
  final CounterCartItem item;
  final ValueChanged<int> onUpdateQty;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final modSummary = formatModifierSummary(item.modifiers);

    return Container(
      key: ValueKey('pos-cart-item-$index'),
      padding: const EdgeInsets.all(AppDimensions.space3),
      decoration: BoxDecoration(
        color: t.surface2,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.addonName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyMedium?.copyWith(
                        color: t.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (modSummary.isNotEmpty) ...[
                      const SizedBox(height: AppDimensions.spaceHalf),
                      Text(
                        modSummary,
                        style: tt.bodySmall?.copyWith(color: t.muted),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppDimensions.space2),
              Text(
                bahtSmart(item.lineTotal),
                style: tt.titleSmall?.copyWith(
                  color: t.ink,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.space2),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${bahtSmart(item.unitPrice)} / หน่วย',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelSmall?.copyWith(
                    color: t.muted,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: AppDimensions.space2),
              Btn(
                key: ValueKey('cart-qty-dec-$index'),
                icon: 'minus',
                semanticLabel: 'ลดจำนวน',
                onPressed: () => onUpdateQty(-1),
              ),
              SizedBox(
                width: 30,
                child: Text(
                  '${item.qty}',
                  textAlign: TextAlign.center,
                  style: tt.bodyMedium?.copyWith(
                    color: t.ink,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
              Btn(
                key: ValueKey('cart-qty-inc-$index'),
                icon: 'plus',
                semanticLabel: 'เพิ่มจำนวน',
                onPressed: () => onUpdateQty(1),
              ),
              const SizedBox(width: AppDimensions.space1),
              Btn(
                key: ValueKey('cart-remove-$index'),
                kind: BtnKind.ghost,
                icon: 'trash',
                semanticLabel: 'ลบรายการ',
                onPressed: onRemove,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const new({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimensions.space1),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: tt.bodySmall?.copyWith(color: t.muted)),
          ),
          Text(
            value,
            style: tt.bodySmall?.copyWith(
              color: valueColor ?? t.ink,
              fontWeight: FontWeight.w600,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
