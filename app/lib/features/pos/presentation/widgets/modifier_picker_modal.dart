import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Selection result returned by [showModifierPickerModal].
typedef ModifierPickerResult = ({
  List<SelectedModifier> modifiers,
  int qty,
  String note,
});

/// Opens [ModifierPickerModal] as a bottom sheet on mobile (`< 640px`) or a
/// centered dialog on tablet/desktop.
Future<ModifierPickerResult?> showModifierPickerModal(
  BuildContext context,
  AddonItem addon,
) {
  final isMobile = MediaQuery.sizeOf(context).width < 640;
  if (isMobile) {
    return showModalBottomSheet<ModifierPickerResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => ModifierPickerModal(
        addon: addon,
        isBottomSheet: true,
        onCancel: () => Navigator.of(sheetCtx).pop(),
        onConfirm: (result) => Navigator.of(sheetCtx).pop(result),
      ),
    );
  }
  return showDialog<ModifierPickerResult>(
    context: context,
    builder: (dialogCtx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(AppDimensions.space4),
      child: ModifierPickerModal(
        addon: addon,
        onCancel: () => Navigator.of(dialogCtx).pop(),
        onConfirm: (result) => Navigator.of(dialogCtx).pop(result),
      ),
    ),
  );
}

/// Interactive modifier & quantity picker for a counter POS item.
class ModifierPickerModal extends StatefulWidget {
  const new({
    required this.addon,
    required this.onConfirm,
    required this.onCancel,
    super.key,
    this.isBottomSheet = false,
  });

  final AddonItem addon;
  final ValueChanged<ModifierPickerResult> onConfirm;
  final VoidCallback onCancel;
  final bool isBottomSheet;

  @override
  State<ModifierPickerModal> createState() => _ModifierPickerModalState();
}

class _ModifierPickerModalState extends State<ModifierPickerModal> {
  final Map<String, Set<String>> _selectedByGroup = <String, Set<String>>{};
  int _qty = 1;
  String _note = '';

  List<SelectedModifier> get _selectedModifiers {
    final result = <SelectedModifier>[];
    for (final group in widget.addon.modifierGroups) {
      final chosenIds = _selectedByGroup[group.id] ?? const <String>{};
      for (final opt in group.options) {
        if (chosenIds.contains(opt.id)) {
          result.add(
            SelectedModifier(
              groupId: group.id,
              groupName: group.name,
              optionId: opt.id,
              optionName: opt.name,
              priceDelta: opt.priceDelta,
            ),
          );
        }
      }
    }
    return result;
  }

  int get _unitPrice =>
      widget.addon.price +
      _selectedModifiers.fold<int>(0, (sum, m) => sum + m.priceDelta);

  int get _totalPrice => _unitPrice * _qty;

  void _toggleOption(ModifierGroup group, ModifierOption opt) {
    setState(() {
      final current = _selectedByGroup.putIfAbsent(group.id, () => <String>{});
      if (group.multi) {
        if (!current.remove(opt.id)) {
          current.add(opt.id);
        }
      } else {
        if (current.contains(opt.id) && !group.required) {
          current.clear();
        } else {
          current
            ..clear()
            ..add(opt.id);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final selected = _selectedModifiers;
    final missing = validateModifierSelection(widget.addon, selected);
    final canConfirm = missing.isEmpty;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final group in widget.addon.modifierGroups) ...[
          _buildGroup(context, group),
          const SizedBox(height: AppDimensions.space4),
        ],
        if (missing.isNotEmpty)
          Container(
            key: const ValueKey('modifier-required-warning'),
            padding: const EdgeInsets.all(AppDimensions.space3),
            margin: const EdgeInsets.only(bottom: AppDimensions.space3),
            decoration: BoxDecoration(
              color: t.dangerSoft,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              border: Border.all(color: t.danger),
            ),
            child: Row(
              children: [
                AppIcon('alert', size: AppDimensions.iconSm, color: t.danger),
                const SizedBox(width: AppDimensions.space2),
                Expanded(
                  child: Text(
                    'กรุณาเลือกตัวเลือกที่จำเป็น: ${missing.join(', ')}',
                    style: tt.bodySmall?.copyWith(
                      color: t.dangerInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Row(
          children: [
            Text(
              'จำนวน',
              style: tt.titleSmall?.copyWith(
                color: t.ink,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            Btn(
              key: const ValueKey('modifier-qty-dec'),
              size: BtnSize.sm,
              icon: 'minus',
              disabled: _qty <= 1,
              semanticLabel: 'ลดจำนวน',
              onPressed: () => setState(() => _qty = _qty > 1 ? _qty - 1 : 1),
            ),
            SizedBox(
              width: 44,
              child: Text(
                '$_qty',
                textAlign: TextAlign.center,
                style: tt.titleMedium?.copyWith(
                  color: t.ink,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
            Btn(
              key: const ValueKey('modifier-qty-inc'),
              size: BtnSize.sm,
              icon: 'plus',
              semanticLabel: 'เพิ่มจำนวน',
              onPressed: () => setState(() => _qty++),
            ),
          ],
        ),
        const SizedBox(height: AppDimensions.space3),
        Field(
          label: 'หมายเหตุรายการ (ไม่บังคับ)',
          child: AppTextInput(
            key: const ValueKey('modifier-note-input'),
            value: _note,
            placeholder: 'เช่น ไม่ใส่ผัก, แยกน้ำแข็ง',
            inputFormatters: [LengthLimitingTextInputFormatter(120)],
            onChanged: (v) => _note = v,
          ),
        ),
      ],
    );

    final confirmBtn = Btn(
      key: const ValueKey('modifier-confirm-btn'),
      kind: BtnKind.primary,
      size: BtnSize.lg,
      block: widget.isBottomSheet,
      disabled: !canConfirm,
      onPressed: canConfirm
          ? () => widget.onConfirm((
              modifiers: selected,
              qty: _qty,
              note: _note.trim(),
            ))
          : null,
      child: Text(
        'เพิ่มลงตะกร้า · ${bahtSmart(_totalPrice)}',
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
        ),
      ),
    );

    if (widget.isBottomSheet) {
      final maxH = MediaQuery.sizeOf(context).height * 0.88;
      return SafeArea(
        top: false,
        child: Container(
          key: const ValueKey('modifier-picker-modal'),
          constraints: BoxConstraints(maxHeight: maxH),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppDimensions.radiusLg),
            ),
            border: Border.all(color: t.line),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppDimensions.space4,
                  AppDimensions.space3_5,
                  AppDimensions.space3,
                  AppDimensions.space3,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.addon.name,
                            style: tt.titleLarge?.copyWith(
                              color: t.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'ราคาเริ่มต้น ${bahtSmart(widget.addon.price)}',
                            style: tt.bodySmall?.copyWith(
                              color: t.muted,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Btn(
                      kind: BtnKind.ghost,
                      icon: 'x',
                      semanticLabel: 'ปิด',
                      onPressed: widget.onCancel,
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: t.line),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppDimensions.space4),
                  child: body,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(AppDimensions.space4),
                decoration: BoxDecoration(
                  color: t.surface2,
                  border: Border(top: BorderSide(color: t.line)),
                ),
                child: confirmBtn,
              ),
            ],
          ),
        ),
      );
    }

    return Modal(
      key: const ValueKey('modifier-picker-modal'),
      title: widget.addon.name,
      sub: 'ราคาเริ่มต้น ${bahtSmart(widget.addon.price)}',
      onClose: widget.onCancel,
      footer: [
        Btn(label: 'ยกเลิก', onPressed: widget.onCancel),
        confirmBtn,
      ],
      child: body,
    );
  }

  Widget _buildGroup(BuildContext context, ModifierGroup group) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final chosenIds = _selectedByGroup[group.id] ?? const <String>{};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppDimensions.space2,
          runSpacing: AppDimensions.space1,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              group.name,
              style: tt.titleSmall?.copyWith(
                color: t.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (group.required) const Pill(label: 'จำเป็น', tone: PillTone.red),
            if (group.multi) const Pill(label: 'เลือกได้หลายอย่าง'),
          ],
        ),
        const SizedBox(height: AppDimensions.space2),
        Wrap(
          spacing: AppDimensions.space2,
          runSpacing: AppDimensions.space2,
          children: [
            for (final opt in group.options)
              _buildOptionChip(
                context,
                group: group,
                opt: opt,
                selected: chosenIds.contains(opt.id),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildOptionChip(
    BuildContext context, {
    required ModifierGroup group,
    required ModifierOption opt,
    required bool selected,
  }) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final deltaText = opt.priceDelta != 0
        ? ' (${opt.priceDelta > 0 ? '+' : ''}${bahtSmart(opt.priceDelta)})'
        : '';

    return Material(
      key: ValueKey('modifier-opt-${group.id}-${opt.id}'),
      color: selected ? t.primarySoft : t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(
          color: selected ? t.primary : t.line,
          width: selected
              ? AppDimensions.borderBold
              : AppDimensions.borderThick,
        ),
      ),
      child: InkWell(
        onTap: () => _toggleOption(group, opt),
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space3,
            vertical: AppDimensions.space2_5,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                AppIcon(
                  'check',
                  size: AppDimensions.iconSm,
                  color: t.primaryInk,
                ),
                const SizedBox(width: AppDimensions.space1_5),
              ],
              Text(
                '${opt.name}$deltaText',
                style: tt.bodyMedium?.copyWith(
                  color: selected ? t.primaryInk : t.ink,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
