import 'package:app/domain/entities.dart';
import 'package:app/domain/order_calc.dart';
import 'package:app/domain/state_models.dart';

/// A single selectable option inside a [ModifierGroup] (e.g., "หวาน 50%",
/// "เพิ่มไข่มุก +10 บาท").
class ModifierOption {
  const new({required this.id, required this.name, this.priceDelta = 0});

  factory fromJson(Map<String, dynamic> json) => ModifierOption(
    id: (json['id'] as String?) ?? '',
    name: (json['name'] as String?) ?? '',
    priceDelta:
        ((json['priceDelta'] ?? json['price_delta']) as num?)?.toInt() ?? 0,
  );

  final String id;
  final String name;

  /// Price adjustment in satang (`100 = 1.00 THB`).
  final int priceDelta;

  ModifierOption copyWith({String? id, String? name, int? priceDelta}) =>
      ModifierOption(
        id: id ?? this.id,
        name: name ?? this.name,
        priceDelta: priceDelta ?? this.priceDelta,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'priceDelta': priceDelta,
  };
}

/// A group of modifier options attached to an [AddonItem] (e.g., sweetness
/// level or toppings).
class ModifierGroup {
  const new({
    required this.id,
    required this.name,
    this.required = false,
    this.multi = false,
    this.defaultOptionId,
    this.options = const <ModifierOption>[],
  });

  factory fromJson(Map<String, dynamic> json) => ModifierGroup(
    id: (json['id'] as String?) ?? '',
    name: (json['name'] as String?) ?? '',
    required: (json['required'] as bool?) ?? false,
    multi: (json['multi'] as bool?) ?? false,
    defaultOptionId:
        (json['defaultOptionId'] ?? json['default_option_id']) as String?,
    options: ((json['options'] as List<dynamic>?) ?? const <dynamic>[])
        .cast<Map<String, dynamic>>()
        .map(ModifierOption.fromJson)
        .toList(),
  );

  final String id;
  final String name;
  final bool required;
  final bool multi;

  /// Optional option ID pre-selected when opening the modifier picker.
  final String? defaultOptionId;

  final List<ModifierOption> options;

  /// Returns [defaultOptionId] if it matches an existing option in [options].
  String? resolveDefaultOptionId() {
    final def = defaultOptionId?.trim();
    if (def == null || def.isEmpty) return null;
    for (final opt in options) {
      if (opt.id == def) return opt.id;
    }
    return null;
  }

  ModifierGroup copyWith({
    String? id,
    String? name,
    bool? required,
    bool? multi,
    String? defaultOptionId,
    bool clearDefaultOptionId = false,
    List<ModifierOption>? options,
  }) => ModifierGroup(
    id: id ?? this.id,
    name: name ?? this.name,
    required: required ?? this.required,
    multi: multi ?? this.multi,
    defaultOptionId: clearDefaultOptionId
        ? null
        : (defaultOptionId ?? this.defaultOptionId),
    options: options ?? this.options,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'required': required,
    'multi': multi,
    if (defaultOptionId != null && defaultOptionId!.trim().isNotEmpty)
      'defaultOptionId': defaultOptionId,
    'options': options.map((o) => o.toJson()).toList(),
  };
}

/// A modifier option chosen for an order line item.
class SelectedModifier {
  const new({
    required this.groupId,
    required this.groupName,
    required this.optionId,
    required this.optionName,
    this.priceDelta = 0,
  });

  factory fromJson(Map<String, dynamic> json) => SelectedModifier(
    groupId: ((json['groupId'] ?? json['group_id']) as String?) ?? '',
    groupName: ((json['groupName'] ?? json['group_name']) as String?) ?? '',
    optionId: ((json['optionId'] ?? json['option_id']) as String?) ?? '',
    optionName: ((json['optionName'] ?? json['option_name']) as String?) ?? '',
    priceDelta:
        ((json['priceDelta'] ?? json['price_delta']) as num?)?.toInt() ?? 0,
  );

  final String groupId;
  final String groupName;
  final String optionId;
  final String optionName;
  final int priceDelta;

  SelectedModifier copyWith({
    String? groupId,
    String? groupName,
    String? optionId,
    String? optionName,
    int? priceDelta,
  }) => SelectedModifier(
    groupId: groupId ?? this.groupId,
    groupName: groupName ?? this.groupName,
    optionId: optionId ?? this.optionId,
    optionName: optionName ?? this.optionName,
    priceDelta: priceDelta ?? this.priceDelta,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'groupId': groupId,
    'groupName': groupName,
    'optionId': optionId,
    'optionName': optionName,
    'priceDelta': priceDelta,
  };
}

/// An item in the quick counter POS cart.
class CounterCartItem {
  const new({
    required this.addonId,
    required this.addonName,
    required this.basePrice,
    required this.qty,
    this.cost = 0,
    this.modifiers = const <SelectedModifier>[],
    this.note = '',
  });

  final String addonId;
  final String addonName;
  final int basePrice;
  final int cost;
  final int qty;
  final List<SelectedModifier> modifiers;
  final String note;

  int get unitPrice =>
      basePrice + modifiers.fold<int>(0, (s, m) => s + m.priceDelta);

  int get lineTotal => unitPrice * qty;

  CounterCartItem copyWith({
    String? addonId,
    String? addonName,
    int? basePrice,
    int? cost,
    int? qty,
    List<SelectedModifier>? modifiers,
    String? note,
  }) => CounterCartItem(
    addonId: addonId ?? this.addonId,
    addonName: addonName ?? this.addonName,
    basePrice: basePrice ?? this.basePrice,
    cost: cost ?? this.cost,
    qty: qty ?? this.qty,
    modifiers: modifiers ?? this.modifiers,
    note: note ?? this.note,
  );

  Map<String, dynamic> toRpcJson() => <String, dynamic>{
    'addon_id': addonId,
    'qty': qty,
    'modifiers': <Map<String, dynamic>>[
      for (final m in modifiers)
        <String, dynamic>{'group_id': m.groupId, 'option_id': m.optionId},
    ],
    if (note.trim().isNotEmpty) 'note': note.trim(),
  };
}

/// Calculated totals and line items for a quick counter POS sale.
class CalculatedCounterOrder {
  const new({
    required this.subtotal,
    required this.discount,
    required this.netSubtotal,
    required this.service,
    required this.vat,
    required this.rounding,
    required this.total,
    required this.lines,
  });

  final int subtotal;
  final int discount;
  final int netSubtotal;
  final int service;
  final int vat;
  final int rounding;
  final int total;
  final List<OrderLineItem> lines;
}

/// Calculates subtotal, discount, service charge, VAT, rounding, and total in
/// satang for a quick counter POS order using the exact same formula as
/// `order_calc.dart`.
CalculatedCounterOrder calculateCounterOrder({
  required ShopConfig shop,
  required List<CounterCartItem> items,
  int discount = 0,
  String? roundingOverride,
}) {
  final lines = <OrderLineItem>[
    for (final item in items)
      if (item.qty > 0)
        OrderLineItem(
          type: 'addon',
          id: item.addonId,
          name: item.addonName,
          qty: item.qty,
          price: item.unitPrice,
          cost: item.cost,
          modifiers: List<SelectedModifier>.unmodifiable(item.modifiers),
          note: item.note.trim(),
        ),
  ];
  final subtotal = lines.fold<int>(0, (sum, l) => sum + l.qty * l.price);
  if (discount < 0 || discount > subtotal) {
    throw ArgumentError.value(
      discount,
      'discount',
      'Discount must be between 0 and subtotal ($subtotal)',
    );
  }
  final netSubtotal = subtotal - discount;
  final amounts = calcBillAmounts(
    shop,
    netSubtotal,
    roundingOverride: roundingOverride,
  );
  return CalculatedCounterOrder(
    subtotal: subtotal,
    discount: discount,
    netSubtotal: netSubtotal,
    service: amounts.service,
    vat: amounts.vat,
    rounding: amounts.rounding,
    total: amounts.total,
    lines: lines,
  );
}

/// Validates that every required [ModifierGroup] on [addon] has at least one
/// matching selection in [selected]. Returns the names of missing required
/// groups (empty when valid).
List<String> validateModifierSelection(
  AddonItem addon,
  List<SelectedModifier> selected,
) {
  final missing = <String>[];
  for (final group in addon.modifierGroups) {
    if (!group.required) continue;
    final hasSelection = selected.any((m) => m.groupId == group.id);
    if (!hasSelection) {
      missing.add(group.name);
    }
  }
  return missing;
}

/// Formats selected modifiers into a single comma-separated summary line
/// (e.g. `'หวานน้อย (50%), ปั่น, ไข่มุก'`), omitting blank option names.
String formatModifierSummary(List<SelectedModifier> modifiers) => modifiers
    .map((m) => m.optionName.trim())
    .where((name) => name.isNotEmpty)
    .join(', ');
