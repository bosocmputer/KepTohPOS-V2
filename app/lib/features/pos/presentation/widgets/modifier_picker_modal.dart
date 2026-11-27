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
  AddonItem addon, {
  List<SelectedModifier>? initialModifiers,
  int initialQty = 1,
  String initialNote = '',
  bool isEditMode = false,
  BusinessType businessType = BusinessType.generalPos,
}) {
  final isMobile = MediaQuery.sizeOf(context).width < 640;
  if (isMobile) {
    return showModalBottomSheet<ModifierPickerResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
        ),
        child: ModifierPickerModal(
          addon: addon,
          isBottomSheet: true,
          initialModifiers: initialModifiers,
          initialQty: initialQty,
          initialNote: initialNote,
          isEditMode: isEditMode,
          businessType: businessType,
          onCancel: () => Navigator.of(sheetCtx).pop(),
          onConfirm: (result) => Navigator.of(sheetCtx).pop(result),
        ),
      ),
    );
  }
  return showDialog<ModifierPickerResult>(
    context: context,
    builder: (dialogCtx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(AppDimensions.space4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ModifierPickerModal(
          addon: addon,
          initialModifiers: initialModifiers,
          initialQty: initialQty,
          initialNote: initialNote,
          isEditMode: isEditMode,
          businessType: businessType,
          onCancel: () => Navigator.of(dialogCtx).pop(),
          onConfirm: (result) => Navigator.of(dialogCtx).pop(result),
        ),
      ),
    ),
  );
}

/// Interactive modifier, quantity, and quick-note picker for a POS item.
class ModifierPickerModal extends StatefulWidget {
  const new({
    required this.addon,
    required this.onConfirm,
    required this.onCancel,
    super.key,
    this.isBottomSheet = false,
    this.initialModifiers,
    this.initialQty = 1,
    this.initialNote = '',
    this.isEditMode = false,
    this.businessType = BusinessType.generalPos,
  });

  final AddonItem addon;
  final ValueChanged<ModifierPickerResult> onConfirm;
  final VoidCallback onCancel;
  final bool isBottomSheet;
  final List<SelectedModifier>? initialModifiers;
  final int initialQty;
  final String initialNote;
  final bool isEditMode;
  final BusinessType businessType;

  @override
  State<ModifierPickerModal> createState() => _ModifierPickerModalState();
}

class _ModifierPickerModalState extends State<ModifierPickerModal> {
  static const List<String> _drinkQuickNotes = <String>[
    'แยกน้ำแข็ง',
    'ไม่รับหลอด',
    'ใส่ถุง',
    'แยกช็อต',
  ];

  static const List<String> _foodQuickNotes = <String>[
    'ไม่ใส่ผัก',
    'ไม่เผ็ด',
    'แยกน้ำจิ้ม',
    'กลับบ้าน',
  ];

  final Map<String, Set<String>> _selectedByGroup = <String, Set<String>>{};
  late int _qty;
  late String _note;
  bool _showValidationError = false;

  @override
  void initState() {
    super.initState();
    _qty = widget.initialQty < 1 ? 1 : widget.initialQty;
    _note = widget.initialNote;
    if (widget.initialModifiers != null) {
      for (final sel in widget.initialModifiers!) {
        _selectedByGroup
            .putIfAbsent(sel.groupId, () => <String>{})
            .add(sel.optionId);
      }
    } else {
      for (final group in widget.addon.modifierGroups) {
        final defId = group.resolveDefaultOptionId();
        if (defId != null) {
          _selectedByGroup[group.id] = <String>{defId};
        }
      }
    }
  }

  List<String> get _quickNotes => widget.businessType == BusinessType.drinkStall
      ? _drinkQuickNotes
      : _foodQuickNotes;

  String get _notePlaceholder => widget.businessType == BusinessType.drinkStall
      ? 'เช่น แยกน้ำแข็ง, ไม่รับหลอด, หวานน้อยมาก'
      : 'เช่น ไม่ใส่ผัก, ไม่เผ็ด, แยกน้ำจิ้ม';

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
      if (_showValidationError &&
          validateModifierSelection(widget.addon, _selectedModifiers).isEmpty) {
        _showValidationError = false;
      }
    });
  }

  void _toggleQuickNote(String tag) {
    setState(() {
      final parts = _note
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      if (parts.contains(tag)) {
        parts.remove(tag);
      } else {
        parts.add(tag);
      }
      final joined = parts.join(', ');
      _note = joined.length <= 120 ? joined : joined.substring(0, 120);
    });
  }

  void _handleConfirm() {
    final selected = _selectedModifiers;
    final missing = validateModifierSelection(widget.addon, selected);
    if (missing.isNotEmpty) {
      setState(() => _showValidationError = true);
      return;
    }
    widget.onConfirm((modifiers: selected, qty: _qty, note: _note.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final selected = _selectedModifiers;
    final missing = validateModifierSelection(widget.addon, selected);
    final missingNames = missing.toSet();
    final activeQuickTags = _note
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final group in widget.addon.modifierGroups) ...[
          _buildGroup(
            context,
            group,
            highlightMissing:
                _showValidationError && missingNames.contains(group.name),
          ),
          const SizedBox(height: AppDimensions.space4),
        ],
        if (_showValidationError && missing.isNotEmpty)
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
        Field(
          label: 'หมายเหตุรายการ (ไม่บังคับ)',
          child: AppTextInput(
            key: const ValueKey('modifier-note-input'),
            value: _note,
            placeholder: _notePlaceholder,
            inputFormatters: [LengthLimitingTextInputFormatter(120)],
            onChanged: (v) => setState(() => _note = v),
          ),
        ),
        const SizedBox(height: AppDimensions.space2),
        Wrap(
          spacing: AppDimensions.space1_5,
          runSpacing: AppDimensions.space1_5,
          children: [
            for (var i = 0; i < _quickNotes.length; i++)
              _QuickNoteChip(
                key: ValueKey('modifier-quick-note-$i'),
                label: _quickNotes[i],
                selected: activeQuickTags.contains(_quickNotes[i]),
                onTap: () => _toggleQuickNote(_quickNotes[i]),
              ),
          ],
        ),
      ],
    );

    final stickyFooter = Container(
      padding: EdgeInsets.fromLTRB(
        widget.isBottomSheet ? AppDimensions.space3 : AppDimensions.space4,
        AppDimensions.space3,
        widget.isBottomSheet ? AppDimensions.space3 : AppDimensions.space4,
        AppDimensions.space4,
      ),
      decoration: BoxDecoration(
        color: t.surface2,
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          Container(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              border: Border.all(color: t.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _StepperIconBtn(
                  key: const ValueKey('modifier-qty-dec'),
                  icon: 'minus',
                  semanticLabel: 'ลดจำนวน',
                  enabled: _qty > 1,
                  onTap: () => setState(() => _qty = _qty > 1 ? _qty - 1 : 1),
                ),
                SizedBox(
                  width: widget.isBottomSheet ? 28 : 36,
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
                _StepperIconBtn(
                  key: const ValueKey('modifier-qty-inc'),
                  icon: 'plus',
                  semanticLabel: 'เพิ่มจำนวน',
                  enabled: true,
                  onTap: () => setState(() => _qty++),
                ),
              ],
            ),
          ),
          SizedBox(
            width: widget.isBottomSheet
                ? AppDimensions.space2
                : AppDimensions.space3,
          ),
          Expanded(
            child: Btn(
              key: const ValueKey('modifier-confirm-btn'),
              kind: BtnKind.primary,
              size: widget.isBottomSheet ? BtnSize.md : BtnSize.lg,
              block: true,
              onPressed: _handleConfirm,
              child: Text(
                '${widget.isEditMode ? 'อัปเดตรายการ' : 'เพิ่มลงตะกร้า'} · '
                '${bahtSmart(_totalPrice)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final maxH =
        MediaQuery.sizeOf(context).height *
        (widget.isBottomSheet ? 0.88 : 0.85);

    return SafeArea(
      top: false,
      bottom: widget.isBottomSheet,
      child: Container(
        key: const ValueKey('modifier-picker-modal'),
        constraints: BoxConstraints(maxHeight: maxH),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: widget.isBottomSheet
              ? const BorderRadius.vertical(
                  top: Radius.circular(AppDimensions.radiusLg),
                )
              : BorderRadius.circular(AppDimensions.radiusLg),
          border: Border.all(color: t.line),
          boxShadow: t.shadows,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.isBottomSheet)
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(top: AppDimensions.space2),
                  decoration: BoxDecoration(
                    color: t.line,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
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
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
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
            stickyFooter,
          ],
        ),
      ),
    );
  }

  Widget _buildGroup(
    BuildContext context,
    ModifierGroup group, {
    required bool highlightMissing,
  }) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final chosenIds = _selectedByGroup[group.id] ?? const <String>{};
    final opts = group.options;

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
                color: highlightMissing ? t.dangerInk : t.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (group.required)
              Pill(
                label: chosenIds.isEmpty ? 'เลือก 1 อย่าง' : 'เลือกแล้ว',
                tone: chosenIds.isEmpty
                    ? (highlightMissing ? PillTone.red : PillTone.orange)
                    : PillTone.green,
              ),
            if (group.multi) const Pill(label: 'เลือกได้หลายอย่าง'),
          ],
        ),
        const SizedBox(height: AppDimensions.space2_5),
        if (!group.multi && opts.length >= 2 && opts.length <= 3)
          Row(
            children: [
              for (var i = 0; i < opts.length; i++) ...[
                if (i > 0) const SizedBox(width: AppDimensions.space2),
                Expanded(
                  child: _buildOptionTile(
                    context,
                    group: group,
                    opt: opts[i],
                    selected: chosenIds.contains(opts[i].id),
                    fullWidth: true,
                  ),
                ),
              ],
            ],
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 420
                  ? (opts.length <= 4 ? 2 : 3)
                  : 2;
              const spacing = AppDimensions.space2;
              final tileW =
                  (constraints.maxWidth - (cols - 1) * spacing) / cols;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final opt in opts)
                    SizedBox(
                      width: tileW,
                      child: _buildOptionTile(
                        context,
                        group: group,
                        opt: opt,
                        selected: chosenIds.contains(opt.id),
                        fullWidth: true,
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _buildOptionTile(
    BuildContext context, {
    required ModifierGroup group,
    required ModifierOption opt,
    required bool selected,
    required bool fullWidth,
  }) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final deltaText = opt.priceDelta != 0
        ? '${opt.priceDelta > 0 ? '+' : ''}${bahtSmart(opt.priceDelta)}'
        : '';

    return Material(
      key: ValueKey('modifier-opt-${group.id}-${opt.id}'),
      color: selected ? t.primarySoft : t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(
          color: selected ? t.primary : t.line,
          width: selected ? AppDimensions.borderBold : AppDimensions.borderThin,
        ),
      ),
      child: InkWell(
        onTap: () => _toggleOption(group, opt),
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space3,
              vertical: AppDimensions.space2,
            ),
            child: Row(
              mainAxisAlignment: fullWidth
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
              children: [
                if (selected) ...[
                  AppIcon(
                    'check',
                    size: AppDimensions.iconSm,
                    color: t.primaryInk,
                  ),
                  const SizedBox(width: AppDimensions.space1_5),
                ],
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        opt.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: tt.bodyMedium?.copyWith(
                          color: selected ? t.primaryInk : t.ink,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      if (deltaText.isNotEmpty)
                        Text(
                          deltaText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.labelSmall?.copyWith(
                            color: selected ? t.primaryInk : t.muted,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StepperIconBtn extends StatelessWidget {
  const new({
    required this.icon,
    required this.semanticLabel,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String icon;
  final String semanticLabel;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: SizedBox(
          width: 46,
          height: 46,
          child: Center(
            child: AppIcon(
              icon,
              size: AppDimensions.iconSm,
              color: enabled ? t.ink : t.muted.withValues(alpha: 0.4),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickNoteChip extends StatelessWidget {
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
      color: selected ? t.primarySoft : t.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(color: selected ? t.primary : t.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 34),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space2_5,
              vertical: AppDimensions.space1,
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: tt.labelSmall?.copyWith(
                  color: selected ? t.primaryInk : t.muted,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
