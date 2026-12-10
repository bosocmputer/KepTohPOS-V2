import 'dart:math' as math;

import 'package:app/domain/models.dart';

/// Returns [percent] of [satang], rounding half up in integer arithmetic so the
/// result is identical to `numeric` rounding in `private.calc_bill_amounts`.
int _percentOf(int satang, double percent) =>
    (satang * (percent * 100).round() + 5000) ~/ 10000;

/// Service charge, VAT, rounding, and final total in satang derived from a
/// net subtotal after discounts.
({int service, int vat, int rounding, int total}) calcBillAmounts(
  ShopConfig shop,
  int netSubtotal, {
  String? roundingOverride,
}) {
  final service = _percentOf(netSubtotal, shop.servicePct);
  final base = netSubtotal + service;
  final vatRate = shop.vatRate > 0 ? shop.vatRate : 0.0;
  var vat = 0;
  var total = base;
  var rounding = 0;
  if (shop.vatMode == 'excluded' && vatRate > 0) {
    vat = _percentOf(base, vatRate);
    total = base + vat;
  }
  final effectiveRounding = roundingOverride ?? shop.rounding;
  final roundsDown = effectiveRounding == 'down' && total % 100 != 0;
  if (roundsDown) {
    rounding = -(total % 100);
    total += rounding;
  }
  // Rounding is a discount: VAT is taken from the rounded total.
  if ((shop.vatMode == 'included' ||
          (roundsDown && shop.vatMode == 'excluded')) &&
      vatRate > 0) {
    final basisPoints = (vatRate * 100).round();
    final divisor = 10000 + basisPoints;
    vat = (2 * total * basisPoints + divisor) ~/ (2 * divisor);
  }
  return (service: service, vat: vat, rounding: rounding, total: total);
}

/// Calculates order lines, subtotal, service charge, VAT, rounding, and total
/// in satang (`calcOrder` in `prototype/index.html`).
CalculatedOrder calcOrder(
  ShopConfig shop,
  PackageItem? pkg,
  int a,
  int c,
  int f,
  List<AddonLineInput> addonLines, {
  List<OrderLineItem> extraLines = const <OrderLineItem>[],
  String? roundingOverride,
}) {
  final lines = <OrderLineItem>[];
  if (pkg != null && a > 0) {
    lines.add(
      OrderLineItem(
        type: 'buffet',
        name: '${pkg.name} · ผู้ใหญ่',
        qty: a,
        price: pkg.adultPrice,
        costSource: 'buffet',
      ),
    );
  }
  if (pkg != null && c > 0) {
    lines.add(
      OrderLineItem(
        type: 'buffet',
        name: '${pkg.name} · เด็ก',
        qty: c,
        price: pkg.childPrice,
        costSource: 'buffet',
      ),
    );
  }
  if (pkg != null && f > 0) {
    lines.add(
      OrderLineItem(
        type: 'buffet',
        name: 'เด็กเล็ก (ทานฟรี)',
        qty: f,
        price: 0,
        costSource: 'buffet',
      ),
    );
  }
  for (final l in addonLines) {
    if (l.qty > 0) {
      lines.add(
        OrderLineItem(
          type: 'addon',
          id: l.addon.id,
          name: l.addon.name,
          qty: l.qty,
          price: l.addon.price,
          cost: l.costOverride ?? l.addon.cost,
          costSource: l.costSource ?? 'addon',
        ),
      );
    }
  }
  for (final l in extraLines) {
    if (l.qty > 0) {
      lines.add(l);
    }
  }
  final subtotal = lines.fold<int>(0, (sum, l) => sum + l.qty * l.price);
  final amounts = calcBillAmounts(
    shop,
    subtotal,
    roundingOverride: roundingOverride,
  );
  return CalculatedOrder(
    lines: lines,
    subtotal: subtotal,
    service: amounts.service,
    vat: amounts.vat,
    rounding: amounts.rounding,
    total: amounts.total,
    heads: HeadsCount(a: a, c: c, f: f),
  );
}

/// Aggregates sent rounds and adjustments on an open table (`tableTotals`).
TableTotals tableTotals(OpenTableState o) {
  var a = 0;
  var c = 0;
  var f = 0;
  final ad = <String, int>{};
  for (final r in o.rounds) {
    a += r.a;
    c += r.c;
    f += r.f;
    for (final entry in r.ad.entries) {
      ad[entry.key] = (ad[entry.key] ?? 0) + entry.value;
    }
  }
  for (final j in o.adjusts) {
    if (j.kind == 'head') {
      switch (j.key) {
        case 'a':
          a += j.qty;
        case 'c':
          c += j.qty;
        case 'f':
          f += j.qty;
      }
    } else {
      ad[j.key] = (ad[j.key] ?? 0) + j.qty;
    }
  }
  a = math.max(0, a);
  c = math.max(0, c);
  f = math.max(0, f);
  for (final k in ad.keys.toList()) {
    ad[k] = math.max(0, ad[k] ?? 0);
  }
  return TableTotals(a: a, c: c, f: f, ad: ad);
}

/// Merges two [TableTotals] instances (`mergeTotals`).
TableTotals mergeTotals(TableTotals x, TableTotals y) {
  final keys = <String>{...x.ad.keys, ...y.ad.keys};
  final mergedAd = <String, int>{
    for (final k in keys) k: (x.ad[k] ?? 0) + (y.ad[k] ?? 0),
  };
  return TableTotals(a: x.a + y.a, c: x.c + y.c, f: x.f + y.f, ad: mergedAd);
}

/// Returns true when [t] has zero heads and zero addons (`totalsEmpty`).
bool totalsEmpty(TableTotals t) =>
    (t.a + t.c + t.f) == 0 && !t.ad.values.any((q) => q > 0);

/// Aggregates unsettled, non-cancelled QR order lines with `priceExtra > 0`
/// for open table [o], matching SQL `settle_bill` grouping and ordering.
List<OrderLineItem> qrExtraLinesForOpenTable(
  PosState s,
  OpenTableState o, {
  String? tableId,
}) {
  var resolvedTableId = tableId;
  if (resolvedTableId == null || resolvedTableId.isEmpty) {
    for (final entry in s.openTables.entries) {
      if (identical(entry.value, o)) {
        resolvedTableId = entry.key;
        break;
      }
    }
  }
  final sid = o.sessionId;
  final hasSession = sid != null && sid.isNotEmpty;
  final grouped =
      <(String, String, int), ({String id, String name, int price, int qty})>{};
  for (final ord in s.qrOrders) {
    if (ord.status == 'cancelled' || ord.settledBillId != null) continue;
    final matches = hasSession
        ? ord.sessionId == sid
        : (resolvedTableId != null && ord.tableId == resolvedTableId);
    if (!matches) continue;
    for (final line in ord.items) {
      if (line.priceExtra <= 0 || line.qty <= 0) continue;
      final key = (line.menuItemId ?? '', line.itemName, line.priceExtra);
      final existing = grouped[key];
      if (existing == null) {
        grouped[key] = (
          id: line.menuItemId ?? line.id,
          name: line.itemName,
          price: line.priceExtra,
          qty: line.qty,
        );
      } else {
        final id =
            line.menuItemId ??
            (line.id.compareTo(existing.id) < 0 ? line.id : existing.id);
        grouped[key] = (
          id: id,
          name: existing.name,
          price: existing.price,
          qty: existing.qty + line.qty,
        );
      }
    }
  }
  final result =
      grouped.values
          .map(
            (g) => OrderLineItem(
              type: 'buffet',
              id: g.id,
              name: g.name,
              qty: g.qty,
              price: g.price,
              costSource: 'buffet',
            ),
          )
          .toList()
        ..sort((a, b) {
          final cmp = a.name.compareTo(b.name);
          return cmp != 0 ? cmp : a.price.compareTo(b.price);
        });
  return result;
}

/// Resolves each ingredient's latest unit cost (satang) from purchase history
/// (`purchases` ordered oldest to newest) falling back to `ing.lastCost`.
Map<String, double> latestIngredientUnitCostMap(PosState s) {
  final result = <String, double>{
    for (final ing in s.ingredients) ing.id: ing.lastCost.toDouble(),
  };
  if (s.purchases.isEmpty) return result;
  final sorted = List<PurchaseRecord>.from(s.purchases)
    ..sort((a, b) {
      final dCmp = a.date.compareTo(b.date);
      if (dCmp != 0) return dCmp;
      final atCmp = a.at.compareTo(b.at);
      if (atCmp != 0) return atCmp;
      return a.id.compareTo(b.id);
    });
  for (final p in sorted) {
    for (final l in p.lines) {
      if (l.qty > 0) {
        result[l.ingId] = l.total / l.qty;
      }
    }
  }
  return result;
}

/// Calculates an order for [t] against state [s] (`orderOf`).
CalculatedOrder orderOf(
  PosState s,
  PackageItem? pkg,
  TableTotals t, {
  List<OrderLineItem> extraLines = const <OrderLineItem>[],
  String? roundingOverride,
}) {
  final ingById = <String, IngredientItem>{
    for (final i in s.ingredients) i.id: i,
  };
  final unitCosts = latestIngredientUnitCostMap(s);
  final recipesByAddon = <String, List<AddonRecipeItem>>{};
  for (final r in s.addonRecipes) {
    (recipesByAddon[r.addonId] ??= <AddonRecipeItem>[]).add(r);
  }
  final addonInputs = s.addons.map((x) {
    final qty = t.ad[x.id] ?? 0;
    if (qty > 0 && x.stockMode == 'recipe') {
      final rc = calcAddonRecipeCostSatang(
        x,
        recipesByAddon[x.id] ?? const <AddonRecipeItem>[],
        ingById,
        unitCostByIngId: unitCosts,
      );
      if (rc != null) {
        return AddonLineInput(
          addon: x,
          qty: qty,
          costOverride: rc,
          costSource: 'recipe',
        );
      }
    }
    return AddonLineInput(addon: x, qty: qty);
  }).toList();
  return calcOrder(
    s.shop,
    pkg,
    t.a,
    t.c,
    t.f,
    addonInputs,
    extraLines: extraLines,
    roundingOverride: roundingOverride,
  );
}

/// Returns the unpaid balance for open table [o] (`tableDue`), including any
/// unsettled QR menu extras (`priceExtra > 0`) in both `before` and `after`
/// pay timing modes.
int tableDue(PosState s, OpenTableState o, {String? tableId}) {
  final qrExtra = qrExtraLinesForOpenTable(s, o, tableId: tableId);
  PackageItem? pkg;
  for (final p in s.packages) {
    if (p.id == o.packageId) {
      pkg = p;
      break;
    }
  }
  if (o.timing != 'after') {
    if (qrExtra.isEmpty) return 0;
    return orderOf(s, pkg, TableTotals(), extraLines: qrExtra).total;
  }
  final t = tableTotals(o);
  if (totalsEmpty(t) && qrExtra.isEmpty) return 0;
  return orderOf(s, pkg, t, extraLines: qrExtra).total;
}

/// Computes elapsed time and remaining/overdue status for [o] (`tableTimer`).
TableTimerStatus tableTimer(PosState s, OpenTableState o, {DateTime? now}) {
  final current = now ?? DateTime.now();
  PackageItem? pkg;
  for (final p in s.packages) {
    if (p.id == o.packageId) {
      pkg = p;
      break;
    }
  }
  final openedMs = DateTime.parse(o.openedAt).millisecondsSinceEpoch;
  final mins = ((current.millisecondsSinceEpoch - openedMs) / 60000).floor();
  final limit = (s.shop.useTimer && pkg != null && pkg.timeLimit > 0)
      ? pkg.timeLimit
      : 0;
  final late = limit > 0 && mins > limit;
  final String text;
  if (limit > 0) {
    text = late ? 'เกินเวลา ${mins - limit} น.' : 'เหลือ ${limit - mins} น.';
  } else {
    text = 'นั่งมา $mins น.';
  }
  return TableTimerStatus(mins: mins, limit: limit, late: late, text: text);
}

/// Returns the local deadline (`openedAt + pkg.timeLimit`) for [o] when
/// `s.shop.useTimer && pkg.timeLimit > 0`, or `null` if unlimited/disabled.
DateTime? eatUntilOf(PosState s, OpenTableState o) {
  if (!s.shop.useTimer) return null;
  final pkg = s.packages.where((p) => p.id == o.packageId).firstOrNull;
  if (pkg == null || pkg.timeLimit <= 0) return null;
  return DateTime.parse(o.openedAt)
      .toLocal()
      .add(Duration(minutes: pkg.timeLimit));
}

/// Computes `(eatUntilIso, timeLimitMin)` for a bill or POS slip on [tableId]
/// so customers added later share the open table's `openedAt` deadline.
(String? eatUntil, int timeLimitMin) billTimerSnapshot(
  PosState s,
  String tableId,
  String packageId,
  String fallbackAt,
) {
  if (!s.shop.useTimer) return (null, 0);
  final pkg = s.packages.where((p) => p.id == packageId).firstOrNull;
  if (pkg == null || pkg.timeLimit <= 0) return (null, 0);
  final baseIso = s.openTables[tableId]?.openedAt ?? fallbackAt;
  final until = DateTime.parse(baseIso)
      .toUtc()
      .add(Duration(minutes: pkg.timeLimit));
  return (until.toIso8601String(), pkg.timeLimit);
}

/// Formats `timeLimitMin` (e.g. `120` -> `'2 ชม.'`, `90` -> `'1 ชม. 30 นาที'`).
String formatTimeLimitLabel(int mins) {
  if (mins <= 0) return 'ไม่จำกัดเวลา';
  final h = mins ~/ 60;
  final m = mins % 60;
  if (h > 0 && m > 0) return '$h ชม. $m นาที';
  if (h > 0) return '$h ชม.';
  return '$m นาที';
}

/// Lists sent lines with positive quantity (`sentLines` in `index.html`).
List<SentLineItem> sentLines(PosState s, PackageItem? pkg, TableTotals t) {
  final result = <SentLineItem>[];
  if (t.a > 0) {
    result.add(
      SentLineItem(
        kind: 'head',
        key: 'a',
        name: 'ผู้ใหญ่',
        qty: t.a,
        price: pkg?.adultPrice ?? 0,
      ),
    );
  }
  if (t.c > 0) {
    result.add(
      SentLineItem(
        kind: 'head',
        key: 'c',
        name: 'เด็ก',
        qty: t.c,
        price: pkg?.childPrice ?? 0,
      ),
    );
  }
  if (t.f > 0) {
    result.add(
      SentLineItem(
        kind: 'head',
        key: 'f',
        name: 'เด็กเล็ก (ทานฟรี)',
        qty: t.f,
        price: 0,
      ),
    );
  }
  for (final x in s.addons) {
    final qty = t.ad[x.id] ?? 0;
    if (qty > 0) {
      result.add(
        SentLineItem(
          kind: 'addon',
          key: x.id,
          name: x.name,
          qty: qty,
          price: x.price,
        ),
      );
    }
  }
  return result;
}
