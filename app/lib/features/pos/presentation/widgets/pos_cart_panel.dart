import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/pos/presentation/cubit/quick_pos_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Cart panel displaying line items, modifiers, item notes, bill discount
/// (`฿` or `%`), totals, and checkout button for Quick Counter POS (`/pos`).
class PosCartPanel extends StatefulWidget {
  const new({
    required this.state,
    required this.onUpdateQty,
    required this.onRemoveItem,
    required this.onClearCart,
    required this.onDiscountChanged,
    required this.onCheckout,
    super.key,
    this.onEditItem,
    this.onEditNote,
    this.onDiscountModeChanged,
    this.onDiscountPercentChanged,
    this.onApplyPresetPercent,
    this.isBottomSheet = false,
  });

  final QuickPosState state;
  final void Function(int index, int delta) onUpdateQty;
  final void Function(int index) onRemoveItem;
  final void Function(int index)? onEditItem;
  final void Function(int index, String note)? onEditNote;
  final VoidCallback onClearCart;
  final ValueChanged<String> onDiscountChanged;
  final ValueChanged<DiscountMode>? onDiscountModeChanged;
  final ValueChanged<String>? onDiscountPercentChanged;
  final ValueChanged<int>? onApplyPresetPercent;
  final VoidCallback onCheckout;
  final bool isBottomSheet;

  @override
  State<PosCartPanel> createState() => _PosCartPanelState();
}

class _PosCartPanelState extends State<PosCartPanel> {
  static const List<int> _percentPresets = <int>[5, 10, 15, 20];

  String _discountInput = '';

  @override
  void initState() {
    super.initState();
    if (widget.state.discountMode == DiscountMode.percent &&
        widget.state.discountPercent > 0) {
      _discountInput = fmtQ(widget.state.discountPercent);
    } else if (widget.state.discount > 0) {
      _discountInput = bahtInputText(widget.state.discount);
    }
  }

  @override
  void didUpdateWidget(covariant PosCartPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.state.discountMode != oldWidget.state.discountMode) {
      _discountInput =
          widget.state.discountMode == DiscountMode.percent &&
              widget.state.discountPercent > 0
          ? fmtQ(widget.state.discountPercent)
          : (widget.state.discountMode == DiscountMode.baht &&
                    widget.state.discount > 0
                ? bahtInputText(widget.state.discount)
                : '');
      return;
    }
    if (widget.state.cart.isEmpty &&
        widget.state.discount == 0 &&
        widget.state.discountPercent == 0 &&
        widget.state.discountError.isEmpty &&
        _discountInput.isNotEmpty) {
      _discountInput = '';
    }
  }

  Future<void> _openNoteDialog(
    BuildContext context,
    int index,
    CounterCartItem item,
  ) async {
    final result = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => _CartNoteModal(
        itemName: item.addonName,
        initialNote: item.note,
        onCancel: () => Navigator.of(dialogCtx).pop(),
        onSave: (note) => Navigator.of(dialogCtx).pop(note),
      ),
    );
    if (result != null) {
      widget.onEditNote?.call(index, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final state = widget.state;
    final calc = state.calc;
    final isPercent = state.discountMode == DiscountMode.percent;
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
              onEditItem: widget.onEditItem == null
                  ? null
                  : () => widget.onEditItem!(index),
              onEditNote: widget.onEditNote == null
                  ? null
                  : () => _openNoteDialog(context, index, state.cart[index]),
            ),
          );

    final discountLabel = isPercent && state.discountPercent > 0
        ? 'ส่วนลด (${fmtQ(state.discountPercent)}%)'
        : 'ส่วนลด';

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
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        isPercent ? 'ส่วนลดท้ายบิล (%)' : 'ส่วนลดท้ายบิล (บาท)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodySmall?.copyWith(
                          color: t.muted,
                          fontSize: AppDimensions.fsSm,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppDimensions.space2),
                    _DiscountModeSwitch(
                      mode: state.discountMode,
                      onChanged: (mode) {
                        setState(() => _discountInput = '');
                        widget.onDiscountModeChanged?.call(mode);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: AppDimensions.space1_5),
                AppTextInput(
                  key: const ValueKey('pos-discount-input'),
                  value: _discountInput,
                  placeholder: '0',
                  suffixText: isPercent ? '%' : 'บาท',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  onChanged: (v) {
                    setState(() => _discountInput = v);
                    if (isPercent) {
                      widget.onDiscountPercentChanged?.call(v);
                    } else {
                      widget.onDiscountChanged(v);
                    }
                  },
                ),
                if (isPercent) ...[
                  const SizedBox(height: AppDimensions.space2),
                  Wrap(
                    spacing: AppDimensions.space1_5,
                    runSpacing: AppDimensions.space1_5,
                    children: [
                      for (final pct in _percentPresets)
                        _DiscountPresetChip(
                          key: ValueKey('pos-discount-preset-$pct'),
                          label: '$pct%',
                          selected:
                              state.discountPercent == pct.toDouble() &&
                              state.discountError.isEmpty,
                          onTap: () {
                            setState(() => _discountInput = '$pct');
                            widget.onApplyPresetPercent?.call(pct);
                          },
                        ),
                    ],
                  ),
                ],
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
                ] else if (calc.subtotal > 0 &&
                    calc.discount * 2 >= calc.subtotal) ...[
                  const SizedBox(height: AppDimensions.space1_5),
                  Container(
                    key: const ValueKey('pos-discount-high-warning'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimensions.space2_5,
                      vertical: AppDimensions.space1_5,
                    ),
                    decoration: BoxDecoration(
                      color: t.primarySoft,
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusSm,
                      ),
                      border: Border.all(color: t.primary),
                    ),
                    child: Row(
                      children: [
                        AppIcon(
                          'alert',
                          size: AppDimensions.iconXs,
                          color: t.primaryInk,
                        ),
                        const SizedBox(width: AppDimensions.space1_5),
                        Expanded(
                          child: Text(
                            'ส่วนลดสูง '
                            '(${(calc.discount * 100 / calc.subtotal).round()}%'
                            ') — ตรวจสอบก่อนคิดเงิน',
                            style: tt.labelSmall?.copyWith(
                              color: t.primaryInk,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: AppDimensions.space3),
                _SummaryRow(label: 'ยอดรวม', value: bahtSmart(calc.subtotal)),
                if (calc.discount > 0)
                  _SummaryRow(
                    label: discountLabel,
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

class _DiscountModeSwitch extends StatelessWidget {
  const new({required this.mode, required this.onChanged});

  final DiscountMode mode;
  final ValueChanged<DiscountMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.all(AppDimensions.spaceHalf),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        border: Border.all(color: t.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _DiscountModeBtn(
            key: const ValueKey('pos-discount-mode-baht'),
            label: '฿',
            selected: mode == DiscountMode.baht,
            onTap: () => onChanged(DiscountMode.baht),
          ),
          const SizedBox(width: AppDimensions.spaceHalf),
          _DiscountModeBtn(
            key: const ValueKey('pos-discount-mode-percent'),
            label: '%',
            selected: mode == DiscountMode.percent,
            onTap: () => onChanged(DiscountMode.percent),
          ),
        ],
      ),
    );
  }
}

class _DiscountModeBtn extends StatelessWidget {
  const new({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: selected ? t.primary : Colors.transparent,
      borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: 36,
            minHeight: AppDimensions.btnSmH,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space2_5,
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: tt.bodySmall?.copyWith(
                  color: selected ? t.onPrimary : t.ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DiscountPresetChip extends StatelessWidget {
  const new({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: selected ? t.primarySoft : t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(color: selected ? t.primary : t.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppDimensions.btnSmH),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space2_5,
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: tt.bodySmall?.copyWith(
                  color: selected ? t.primaryInk : t.ink,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ),
        ),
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
    this.onEditItem,
    this.onEditNote,
  });

  final int index;
  final CounterCartItem item;
  final ValueChanged<int> onUpdateQty;
  final VoidCallback onRemove;
  final VoidCallback? onEditItem;
  final VoidCallback? onEditNote;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final modSummary = formatModifierSummary(item.modifiers);
    final trimmedNote = item.note.trim();

    final headerRow = Row(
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
                Text(modSummary, style: tt.bodySmall?.copyWith(color: t.muted)),
              ],
              if (trimmedNote.isNotEmpty) ...[
                const SizedBox(height: AppDimensions.spaceHalf),
                Text(
                  'หมายเหตุ: $trimmedNote',
                  key: ValueKey('cart-note-text-$index'),
                  style: tt.bodySmall?.copyWith(
                    color: t.primaryInk,
                    fontWeight: FontWeight.w600,
                  ),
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
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
        ),
      ],
    );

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
          if (onEditItem != null)
            InkWell(
              key: ValueKey('cart-edit-item-$index'),
              onTap: onEditItem,
              borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
              child: headerRow,
            )
          else
            headerRow,
          if (onEditNote != null) ...[
            const SizedBox(height: AppDimensions.space1_5),
            Material(
              key: ValueKey('cart-note-btn-$index'),
              color: trimmedNote.isNotEmpty ? t.primarySoft : t.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                side: BorderSide(
                  color: trimmedNote.isNotEmpty ? t.primary : t.line,
                ),
              ),
              child: InkWell(
                onTap: onEditNote,
                borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppDimensions.btnSmH,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimensions.space2_5,
                      vertical: AppDimensions.space1,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(
                          'note',
                          size: AppDimensions.iconXs,
                          color: trimmedNote.isNotEmpty
                              ? t.primaryInk
                              : t.muted,
                        ),
                        const SizedBox(width: AppDimensions.space1),
                        Text(
                          trimmedNote.isNotEmpty ? 'แก้โน้ต' : 'เพิ่มโน้ต',
                          style: tt.labelSmall?.copyWith(
                            color: trimmedNote.isNotEmpty
                                ? t.primaryInk
                                : t.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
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

class _CartNoteModal extends StatefulWidget {
  const new({
    required this.itemName,
    required this.initialNote,
    required this.onSave,
    required this.onCancel,
  });

  final String itemName;
  final String initialNote;
  final ValueChanged<String> onSave;
  final VoidCallback onCancel;

  @override
  State<_CartNoteModal> createState() => _CartNoteModalState();
}

class _CartNoteModalState extends State<_CartNoteModal> {
  late String _note = widget.initialNote;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(AppDimensions.space4),
      child: Modal(
        key: const ValueKey('cart-note-modal'),
        title: 'หมายเหตุรายการ',
        sub: widget.itemName,
        onClose: widget.onCancel,
        footerLeading: widget.initialNote.trim().isNotEmpty
            ? Btn(
                key: const ValueKey('cart-note-clear-btn'),
                kind: BtnKind.danger,
                size: BtnSize.sm,
                label: 'ล้างโน้ต',
                onPressed: () => widget.onSave(''),
              )
            : null,
        footer: [
          Btn(
            key: const ValueKey('cart-note-cancel-btn'),
            label: 'ยกเลิก',
            onPressed: widget.onCancel,
          ),
          Btn(
            key: const ValueKey('cart-note-save-btn'),
            kind: BtnKind.primary,
            icon: 'check',
            label: 'บันทึก',
            onPressed: () => widget.onSave(_note.trim()),
          ),
        ],
        child: Field(
          label: 'หมายเหตุ (สูงสุด 120 ตัวอักษร)',
          child: AppTextInput(
            key: const ValueKey('cart-note-input'),
            value: _note,
            placeholder: 'เช่น ไม่ใส่ผัก, แยกน้ำแข็ง',
            inputFormatters: [LengthLimitingTextInputFormatter(120)],
            onChanged: (v) => _note = v,
            onSubmitted: (v) => widget.onSave(v.trim()),
          ),
        ),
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
