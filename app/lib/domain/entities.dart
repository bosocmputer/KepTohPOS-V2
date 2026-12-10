import 'package:app/domain/modifier_models.dart';

export 'package:app/domain/shop_config.dart';
export 'package:app/domain/store_entities.dart';

/// Buffet package (`packages` in `mock-data.js`).
class PackageItem {
  const new({
    required this.id,
    required this.name,
    required this.adultPrice,
    required this.childPrice,
    this.childRule = '',
    this.freeRule = '',
    this.timeLimit = 0,
    this.active = true,
    this.isSample = false,
  });

  factory fromJson(Map<String, dynamic> json) => PackageItem(
    id: json['id'] as String,
    name: json['name'] as String,
    adultPrice: (json['adultPrice'] as num).toInt(),
    childPrice: (json['childPrice'] as num).toInt(),
    childRule: (json['childRule'] as String?) ?? '',
    freeRule: (json['freeRule'] as String?) ?? '',
    timeLimit: (json['timeLimit'] as num?)?.toInt() ?? 0,
    active: (json['active'] as bool?) ?? true,
    isSample: ((json['isSample'] ?? json['is_sample']) as bool?) ?? false,
  );

  final String id;
  final String name;
  final int adultPrice;
  final int childPrice;
  final String childRule;
  final String freeRule;
  final int timeLimit;
  final bool active;
  final bool isSample;

  PackageItem copy() => copyWith();

  PackageItem copyWith({
    String? id,
    String? name,
    int? adultPrice,
    int? childPrice,
    String? childRule,
    String? freeRule,
    int? timeLimit,
    bool? active,
    bool? isSample,
  }) => PackageItem(
    id: id ?? this.id,
    name: name ?? this.name,
    adultPrice: adultPrice ?? this.adultPrice,
    childPrice: childPrice ?? this.childPrice,
    childRule: childRule ?? this.childRule,
    freeRule: freeRule ?? this.freeRule,
    timeLimit: timeLimit ?? this.timeLimit,
    active: active ?? this.active,
    isSample: isSample ?? this.isSample,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'adultPrice': adultPrice,
    'childPrice': childPrice,
    'childRule': childRule,
    'freeRule': freeRule,
    'timeLimit': timeLimit,
    'active': active,
    if (isSample) 'isSample': true,
  };
}

/// Addon / beverage / counter product item (`addons` in `mock-data.js`).
class AddonItem {
  new({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    required this.cost,
    required this.stock,
    this.stockMode = 'tracked',
    this.active = true,
    this.isSample = false,
    this.modifierGroups = const <ModifierGroup>[],
    this.imageUrl = '',
    this.barcode = '',
  });

  factory fromJson(Map<String, dynamic> json) {
    final rawGroups = json['modifierGroups'] ?? json['modifier_groups'];
    return AddonItem(
      id: json['id'] as String,
      name: json['name'] as String,
      category: (json['category'] as String?) ?? '',
      price: (json['price'] as num).toInt(),
      cost: (json['cost'] as num).toInt(),
      stock: (json['stock'] as num).toInt(),
      stockMode:
          ((json['stockMode'] ?? json['stock_mode']) as String?) ?? 'tracked',
      active: (json['active'] as bool?) ?? true,
      isSample: ((json['isSample'] ?? json['is_sample']) as bool?) ?? false,
      modifierGroups: rawGroups is List<dynamic>
          ? rawGroups
                .cast<Map<String, dynamic>>()
                .map(ModifierGroup.fromJson)
                .toList()
          : const <ModifierGroup>[],
      imageUrl: ((json['imageUrl'] ?? json['image_url']) as String?) ?? '',
      barcode: (json['barcode'] as String?) ?? '',
    );
  }

  final String id;
  final String name;
  final String category;
  final int price;
  final int cost;
  int stock;
  final String stockMode;
  final bool active;
  final bool isSample;
  final List<ModifierGroup> modifierGroups;
  final String imageUrl;
  final String barcode;

  AddonItem copy() =>
      copyWith(modifierGroups: List<ModifierGroup>.from(modifierGroups));

  AddonItem copyWith({
    String? id,
    String? name,
    String? category,
    int? price,
    int? cost,
    int? stock,
    String? stockMode,
    bool? active,
    bool? isSample,
    List<ModifierGroup>? modifierGroups,
    String? imageUrl,
    String? barcode,
  }) => AddonItem(
    id: id ?? this.id,
    name: name ?? this.name,
    category: category ?? this.category,
    price: price ?? this.price,
    cost: cost ?? this.cost,
    stock: stock ?? this.stock,
    stockMode: stockMode ?? this.stockMode,
    active: active ?? this.active,
    isSample: isSample ?? this.isSample,
    modifierGroups: modifierGroups ?? this.modifierGroups,
    imageUrl: imageUrl ?? this.imageUrl,
    barcode: barcode ?? this.barcode,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'category': category,
    'price': price,
    'cost': cost,
    'stock': stock,
    'stockMode': stockMode,
    'active': active,
    if (isSample) 'isSample': true,
    if (modifierGroups.isNotEmpty)
      'modifierGroups': modifierGroups.map((g) => g.toJson()).toList(),
    'imageUrl': imageUrl,
    'barcode': barcode,
  };
}

/// Recipe / Bill-of-Materials line linking an [AddonItem] (and optional
/// modifier option ID) to a base [IngredientItem] quantity.
class AddonRecipeItem {
  const new({
    required this.id,
    required this.addonId,
    required this.ingredientId,
    required this.qty,
    this.modifierOptionId = '',
  });

  factory fromJson(Map<String, dynamic> json) => AddonRecipeItem(
    id: (json['id'] as String?) ?? '',
    addonId: ((json['addonId'] ?? json['addon_id']) as String?) ?? '',
    modifierOptionId:
        ((json['modifierOptionId'] ?? json['modifier_option_id']) as String?) ??
        '',
    ingredientId:
        ((json['ingredientId'] ?? json['ingredient_id']) as String?) ?? '',
    qty: (json['qty'] as num).toDouble(),
  );

  final String id;
  final String addonId;
  final String modifierOptionId;
  final String ingredientId;
  final double qty;

  AddonRecipeItem copyWith({
    String? id,
    String? addonId,
    String? modifierOptionId,
    String? ingredientId,
    double? qty,
  }) => AddonRecipeItem(
    id: id ?? this.id,
    addonId: addonId ?? this.addonId,
    modifierOptionId: modifierOptionId ?? this.modifierOptionId,
    ingredientId: ingredientId ?? this.ingredientId,
    qty: qty ?? this.qty,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'addonId': addonId,
    if (modifierOptionId.isNotEmpty) 'modifierOptionId': modifierOptionId,
    'ingredientId': ingredientId,
    'qty': qty,
  };

  Map<String, dynamic> toRpcJson() => <String, dynamic>{
    'ingredient_id': ingredientId,
    'qty': qty,
    if (modifierOptionId.trim().isNotEmpty)
      'modifier_option_id': modifierOptionId.trim(),
  };
}

/// Computes the recipe cost in satang for [addon] from matching [recipes]
/// (base rows with empty `modifierOptionId` plus rows matching [optionIds]).
/// Returns `null` when no recipe rows match so callers can fall back to
/// `addon.cost`.
int? calcAddonRecipeCostSatang(
  AddonItem addon,
  List<AddonRecipeItem> recipes,
  Map<String, IngredientItem> ingById, {
  Set<String> optionIds = const <String>{},
  Map<String, double>? unitCostByIngId,
}) {
  var matched = false;
  var total = 0.0;
  for (final r in recipes) {
    if (r.addonId != addon.id) continue;
    if (r.modifierOptionId.isNotEmpty &&
        !optionIds.contains(r.modifierOptionId)) {
      continue;
    }
    final ing = ingById[r.ingredientId];
    if (ing == null) continue;
    matched = true;
    final unitCost =
        unitCostByIngId?[r.ingredientId] ?? ing.lastCost.toDouble();
    total += r.qty * unitCost;
  }
  if (!matched) return null;
  return total.round();
}

/// Supplier (`suppliers` in `mock-data.js`).
class SupplierItem {
  const new({
    required this.id,
    required this.name,
    this.phone = '',
    this.note = '',
  });

  factory fromJson(Map<String, dynamic> json) => SupplierItem(
    id: json['id'] as String,
    name: json['name'] as String,
    phone: (json['phone'] as String?) ?? '',
    note: (json['note'] as String?) ?? '',
  );

  final String id;
  final String name;
  final String phone;
  final String note;

  SupplierItem copyWith({
    String? id,
    String? name,
    String? phone,
    String? note,
  }) => SupplierItem(
    id: id ?? this.id,
    name: name ?? this.name,
    phone: phone ?? this.phone,
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'phone': phone,
    'note': note,
  };
}

/// Raw ingredient (`ingredients` in `mock-data.js`).
class IngredientItem {
  const new({
    required this.id,
    required this.name,
    required this.unit,
    required this.lastCost,
    required this.par,
    required this.supplierId,
    required this.category,
    required this.use,
    this.location = 'dry',
    this.countFreq = 'daily',
  });

  factory fromJson(Map<String, dynamic> json) => IngredientItem(
    id: json['id'] as String,
    name: json['name'] as String,
    unit: json['unit'] as String,
    lastCost: (json['lastCost'] as num).toInt(),
    par: (json['par'] as num).toDouble(),
    supplierId: (json['supplierId'] as String?) ?? '',
    category: (json['category'] as String?) ?? '',
    use: (json['use'] as num?)?.toDouble() ?? 0,
    location: (json['location'] as String?) ?? 'dry',
    countFreq: (json['countFreq'] as String?) ?? 'daily',
  );

  final String id;
  final String name;
  final String unit;
  final int lastCost;
  final double par;
  final String supplierId;
  final String category;
  final double use;
  final String location;
  final String countFreq;

  IngredientItem copyWith({
    String? id,
    String? name,
    String? unit,
    int? lastCost,
    double? par,
    String? supplierId,
    String? category,
    double? use,
    String? location,
    String? countFreq,
  }) => IngredientItem(
    id: id ?? this.id,
    name: name ?? this.name,
    unit: unit ?? this.unit,
    lastCost: lastCost ?? this.lastCost,
    par: par ?? this.par,
    supplierId: supplierId ?? this.supplierId,
    category: category ?? this.category,
    use: use ?? this.use,
    location: location ?? this.location,
    countFreq: countFreq ?? this.countFreq,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'unit': unit,
    'lastCost': lastCost,
    'par': par,
    'supplierId': supplierId,
    'category': category,
    'use': use,
    'location': location,
    'countFreq': countFreq,
  };
}
