import 'dart:math' as math;

import 'package:app/domain/models.dart';
import 'package:app/domain/order_calc.dart';
import 'package:app/domain/pos_repository.dart';
import 'package:app/domain/roles.dart';

export 'package:app/domain/pos_repository.dart';

int _idCounter = 0;

String _genUid(String prefix, DateTime now) {
  _idCounter = (_idCounter + 1) & 0xFFFFF;
  final ts = now.millisecondsSinceEpoch.toRadixString(36);
  final tail = ts.length > 4 ? ts.substring(ts.length - 4) : ts;
  return '$prefix$tail${_idCounter.toRadixString(36).padLeft(4, '0')}';
}

/// Deducts (or restores when negative) addon stock (`takeStock` in JS)
/// only for items whose `stockMode == 'tracked'`.
void takeStock(PosState st, Map<String, int> ad) {
  for (final entry in ad.entries) {
    final qty = entry.value;
    if (qty == 0) continue;
    for (final x in st.addons) {
      if (x.id == entry.key) {
        if (x.stockMode == 'tracked') {
          x.stock = math.max(0, x.stock - qty);
        }
        break;
      }
    }
  }
}

/// Builds a [TableRound] from [cart] (`newRound` in `prototype/index.html`).
TableRound newRound(
  TableTotals cart,
  StaffMember me, {
  DateTime? now,
  String? id,
}) {
  final current = now ?? DateTime.now();
  final filteredAd = <String, int>{
    for (final e in cart.ad.entries)
      if (e.value > 0) e.key: e.value,
  };
  return TableRound(
    id: id ?? _genUid('r', current),
    at: current.toUtc().toIso8601String(),
    staffId: me.id,
    a: cart.a,
    c: cart.c,
    f: cart.f,
    ad: filteredAd,
  );
}

/// Opens a table or adds head counts to an already-open table (`openOrAdd`).
OpenTableState openOrAdd(
  PosState st,
  DiningTable table,
  TableTotals cart,
  String timing,
  String pkgId,
  String? notes, {
  String? sessionId,
  DateTime? now,
}) {
  final current = now ?? DateTime.now();
  final existing = st.openTables[table.id];
  final o =
      existing ??
      (st.openTables[table.id] = OpenTableState(
        openedAt: current.toUtc().toIso8601String(),
        packageId: pkgId,
        sessionId: sessionId,
        timing: timing,
        notes: notes ?? '',
      ));
  o.heads.a += cart.a;
  o.heads.c += cart.c;
  o.heads.f += cart.f;
  return o;
}

/// Sends an order round in eat-before-paying mode (`sendRound`).
void sendRound(
  PosState st,
  DiningTable table,
  TableTotals cart,
  StaffMember me,
  String timing,
  String pkgId,
  String? notes, {
  String? sessionId,
  DateTime? now,
}) {
  final current = now ?? DateTime.now();
  final o = openOrAdd(
    st,
    table,
    cart,
    timing,
    pkgId,
    notes,
    sessionId: sessionId,
    now: current,
  );
  o.rounds.add(newRound(cart, me, now: current));
  takeStock(st, cart.ad);
}

/// Creates and records a settled [BillRecord] (`makeBill` in `index.html`).
BillRecord makeBill(
  PosState s, {
  required String id,
  required String at,
  required String tableId,
  required String staffId,
  required String packageId,
  required CalculatedOrder order,
  required PaymentMethod method,
  required int received,
  String? shiftId,
  BankAccountItem? bankAccount,
}) {
  final date = businessDayKey(
    DateTime.parse(at).toLocal(),
    s.shop.dayCutoffMinutes,
  );
  final nextSeq = (s.seq[date] ?? 0) + 1;
  s.seq[date] = nextSeq;
  final table = s.tables.where((t) => t.id == tableId).firstOrNull;
  final staff = s.staff.where((x) => x.id == staffId).firstOrNull;
  final isCash = method.type == 'cash';
  final acct = method.type == 'transfer'
      ? (bankAccount ?? s.shop.activeBankAccounts.firstOrNull)
      : null;
  final (eatUntil, limitMin) = billTimerSnapshot(s, tableId, packageId, at);
  final shortDate = date.substring(2).replaceAll('-', '');
  final bill = BillRecord(
    id: id,
    no: '$shortDate-${padInt(nextSeq, 3)}',
    date: date,
    at: at,
    tableId: tableId,
    tableName: table != null ? table.name : '-',
    staffId: staffId,
    staffName: staff != null ? staff.name : '-',
    shiftId: shiftId,
    packageId: packageId,
    lines: order.lines,
    subtotal: order.subtotal,
    service: order.service,
    vat: order.vat,
    rounding: order.rounding,
    total: order.total,
    heads: order.heads.copy(),
    methodId: method.id,
    methodName: method.name,
    methodType: method.type,
    received: isCash ? received : order.total,
    change: isCash ? received - order.total : 0,
    vatMode: s.shop.vatMode,
    vatRate: s.shop.vatRate,
    bankAccountId: acct?.id,
    bankAccountInfo: acct?.shortLabel,
    eatUntil: eatUntil,
    timeLimitMin: limitMin,
  );
  s.sales.add(bill);
  return bill;
}

/// Settles an order for both pay-before-eating and eat-before-paying modes.
CalculatedOrder settle(
  PosState st,
  DiningTable table,
  TableTotals cart,
  StaffMember me, {
  required String timing,
  required String pkgId,
  required PaymentMethod method,
  required int received,
  required String billId,
  BankAccountItem? bankAccount,
  String? notes,
  String? rounding,
  String? sessionId,
  DateTime? now,
}) {
  final current = now ?? DateTime.now();
  final o = openOrAdd(
    st,
    table,
    cart,
    timing,
    pkgId,
    notes,
    sessionId: sessionId,
    now: current,
  );
  final pkg = st.packages.where((p) => p.id == o.packageId).firstOrNull;
  final qrExtra = qrExtraLinesForOpenTable(st, o, tableId: table.id);

  final CalculatedOrder order;
  if (o.timing == 'after') {
    if (!totalsEmpty(cart)) {
      o.rounds.add(newRound(cart, me, now: current));
      takeStock(st, cart.ad);
    }
    order = orderOf(
      st,
      pkg,
      tableTotals(o),
      extraLines: qrExtra,
      roundingOverride: rounding,
    );
  } else {
    order = orderOf(
      st,
      pkg,
      cart,
      extraLines: qrExtra,
      roundingOverride: rounding,
    );
    takeStock(st, cart.ad);
  }

  final activeShift = openShiftOf(st);
  makeBill(
    st,
    id: billId,
    at: current.toUtc().toIso8601String(),
    tableId: table.id,
    staffId: me.id,
    shiftId: activeShift?.id,
    packageId: o.packageId,
    order: order,
    method: method,
    received: method.type == 'cash' ? received : order.total,
    bankAccount: bankAccount,
  );
  o.billIds.add(billId);
  if (o.timing == 'after') {
    o.log.addAll(o.adjusts);
    o
      ..rounds = <TableRound>[]
      ..adjusts = <TableAdjustment>[];
  }
  if (qrExtra.isNotEmpty) {
    final sid = o.sessionId;
    final hasSession = sid != null && sid.isNotEmpty;
    for (var i = 0; i < st.qrOrders.length; i++) {
      final ord = st.qrOrders[i];
      if (ord.status == 'cancelled' || ord.settledBillId != null) continue;
      final matches = hasSession
          ? ord.sessionId == sid
          : ord.tableId == table.id;
      if (!matches) continue;
      if (!ord.items.any((l) => l.priceExtra > 0 && l.qty > 0)) continue;
      st.qrOrders[i] = ord.copyWith(settledBillId: billId);
    }
  }
  return order;
}

/// Reduces/removes an already-sent item and restores addon stock (`adjustSent`).
void adjustSent(
  PosState st,
  String tableId,
  String kind,
  String key,
  int qty,
  String reason,
  StaffMember me, {
  DateTime? now,
}) {
  final o = st.openTables[tableId];
  if (o == null) return;
  final t = tableTotals(o);
  final have = kind == 'head' ? t.headOf(key) : (t.ad[key] ?? 0);
  final n = math.min(qty, have);
  if (n <= 0) return;
  final current = now ?? DateTime.now();
  o.adjusts.add(
    TableAdjustment(
      id: _genUid('j', current),
      at: current.toUtc().toIso8601String(),
      by: me.id,
      byName: me.name,
      reason: reason,
      kind: kind,
      key: key,
      qty: -n,
    ),
  );
  if (kind == 'head') {
    o.heads[key] = math.max(0, o.heads[key] - n);
  } else {
    takeStock(st, <String, int>{key: -n});
  }
}

/// Voids a settled [BillRecord] (`me.role != 'cashier'`) and restores addon
/// stock for all addon items recorded on the bill. Returns `true` if voided,
/// or `false` if unauthorized, not found, or already voided.
bool voidBill(
  PosState st, {
  required String billId,
  required StaffMember me,
  String reason = '',
  bool allowCashier = false,
  DateTime? now,
}) {
  if (!allowCashier && me.role == 'cashier') return false;
  final bill = st.sales.where((b) => b.id == billId).firstOrNull;
  if (bill == null || bill.voided) return false;

  final current = now ?? DateTime.now();
  final trimmed = reason.trim();
  bill
    ..voided = true
    ..voidReason = trimmed.isEmpty ? 'ไม่ระบุ' : trimmed
    ..voidBy = me.name
    ..voidAt = current.toUtc().toIso8601String();

  final returnMap = <String, int>{};
  for (final line in bill.lines) {
    if (line.type == 'addon' && line.id != null && line.qty > 0) {
      returnMap[line.id!] = (returnMap[line.id!] ?? 0) - line.qty;
    }
  }
  if (returnMap.isNotEmpty) {
    takeStock(st, returnMap);
  }
  final openTable = st.openTables[bill.tableId];
  if (openTable != null && openTable.billIds.contains(billId)) {
    openTable.billIds.remove(billId);
    openTable.heads.a = math.max(0, openTable.heads.a - bill.heads.a);
    openTable.heads.c = math.max(0, openTable.heads.c - bill.heads.c);
    openTable.heads.f = math.max(0, openTable.heads.f - bill.heads.f);
    final hasOtherActive = openTable.billIds.any(
      (id) => st.sales.any((b) => b.id == id && !b.voided),
    );
    if (!hasOtherActive && openTable.rounds.isEmpty) {
      st.openTables.remove(bill.tableId);
    }
  }
  return true;
}
