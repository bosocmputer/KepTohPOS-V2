import 'dart:async';

import 'package:app/core/data/supabase/network_activity.dart';
import 'package:app/core/data/supabase/supabase_pos_base.dart';
import 'package:app/core/data/supabase/supabase_pos_offline.dart';
import 'package:app/core/data/supabase/supabase_row_mappers.dart';
import 'package:app/domain/domain.dart';
import 'package:app/domain/pos_command_exception.dart';

/// Tables, bills and shifts through server RPCs. Each resent id is safe to
/// retry, and the server identifies the staff member from the session token.
/// Offline, the same commands queue and apply locally (see
/// [SupabasePosOffline]).
mixin SupabasePosSaleCommands on SupabasePosBase, SupabasePosOffline
    implements PosRepository {
  Map<String, int> _positive(Map<String, int> addons) => <String, int>{
    for (final e in addons.entries)
      if (e.value > 0) e.key: e.value,
  };

  String _at(DateTime? now) =>
      (now ?? DateTime.now()).toUtc().toIso8601String();

  /// The open session of [tableId], or a new id that the first command opens.
  String _session(String tableId) => sessionByTable[tableId] ??= newId();

  @override
  Future<PosState> setTableNotes(String tableId, String notes) async {
    final session = sessionByTable[tableId];
    if (session == null) return posState;
    return await runCommand('set_table_notes', newId(), <String, dynamic>{
      'p_session_id': session,
      'p_notes': notes,
    }, (s) => s.openTables[tableId]?.notes = notes);
  }

  @override
  Future<PosState> sendOrderRound({
    required DiningTable table,
    required TableTotals cart,
    required StaffMember staff,
    required String timing,
    required String packageId,
    required String notes,
    DateTime? now,
  }) async {
    final id = newId();
    final sid = _session(table.id);
    return await runCommand(
      'send_round',
      id,
      <String, dynamic>{
        'p_round_id': id,
        'p_session_id': sid,
        'p_table_id': table.id,
        'p_package_id': packageId.isEmpty ? null : packageId,
        'p_timing': timing,
        'p_heads_a': cart.a,
        'p_heads_c': cart.c,
        'p_heads_f': cart.f,
        'p_addons': _positive(cart.ad),
        'p_at': _at(now),
        'p_notes': notes,
      },
      (s) => sendRound(
        s,
        table,
        cart,
        staff,
        timing,
        packageId,
        notes,
        sessionId: sid,
        now: now,
      ),
    );
  }

  @override
  Future<PosState> adjustSentItem({
    required String tableId,
    required String kind,
    required String key,
    required int qty,
    required String reason,
    required StaffMember staff,
    DateTime? now,
  }) async {
    final session = sessionByTable[tableId];
    if (session == null) return posState;
    final id = newId();
    return await runCommand('adjust_sent', id, <String, dynamic>{
      'p_adjustment_id': id,
      'p_session_id': session,
      'p_kind': kind,
      'p_key': key,
      'p_qty': qty,
      'p_reason': reason,
      'p_at': _at(now),
    }, (s) => adjustSent(s, tableId, kind, key, qty, reason, staff, now: now));
  }

  @override
  Future<PosState> settleOrder({
    required DiningTable table,
    required TableTotals cart,
    required StaffMember staff,
    required String timing,
    required String packageId,
    required PaymentMethod method,
    required int received,
    required String billId,
    required String notes,
    BankAccountItem? bankAccount,
    String? rounding,
    DateTime? now,
  }) async {
    final useBuffet = ShopModeProfile.fromShop(posState.shop).useBuffetPackages;
    final open = posState.openTables[table.id];
    final effectivePackage = open?.packageId ?? packageId;
    final effectiveTiming = open?.timing ?? timing;
    final pkg = effectivePackage.isEmpty
        ? null
        : posState.packages
              .where((p) => p.id == effectivePackage)
              .firstOrNull;
    if (useBuffet && pkg == null) {
      throw const PosCommandException('ไม่พบแพ็กเกจของโต๊ะนี้');
    }
    final totals = effectiveTiming == 'after' && open != null
        ? mergeTotals(tableTotals(open), cart)
        : cart;
    final qrExtra = open != null
        ? qrExtraLinesForOpenTable(posState, open, tableId: table.id)
        : const <OrderLineItem>[];
    final sid = _session(table.id);
    // This device numbers its own receipts, online or not, so the number a
    // customer sees offline is the one the server keeps.
    final prefix = receiptPrefix;
    final seq = prefix == null ? null : receiptSeq + 1;
    final result = await runCommand(
      'settle_bill',
      billId,
      <String, dynamic>{
        'p_bill_id': billId,
        'p_session_id': sid,
        'p_table_id': table.id,
        'p_package_id': effectivePackage.isEmpty ? null : effectivePackage,
        'p_timing': effectiveTiming,
        'p_heads_a': cart.a,
        'p_heads_c': cart.c,
        'p_heads_f': cart.f,
        'p_addons': _positive(cart.ad),
        'p_method_id': method.id,
        'p_received': received,
        'p_expected_total': orderOf(
          posState,
          pkg,
          totals,
          extraLines: qrExtra,
          roundingOverride: rounding,
        ).total,
        'p_at': _at(now),
        'p_bank_account_id': bankAccount?.id,
        'p_notes': notes,
        'p_seq': seq,
        'p_rounding': ?rounding,
      },
      (s) {
        if (prefix == null) throw const PosOfflineException();
        settle(
          s,
          table,
          cart,
          staff,
          timing: timing,
          pkgId: packageId,
          method: method,
          received: received,
          billId: billId,
          bankAccount: bankAccount,
          notes: notes,
          rounding: rounding,
          sessionId: sid,
          now: now,
        );
        final i = s.sales.indexWhere((b) => b.id == billId);
        s.sales[i] = BillRecord.fromJson(<String, dynamic>{
          ...s.sales[i].toJson(),
          'no': '$prefix-${seq.toString().padLeft(6, '0')}',
          'rdMachineCode': rdMachineCode,
          'isTaxInvoice':
              s.shop.vatRegistered &&
              s.shop.vatMode != 'none' &&
              rdMachineCode != null,
        });
      },
    );
    if (seq != null) receiptSeq = seq;
    return result;
  }

  @override
  Future<BillRecord> sellCounterBill({
    required String billId,
    required List<CounterCartItem> items,
    required String methodId,
    required int received,
    int discount = 0,
    String? bankAccountId,
    String? roundingOverride,
    DateTime? at,
  }) async {
    final activeItems = items.where((i) => i.qty > 0).toList();
    if (activeItems.isEmpty) {
      throw const PosCommandException('กรุณาเลือกสินค้าอย่างน้อย 1 รายการ');
    }
    final rawSubtotal = activeItems.fold<int>(0, (s, i) => s + i.lineTotal);
    if (discount < 0 || discount > rawSubtotal) {
      throw const PosCommandException(
        'ส่วนลดต้องอยู่ระหว่าง 0 ถึงยอดรวมสินค้า',
      );
    }
    final calc = calculateCounterOrder(
      shop: posState.shop,
      items: activeItems,
      discount: discount,
      roundingOverride: roundingOverride,
    );
    final prefix = receiptPrefix;
    final seq = prefix == null ? null : receiptSeq + 1;
    final params = <String, dynamic>{
      'p_bill_id': billId,
      'p_items': activeItems.map((i) => i.toRpcJson()).toList(),
      'p_method_id': methodId,
      'p_received': received,
      'p_discount': discount,
      'p_expected_total': calc.total,
      'p_at': _at(at),
      'p_bank_account_id': bankAccountId,
      'p_seq': seq,
      'p_rounding': ?roundingOverride,
    };

    void applyLocal(PosState s) {
      if (prefix == null) throw const PosOfflineException();
      final created = sellCounterInState(
        s,
        billId: billId,
        items: activeItems,
        methodId: methodId,
        received: received,
        discount: discount,
        bankAccountId: bankAccountId,
        roundingOverride: roundingOverride,
        at: at,
        staff: currentStaff,
      );
      final i = s.sales.indexWhere((b) => b.id == billId);
      s.sales[i] = created.copyWith(
        no: '$prefix-${seq.toString().padLeft(6, '0')}',
        rdMachineCode: rdMachineCode,
        isTaxInvoice:
            s.shop.vatRegistered &&
            s.shop.vatMode != 'none' &&
            rdMachineCode != null,
      );
    }

    final queue = outbox;
    if (queue != null && await queue.pendingCount() > 0) {
      final result = await queueOfflineCommand(
        'sell_counter_bill',
        billId,
        params,
        applyLocal,
      );
      if (seq != null) receiptSeq = seq;
      return result.sales.firstWhere((b) => b.id == billId);
    }

    return await NetworkActivity.instance.hold(() async {
      final Map<String, dynamic> row;
      try {
        row = await staffRpc<Map<String, dynamic>>('sell_counter_bill', params);
      } on PosOfflineException {
        if (queue == null) rethrow;
        final result = await queueOfflineCommand(
          'sell_counter_bill',
          billId,
          params,
          applyLocal,
        );
        if (seq != null) receiptSeq = seq;
        return result.sales.firstWhere((b) => b.id == billId);
      }

      final next = posState.copy();
      final addonById = <String, AddonItem>{
        for (final a in next.addons) a.id: a,
      };
      final ingById = <String, IngredientItem>{
        for (final i in next.ingredients) i.id: i,
      };
      final unitCosts = latestIngredientUnitCostMap(next);
      final rawLines = ((row['lines'] as List<dynamic>?) ?? const <dynamic>[])
          .cast<Row>();
      final mappedLines = rawLines.map((l) {
        final itemId = l['item_id'] as String?;
        final costSource = (l['cost_source'] as String?) ?? 'addon';
        int? localCost;
        if (costsLoaded && itemId != null) {
          final addon = addonById[itemId];
          if (addon != null) {
            if (costSource == 'recipe') {
              final mods = (l['modifiers'] as List<dynamic>? ?? const [])
                  .cast<Row>()
                  .map(
                    (m) => (m['option_id'] ?? m['optionId']) as String? ?? '',
                  )
                  .toSet();
              localCost =
                  calcAddonRecipeCostSatang(
                    addon,
                    next.addonRecipes,
                    ingById,
                    optionIds: mods,
                    unitCostByIngId: unitCosts,
                  ) ??
                  addon.cost;
            } else {
              localCost = addon.cost;
            }
          }
        }
        return lineFromRow(l, localCost);
      }).toList();

      final bill = billFromRow(row, mappedLines);
      final deduct = <String, int>{};
      for (final item in activeItems) {
        deduct[item.addonId] = (deduct[item.addonId] ?? 0) + item.qty;
      }
      takeStock(next, deduct);
      final existingIdx = next.sales.indexWhere((b) => b.id == bill.id);
      if (existingIdx >= 0) {
        next.sales[existingIdx] = bill;
      } else {
        next.sales.add(bill);
      }
      posState = next.freeze();
      if (!controller.isClosed) controller.add(posState);
      if (seq != null) receiptSeq = seq;
      unawaited(reload().catchError((Object _) => posState));
      return bill;
    });
  }

  @override
  Future<bool> voidSale({
    required String billId,
    required StaffMember staff,
    required String reason,
    bool allowCashier = false,
    DateTime? now,
  }) async {
    if (!allowCashier && staff.role == 'cashier') return false;
    var ok = true;
    await runCommand(
      'void_bill',
      newId(),
      <String, dynamic>{
        'p_bill_id': billId,
        'p_reason': reason,
        'p_at': _at(now),
      },
      (s) => ok = voidBill(
        s,
        billId: billId,
        me: staff,
        reason: reason,
        allowCashier: allowCashier,
        now: now,
      ),
    );
    return ok;
  }

  @override
  Future<BillRecord> reissueBill({
    required String billId,
    required String reason,
    String? methodId,
    String? bankAccountId,
  }) async {
    final newBillId = newId();
    await staffRpc<Object?>('reissue_bill', <String, dynamic>{
      'p_shop_id': shopId,
      'p_bill_id': billId,
      'p_new_id': newBillId,
      'p_reason': reason,
      'p_method_id': ?methodId,
      'p_bank_account_id': ?bankAccountId,
    });
    final state = await reload();
    return state.sales.firstWhere((b) => b.id == newBillId);
  }

  @override
  Future<PosState> cancelTable(String tableId) async {
    final session = sessionByTable[tableId];
    if (session == null) return posState;
    return await runCommand(
      'cancel_table',
      newId(),
      <String, dynamic>{'p_session_id': session, 'p_at': _at(null)},
      (s) {
        cancelOpenTable(s, tableId);
        sessionByTable.remove(tableId);
      },
    );
  }

  @override
  Future<PosState> closeTable(String tableId) async {
    final session = sessionByTable[tableId];
    if (session == null) return posState;
    return await runCommand(
      'close_table',
      newId(),
      <String, dynamic>{'p_session_id': session, 'p_at': _at(null)},
      (s) {
        s.openTables.remove(tableId);
        sessionByTable.remove(tableId);
      },
    );
  }

  @override
  Future<PosState> openCashShift({
    required String staffId,
    required int floatAmount,
    DateTime? now,
  }) async {
    if (openShiftOf(posState) != null) return posState;
    final id = newId();
    return await runCommand(
      'open_shift',
      id,
      <String, dynamic>{
        'p_shift_id': id,
        'p_float': floatAmount,
        'p_at': _at(now),
      },
      (s) => openShift(
        s,
        staffId: staffId,
        floatAmount: floatAmount,
        now: now,
        id: id,
      ),
    );
  }

  @override
  Future<PosState> closeCashShift({
    required String staffId,
    required int counted,
    DateTime? now,
  }) async {
    if (posState.openTables.isNotEmpty) {
      throw const PosCommandException(
        'ยังมีโต๊ะเปิดอยู่ กรุณาเช็กบิลและเก็บโต๊ะให้ครบก่อนปิดกะ',
      );
    }
    final shift = openShiftOf(posState);
    if (shift == null) return posState;
    return await runCommand('close_shift', newId(), <String, dynamic>{
      'p_shift_id': shift.id,
      'p_counted': counted,
      'p_at': _at(now),
    }, (s) => closeShift(s, staffId: staffId, counted: counted, now: now));
  }

  @override
  Future<String> issueTableQrToken(
    String sessionId, {
    bool regenerate = false,
  }) async {
    final client = hasOwnerSession ? ownerClient! : deviceClient;
    try {
      final res = await client.rpc<String>(
        'issue_table_qr_token',
        params: <String, dynamic>{
          'p_shop_id': shopId,
          'p_session_id': sessionId,
          'p_regenerate': regenerate,
        },
      );
      return res;
    } on Object catch (e) {
      throw describeError(e);
    }
  }

  @override
  Future<void> updateQrOrderStatus(String orderId, String status) async {
    final client = hasOwnerSession ? ownerClient! : deviceClient;
    try {
      await client.rpc<void>(
        'update_qr_order_status',
        params: <String, dynamic>{
          'p_shop_id': shopId,
          'p_order_id': orderId,
          'p_status': status,
        },
      );
      await reload();
    } on Object catch (e) {
      throw describeError(e);
    }
  }

  @override
  Future<void> resolveQrServiceRequest(String requestId) async {
    final client = hasOwnerSession ? ownerClient! : deviceClient;
    try {
      await client.rpc<void>(
        'resolve_qr_service_request',
        params: <String, dynamic>{
          'p_shop_id': shopId,
          'p_request_id': requestId,
        },
      );
      await reload();
    } on Object catch (e) {
      throw describeError(e);
    }
  }
}
