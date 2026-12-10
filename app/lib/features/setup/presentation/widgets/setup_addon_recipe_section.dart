import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:flutter/material.dart';

/// Mutable UI draft row for editing an [AddonRecipeItem] in `/#/setup`.
class RecipeDraftRow {
  const new({
    required this.ingredientId,
    required this.qtyText,
    required this.inputUnit,
    this.modifierOptionId = '',
  });

  final String ingredientId;
  final String modifierOptionId;
  final String qtyText;
  final String inputUnit;

  RecipeDraftRow copyWith({
    String? ingredientId,
    String? modifierOptionId,
    String? qtyText,
    String? inputUnit,
  }) => RecipeDraftRow(
    ingredientId: ingredientId ?? this.ingredientId,
    modifierOptionId: modifierOptionId ?? this.modifierOptionId,
    qtyText: qtyText ?? this.qtyText,
    inputUnit: inputUnit ?? this.inputUnit,
  );
}

/// Returns selectable input units and conversion multipliers to [baseUnit].
List<({String unit, double toBaseFactor})> recipeInputUnitsFor(
  String baseUnit,
) {
  final u = baseUnit.trim();
  if (u == 'กก.') {
    return const <({String unit, double toBaseFactor})>[
      (unit: 'กรัม', toBaseFactor: 0.001),
      (unit: 'ขีด', toBaseFactor: 0.1),
      (unit: 'กก.', toBaseFactor: 1.0),
    ];
  }
  if (u == 'ลิตร') {
    return const <({String unit, double toBaseFactor})>[
      (unit: 'มล.', toBaseFactor: 0.001),
      (unit: 'ลิตร', toBaseFactor: 1.0),
    ];
  }
  return <({String unit, double toBaseFactor})>[
    (unit: u.isEmpty ? 'หน่วย' : u, toBaseFactor: 1.0),
  ];
}

/// Default intuitive input unit for recipe entry
/// (`กรัม` for `กก.`, `มล.` for `ลิตร`).
String defaultRecipeInputUnit(String baseUnit) {
  final u = baseUnit.trim();
  if (u == 'กก.') return 'กรัม';
  if (u == 'ลิตร') return 'มล.';
  return u.isEmpty ? 'หน่วย' : u;
}

/// Multiplier from [inputUnit] to [baseUnit].
double recipeUnitFactor(String inputUnit, String baseUnit) {
  for (final opt in recipeInputUnitsFor(baseUnit)) {
    if (opt.unit == inputUnit) return opt.toBaseFactor;
  }
  return 1;
}

/// Converts [row]'s quantity text in its input unit to base [baseUnit] qty.
double? recipeDraftBaseQty(RecipeDraftRow row, String baseUnit) {
  final raw = double.tryParse(row.qtyText.trim());
  if (raw == null || raw.isNaN || raw.isInfinite) return null;
  final factor = recipeUnitFactor(row.inputUnit, baseUnit);
  return double.parse((raw * factor).toStringAsFixed(4));
}

/// Formats a numeric input quantity cleanly without trailing zeros.
String _fmtDraftNum(double v) {
  final fixed = v.toStringAsFixed(4);
  return fixed.replaceFirst(RegExp(r'\.?0+$'), '');
}

/// Builds a [RecipeDraftRow] from a persisted [AddonRecipeItem].
RecipeDraftRow recipeDraftFromItem(AddonRecipeItem item, IngredientItem? ing) {
  final baseUnit = ing?.unit ?? '';
  if (baseUnit == 'กก.' && item.qty > 0 && item.qty < 1) {
    return RecipeDraftRow(
      ingredientId: item.ingredientId,
      modifierOptionId: item.modifierOptionId,
      qtyText: _fmtDraftNum(item.qty * 1000),
      inputUnit: 'กรัม',
    );
  }
  if (baseUnit == 'ลิตร' && item.qty > 0 && item.qty < 1) {
    return RecipeDraftRow(
      ingredientId: item.ingredientId,
      modifierOptionId: item.modifierOptionId,
      qtyText: _fmtDraftNum(item.qty * 1000),
      inputUnit: 'มล.',
    );
  }
  return RecipeDraftRow(
    ingredientId: item.ingredientId,
    modifierOptionId: item.modifierOptionId,
    qtyText: _fmtDraftNum(item.qty),
    inputUnit: baseUnit.isEmpty ? 'หน่วย' : baseUnit,
  );
}

/// Computes base recipe cost in satang (`modifierOptionId == ''`)
/// for live preview.
int calcDraftBaseRecipeCostSatang(
  List<RecipeDraftRow> drafts,
  Map<String, IngredientItem> ingById, {
  Map<String, double>? unitCostByIngId,
}) {
  var total = 0.0;
  for (final row in drafts) {
    if (row.modifierOptionId.isNotEmpty) continue;
    final ing = ingById[row.ingredientId];
    if (ing == null) continue;
    final baseQty = recipeDraftBaseQty(row, ing.unit);
    if (baseQty == null || baseQty <= 0) continue;
    final unitCost =
        unitCostByIngId?[row.ingredientId] ?? ing.lastCost.toDouble();
    total += baseQty * unitCost;
  }
  return total.round();
}

/// BOM recipe editor section embedded in the Add/Edit Addon modal when
/// `addon.stockMode == 'recipe'`.
class SetupAddonRecipeSection extends StatelessWidget {
  const new({
    required this.addon,
    required this.ingredients,
    required this.drafts,
    required this.onChanged,
    this.unitCostByIngId,
    super.key,
  });

  final AddonItem addon;
  final List<IngredientItem> ingredients;
  final List<RecipeDraftRow> drafts;
  final ValueChanged<List<RecipeDraftRow>> onChanged;
  final Map<String, double>? unitCostByIngId;

  List<({String id, String label})> get _modifierOptions {
    final opts = <({String id, String label})>[
      (id: '', label: 'สูตรหลักของเมนู'),
    ];
    for (final g in addon.modifierGroups) {
      for (final o in g.options) {
        opts.add((id: o.id, label: '${g.name}: ${o.name}'));
      }
    }
    return opts;
  }

  void _addRow() {
    if (ingredients.isEmpty) return;
    final usedBaseIds = drafts
        .where((d) => d.modifierOptionId.isEmpty)
        .map((d) => d.ingredientId)
        .toSet();
    final nextIng =
        ingredients.where((i) => !usedBaseIds.contains(i.id)).firstOrNull ??
        ingredients.first;
    onChanged(<RecipeDraftRow>[
      ...drafts,
      RecipeDraftRow(
        ingredientId: nextIng.id,
        qtyText: '',
        inputUnit: defaultRecipeInputUnit(nextIng.unit),
      ),
    ]);
  }

  void _updateRow(int idx, RecipeDraftRow updated) {
    final next = List<RecipeDraftRow>.from(drafts);
    next[idx] = updated;
    onChanged(next);
  }

  void _removeRow(int idx) {
    final next = List<RecipeDraftRow>.from(drafts)..removeAt(idx);
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final ingById = <String, IngredientItem>{
      for (final i in ingredients) i.id: i,
    };
    final modOpts = _modifierOptions;
    final hasMods = modOpts.length > 1;
    final recipeCostSatang = calcDraftBaseRecipeCostSatang(
      drafts,
      ingById,
      unitCostByIngId: unitCostByIngId,
    );
    final marginSatang = addon.price - recipeCostSatang;
    final marginPct = addon.price > 0
        ? (marginSatang / addon.price * 100).round()
        : 0;
    final isNegativeMargin = recipeCostSatang > addon.price;

    return Container(
      key: const ValueKey('setup-addon-recipe-section'),
      margin: const EdgeInsets.only(bottom: AppDimensions.space3),
      padding: const EdgeInsets.all(AppDimensions.space3_5),
      decoration: BoxDecoration(
        color: t.surface2,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppDimensions.space2,
            runSpacing: AppDimensions.space2,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'สูตรวัตถุดิบ (BOM)',
                    style: tt.titleMedium?.copyWith(
                      color: t.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'เลือกหน่วยที่คุ้นมือ ระบบแปลงเป็นหน่วยฐานอัตโนมัติ',
                    style: tt.labelSmall?.copyWith(color: t.muted),
                  ),
                ],
              ),
              Btn(
                key: const ValueKey('setup-recipe-add-row-btn'),
                kind: BtnKind.primary,
                icon: 'plus',
                label: 'เพิ่มวัตถุดิบ',
                disabled: ingredients.isEmpty,
                onPressed: _addRow,
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.space3),
          if (ingredients.isEmpty)
            Container(
              padding: const EdgeInsets.all(AppDimensions.space3),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                border: Border.all(color: t.line),
              ),
              child: Text(
                'ยังไม่มีวัตถุดิบในร้าน '
                'กรุณาเพิ่มวัตถุดิบในแท็บ "วัตถุดิบ" ก่อน',
                style: tt.bodySmall?.copyWith(color: t.muted),
              ),
            )
          else if (drafts.isEmpty)
            Container(
              padding: const EdgeInsets.all(AppDimensions.space3),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                border: Border.all(color: t.line),
              ),
              child: Text(
                'ยังไม่ได้ผูกสูตรวัตถุดิบ — กด "+ เพิ่มวัตถุดิบ" '
                'เพื่อกำหนดปริมาณต่อ 1 แก้ว/จาน',
                style: tt.bodySmall?.copyWith(color: t.muted),
              ),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < drafts.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppDimensions.space2_5),
                  _RecipeRowCard(
                    index: i,
                    row: drafts[i],
                    ingredients: ingredients,
                    ingById: ingById,
                    modifierOptions: hasMods ? modOpts : null,
                    onUpdate: (u) => _updateRow(i, u),
                    onDelete: () => _removeRow(i),
                  ),
                ],
              ],
            ),
          const SizedBox(height: AppDimensions.space3),
          Container(
            key: const ValueKey('setup-recipe-cost-preview'),
            padding: const EdgeInsets.all(AppDimensions.space3),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
              border: Border.all(color: isNegativeMargin ? t.danger : t.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppDimensions.space3,
                  runSpacing: AppDimensions.space1,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      'ต้นทุนสูตรต่อหน่วย: ${baht(recipeCostSatang, 2)}',
                      style: tt.bodyMedium?.copyWith(
                        color: t.ink,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'กำไรขั้นต้น: ${baht(marginSatang, 2)} ($marginPct%)',
                      style: tt.bodyMedium?.copyWith(
                        color: isNegativeMargin ? t.dangerInk : t.successInk,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                if (isNegativeMargin) ...[
                  const SizedBox(height: AppDimensions.space2),
                  Container(
                    key: const ValueKey('setup-recipe-negative-margin-warning'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimensions.space2_5,
                      vertical: AppDimensions.space2,
                    ),
                    decoration: BoxDecoration(
                      color: t.dangerSoft,
                      borderRadius: BorderRadius.circular(
                        AppDimensions.radiusSm,
                      ),
                      border: Border.all(color: t.danger),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppIcon(
                          'alert',
                          size: AppDimensions.iconSm,
                          color: t.danger,
                        ),
                        const SizedBox(width: AppDimensions.space2),
                        Expanded(
                          child: Text(
                            'ต้นทุนสูตรสูงกว่าราคาขาย — กรุณาตรวจสอบหน่วย '
                            'กก./กรัม หรือ ลิตร/มล.',
                            style: tt.bodySmall?.copyWith(
                              color: t.dangerInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecipeRowCard extends StatelessWidget {
  const new({
    required this.index,
    required this.row,
    required this.ingredients,
    required this.ingById,
    required this.modifierOptions,
    required this.onUpdate,
    required this.onDelete,
  });

  final int index;
  final RecipeDraftRow row;
  final List<IngredientItem> ingredients;
  final Map<String, IngredientItem> ingById;
  final List<({String id, String label})>? modifierOptions;
  final ValueChanged<RecipeDraftRow> onUpdate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final ing = ingById[row.ingredientId] ?? ingredients.first;
    final unitOptions = recipeInputUnitsFor(ing.unit);
    final effectiveUnit = unitOptions.any((u) => u.unit == row.inputUnit)
        ? row.inputUnit
        : unitOptions.first.unit;
    final factor = recipeUnitFactor(effectiveUnit, ing.unit);
    final baseQty = recipeDraftBaseQty(
      row.copyWith(inputUnit: effectiveUnit),
      ing.unit,
    );

    final ingDropdown = Dropdown<String>(
      key: ValueKey('setup-recipe-ing-$index'),
      value: ing.id,
      options: [
        for (final item in ingredients)
          DropdownOption<String>(
            value: item.id,
            label: item.name,
            sub: '${fmtBaht(item.lastCost / 100)}/${item.unit}',
          ),
      ],
      onChanged: (nextId) {
        final nextIng = ingById[nextId];
        onUpdate(
          row.copyWith(
            ingredientId: nextId,
            inputUnit: defaultRecipeInputUnit(nextIng?.unit ?? ''),
          ),
        );
      },
    );

    final modDropdown = modifierOptions == null
        ? null
        : Dropdown<String>(
            key: ValueKey('setup-recipe-opt-$index'),
            value: modifierOptions!.any((m) => m.id == row.modifierOptionId)
                ? row.modifierOptionId
                : '',
            options: [
              for (final m in modifierOptions!)
                DropdownOption<String>(value: m.id, label: m.label),
            ],
            onChanged: (val) => onUpdate(row.copyWith(modifierOptionId: val)),
          );

    final qtyInput = AppTextInput(
      key: ValueKey('setup-recipe-qty-$index'),
      value: row.qtyText,
      placeholder: 'ปริมาณ',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: (v) => onUpdate(row.copyWith(qtyText: v)),
    );

    final unitDropdown = Dropdown<String>(
      key: ValueKey('setup-recipe-unit-$index'),
      value: effectiveUnit,
      options: [
        for (final u in unitOptions)
          DropdownOption<String>(value: u.unit, label: u.unit),
      ],
      onChanged: (u) => onUpdate(row.copyWith(inputUnit: u)),
    );

    final deleteBtn = Btn(
      key: ValueKey('setup-recipe-del-$index'),
      kind: BtnKind.ghost,
      icon: 'trash',
      semanticLabel: 'ลบแถวสูตร',
      onPressed: onDelete,
    );

    return Container(
      padding: const EdgeInsets.all(AppDimensions.space2_5),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
        border: Border.all(color: t.line),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 500;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isNarrow) ...[
                Row(
                  children: [
                    Expanded(child: ingDropdown),
                    const SizedBox(width: AppDimensions.space1_5),
                    deleteBtn,
                  ],
                ),
                if (modDropdown != null) ...[
                  const SizedBox(height: AppDimensions.space2),
                  modDropdown,
                ],
                const SizedBox(height: AppDimensions.space2),
                Row(
                  children: [
                    Expanded(flex: 2, child: qtyInput),
                    const SizedBox(width: AppDimensions.space2),
                    Expanded(flex: 2, child: unitDropdown),
                  ],
                ),
              ] else ...[
                Row(
                  children: [
                    Expanded(flex: 3, child: ingDropdown),
                    if (modDropdown != null) ...[
                      const SizedBox(width: AppDimensions.space2),
                      Expanded(flex: 3, child: modDropdown),
                    ],
                    const SizedBox(width: AppDimensions.space2),
                    Expanded(flex: 2, child: qtyInput),
                    const SizedBox(width: AppDimensions.space2),
                    Expanded(flex: 2, child: unitDropdown),
                    const SizedBox(width: AppDimensions.space1),
                    deleteBtn,
                  ],
                ),
              ],
              if (factor != 1.0 && baseQty != null && baseQty > 0) ...[
                const SizedBox(height: AppDimensions.space1),
                Text(
                  '= ${fmtQ(baseQty)} ${ing.unit}',
                  style: tt.labelSmall?.copyWith(
                    color: t.muted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
