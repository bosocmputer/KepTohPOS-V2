/// Buffet QR self-ordering domain models matching
/// `supabase/migrations/20261126000200_buffet_qr_ordering.sql`.
///
/// All monetary fields (`priceExtra`) are stored as integer satang
/// (`100 = 1.00 THB`).
class QrMenuItem {
  const new({
    required this.id,
    required this.name,
    this.category = 'ทั่วไป',
    this.description = '',
    this.priceExtra = 0,
    this.packageIds = const <String>[],
    this.maxPerRound = 5,
    this.available = true,
    this.isSample = false,
    this.sortOrder = 0,
    this.imageUrl = '',
  });

  factory fromJson(Map<String, dynamic> j) {
    final rawPkgIds =
        (j['package_ids'] ?? j['packageIds']) as List<dynamic>? ??
        const <dynamic>[];
    final rawMax =
        ((j['max_per_round'] ?? j['maxPerRound']) as num?)?.toInt() ?? 5;
    return QrMenuItem(
      id: (j['id'] as String?) ?? '',
      category: (j['category'] as String?) ?? 'ทั่วไป',
      name: (j['name'] as String?) ?? '',
      description: (j['description'] as String?) ?? '',
      priceExtra: ((j['price_extra'] ?? j['priceExtra']) as num?)?.toInt() ?? 0,
      packageIds: List<String>.unmodifiable(rawPkgIds.map((e) => e.toString())),
      maxPerRound: rawMax.clamp(1, 50),
      available: (j['available'] as bool?) ?? true,
      isSample: ((j['is_sample'] ?? j['isSample']) as bool?) ?? false,
      sortOrder: ((j['sort_order'] ?? j['sortOrder']) as num?)?.toInt() ?? 0,
      imageUrl: ((j['image_url'] ?? j['imageUrl']) as String?) ?? '',
    );
  }

  final String id;
  final String category;
  final String name;
  final String description;

  /// Extra surcharge in satang (`0` = included in buffet package).
  final int priceExtra;

  /// Allowed buffet package IDs; empty means available in all packages.
  final List<String> packageIds;

  /// Max quantity per round (`1..50`).
  final int maxPerRound;
  final bool available;
  final bool isSample;
  final int sortOrder;
  final String imageUrl;

  QrMenuItem copyWith({
    String? id,
    String? category,
    String? name,
    String? description,
    int? priceExtra,
    List<String>? packageIds,
    int? maxPerRound,
    bool? available,
    bool? isSample,
    int? sortOrder,
    String? imageUrl,
  }) => QrMenuItem(
    id: id ?? this.id,
    category: category ?? this.category,
    name: name ?? this.name,
    description: description ?? this.description,
    priceExtra: priceExtra ?? this.priceExtra,
    packageIds: packageIds ?? List<String>.from(this.packageIds),
    maxPerRound: (maxPerRound ?? this.maxPerRound).clamp(1, 50),
    available: available ?? this.available,
    isSample: isSample ?? this.isSample,
    sortOrder: sortOrder ?? this.sortOrder,
    imageUrl: imageUrl ?? this.imageUrl,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'category': category,
    'name': name,
    'description': description,
    'priceExtra': priceExtra,
    'packageIds': packageIds,
    'maxPerRound': maxPerRound,
    'available': available,
    'isSample': isSample,
    'sortOrder': sortOrder,
    'imageUrl': imageUrl,
  };
}

/// Single ordered line inside a [QrOrderRecord].
class QrOrderLine {
  const new({
    required this.id,
    required this.itemName,
    required this.qty,
    this.menuItemId,
    this.category = '',
    this.priceExtra = 0,
  });

  factory fromJson(Map<String, dynamic> j) => QrOrderLine(
    id: (j['id'] as String?) ?? '',
    menuItemId: (j['menu_item_id'] ?? j['menuItemId']) as String?,
    itemName: ((j['item_name'] ?? j['itemName']) as String?) ?? '',
    category: (j['category'] as String?) ?? '',
    qty: (j['qty'] as num?)?.toInt() ?? 1,
    priceExtra: ((j['price_extra'] ?? j['priceExtra']) as num?)?.toInt() ?? 0,
  );

  final String id;
  final String? menuItemId;
  final String itemName;
  final String category;
  final int qty;

  /// Extra surcharge per unit in satang.
  final int priceExtra;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    if (menuItemId != null) 'menuItemId': menuItemId,
    'itemName': itemName,
    'category': category,
    'qty': qty,
    'priceExtra': priceExtra,
  };
}

/// Kitchen order submitted from a table's guest QR menu.
class QrOrderRecord {
  const new({
    required this.id,
    required this.sessionId,
    required this.tableId,
    required this.tableName,
    required this.orderNo,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.submittedBy = '',
    this.note = '',
    this.items = const <QrOrderLine>[],
    this.settledBillId,
  });

  factory fromJson(Map<String, dynamic> j) {
    final rawItems = (j['items'] as List<dynamic>?) ?? const <dynamic>[];
    final createdRaw = (j['created_at'] ?? j['createdAt']) as String?;
    final updatedRaw = (j['updated_at'] ?? j['updatedAt']) as String?;
    final created = createdRaw != null
        ? DateTime.parse(createdRaw)
        : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final updated = updatedRaw != null ? DateTime.parse(updatedRaw) : created;
    return QrOrderRecord(
      id: (j['id'] as String?) ?? '',
      sessionId: ((j['session_id'] ?? j['sessionId']) as String?) ?? '',
      tableId: ((j['table_id'] ?? j['tableId']) as String?) ?? '',
      tableName: ((j['table_name'] ?? j['tableName']) as String?) ?? '',
      orderNo: ((j['order_no'] ?? j['orderNo']) as num?)?.toInt() ?? 1,
      status: (j['status'] as String?) ?? 'pending',
      submittedBy: ((j['submitted_by'] ?? j['submittedBy']) as String?) ?? '',
      note: (j['note'] as String?) ?? '',
      createdAt: created,
      updatedAt: updated,
      items: List<QrOrderLine>.unmodifiable(
        rawItems.cast<Map<String, dynamic>>().map(QrOrderLine.fromJson),
      ),
      settledBillId: (j['settled_bill_id'] ?? j['settledBillId']) as String?,
    );
  }

  final String id;
  final String sessionId;
  final String tableId;
  final String tableName;
  final int orderNo;

  /// `'pending' | 'preparing' | 'served' | 'cancelled'`
  final String status;
  final String submittedBy;
  final String note;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<QrOrderLine> items;
  final String? settledBillId;

  QrOrderRecord copyWith({
    String? id,
    String? sessionId,
    String? tableId,
    String? tableName,
    int? orderNo,
    String? status,
    String? submittedBy,
    String? note,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<QrOrderLine>? items,
    String? settledBillId,
  }) => QrOrderRecord(
    id: id ?? this.id,
    sessionId: sessionId ?? this.sessionId,
    tableId: tableId ?? this.tableId,
    tableName: tableName ?? this.tableName,
    orderNo: orderNo ?? this.orderNo,
    status: status ?? this.status,
    submittedBy: submittedBy ?? this.submittedBy,
    note: note ?? this.note,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    items: items ?? List<QrOrderLine>.from(this.items),
    settledBillId: settledBillId ?? this.settledBillId,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'sessionId': sessionId,
    'tableId': tableId,
    'tableName': tableName,
    'orderNo': orderNo,
    'status': status,
    'submittedBy': submittedBy,
    'note': note,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'items': items.map((x) => x.toJson()).toList(),
    if (settledBillId != null) 'settledBillId': settledBillId,
  };
}

/// Guest service bell request from a table's QR menu.
class QrServiceRequestRecord {
  const new({
    required this.id,
    required this.sessionId,
    required this.tableId,
    required this.tableName,
    required this.kind,
    required this.status,
    required this.createdAt,
    this.resolvedAt,
  });

  factory fromJson(Map<String, dynamic> j) {
    final createdRaw = (j['created_at'] ?? j['createdAt']) as String?;
    final resolvedRaw = (j['resolved_at'] ?? j['resolvedAt']) as String?;
    return QrServiceRequestRecord(
      id: (j['id'] as String?) ?? '',
      sessionId: ((j['session_id'] ?? j['sessionId']) as String?) ?? '',
      tableId: ((j['table_id'] ?? j['tableId']) as String?) ?? '',
      tableName: ((j['table_name'] ?? j['tableName']) as String?) ?? '',
      kind: (j['kind'] as String?) ?? 'staff',
      status: (j['status'] as String?) ?? 'open',
      createdAt: createdRaw != null
          ? DateTime.parse(createdRaw)
          : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      resolvedAt: resolvedRaw != null ? DateTime.parse(resolvedRaw) : null,
    );
  }

  final String id;
  final String sessionId;
  final String tableId;
  final String tableName;

  /// `'soup' | 'grill' | 'staff' | 'bill'`
  final String kind;

  /// `'open' | 'done'`
  final String status;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  String get kindLabel => switch (kind) {
    'soup' => 'ขอเติมน้ำซุป',
    'grill' => 'ขอเปลี่ยนเตา',
    'staff' => 'เรียกพนักงาน',
    'bill' => 'ขอเช็กบิล',
    _ => 'เรียกพนักงาน',
  };

  QrServiceRequestRecord copyWith({
    String? id,
    String? sessionId,
    String? tableId,
    String? tableName,
    String? kind,
    String? status,
    DateTime? createdAt,
    DateTime? resolvedAt,
  }) => QrServiceRequestRecord(
    id: id ?? this.id,
    sessionId: sessionId ?? this.sessionId,
    tableId: tableId ?? this.tableId,
    tableName: tableName ?? this.tableName,
    kind: kind ?? this.kind,
    status: status ?? this.status,
    createdAt: createdAt ?? this.createdAt,
    resolvedAt: resolvedAt ?? this.resolvedAt,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'sessionId': sessionId,
    'tableId': tableId,
    'tableName': tableName,
    'kind': kind,
    'status': status,
    'createdAt': createdAt.toUtc().toIso8601String(),
    if (resolvedAt != null) 'resolvedAt': resolvedAt!.toUtc().toIso8601String(),
  };
}
