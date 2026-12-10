import 'dart:math' as math;

import 'package:app/domain/ledger_models.dart';
import 'package:app/domain/models.dart';
import 'package:app/domain/roles.dart';

export 'package:app/domain/ledger_models.dart';

final Expando<({String today, LedgerResult result})> _ledgerMemo =
    Expando<({String today, LedgerResult result})>('computeLedgerMemo');

/// Computes daily cost of goods sold, weighted/latest ingredient valuation,
/// theoretical BOM recipe usage/variance, weekly count estimation, and
/// gross/net profit without double-counting recipe vs. counted ingredient costs.
LedgerResult computeLedger(PosState s, {String? today}) {
  final tk = today ?? businessDayKey(DateTime.now(), s.shop.dayCutoffMinutes);
  if (s.isFrozen) {
    final cached = _ledgerMemo[s];
    if (cached != null && cached.today == tk) {
      return cached.result;
    }
  }

  final sh = s.shop;
  final isBuffet = ShopModeProfile.fromShop(sh).useBuffetPackages;
  final w = sh.childHeadWeight;
  final activeFixedSum = s.fixedCosts
      .where((x) => x.active)
      .fold<double>(0, (acc, x) => acc + x.amount);
  final openDays = math.max(
    1,
    sh.openDaysPerMonth > 0 ? sh.openDaysPerMonth : 30,
  );
  double fixedPerDayFor(DateTime d) {
    if (sh.fixedCostDivisor == 'calendar') {
      final daysInMonth = DateTime(d.year, d.month + 1, 0).day;
      return activeFixedSum / daysInMonth;
    }
    return activeFixedSum / openDays;
  }

  final recipesByAddon = <String, List<AddonRecipeItem>>{};
  for (final r in s.addonRecipes) {
    (recipesByAddon[r.addonId] ??= <AddonRecipeItem>[]).add(r);
  }

  final salesBy = <String, List<BillRecord>>{};
  final purchBy = <String, List<PurchaseRecord>>{};
  final expBy = <String, List<ExpenseRecord>>{};
  for (final b in s.sales) {
    (salesBy[b.date] ??= <BillRecord>[]).add(b);
  }
  for (final p in s.purchases) {
    (purchBy[p.date] ??= <PurchaseRecord>[]).add(p);
  }
  for (final e in s.expenses) {
    (expBy[e.date] ??= <ExpenseRecord>[]).add(e);
  }

  final st = <String, IngredientLedgerState>{};
  for (final ing in s.ingredients) {
    final i0 = s.initialStock[ing.id];
    final c0 = (i0 != null ? i0.cost : ing.lastCost).toDouble();
    st[ing.id] = IngredientLedgerState(
      qty: i0 != null ? i0.qty : 0,
      avg: c0,
      last: c0,
      rate: null,
      sinceUsed: 0,
      sinceHeads: 0,
    );
  }

  final days = <LedgerDaySummary>[];
  final byDate = <String, LedgerDaySummary>{};

  for (
    var d = parseKey(s.startDate);
    dkey(d).compareTo(tk) <= 0;
    d = addDays(d, 1)
  ) {
    final k = dkey(d);
    final fixedPerDay = fixedPerDayFor(d);
    final cnt = s.counts[k];
    final purch = purchBy[k] ?? const <PurchaseRecord>[];

    final rolled = s.rawFrom != null && k.compareTo(s.rawFrom!) < 0;
    final tot = rolled ? s.dailyTotals[k] : null;
    final sales = rolled
        ? const <BillRecord>[]
        : (salesBy[k] ?? const <BillRecord>[]).where((b) => !b.voided).toList();
    var buffetNet = 0.0;
    var addonNet = 0.0;
    var addonCost = 0.0;
    var recipeCost = 0.0;
    var gross = 0.0;
    var net = 0.0;
    var a = 0;
    var c = 0;
    var f = 0;
    final recipeUsedByIng = <String, double>{};

    for (final b in sales) {
      gross += b.total;
      net += b.total - b.vat;
      a += b.heads.a;
      c += b.heads.c;
      f += b.heads.f;
      final k2 = b.subtotal != 0 ? (b.total - b.vat) / b.subtotal : 0.0;
      for (final l in b.lines) {
        final v = l.qty * l.price * k2;
        if (l.type == 'addon') {
          addonNet += v;
          if (l.costSource == 'recipe') {
            recipeCost += l.qty * (l.cost ?? 0);
          } else {
            addonCost += l.qty * (l.cost ?? 0);
          }
          final itemId = l.id;
          final recipes = itemId != null ? recipesByAddon[itemId] : null;
          if (recipes != null && recipes.isNotEmpty) {
            final optIds = l.modifiers.isEmpty
                ? const <String>{}
                : l.modifiers.map((m) => m.optionId).toSet();
            for (final r in recipes) {
              if (r.modifierOptionId.isEmpty ||
                  optIds.contains(r.modifierOptionId)) {
                recipeUsedByIng[r.ingredientId] =
                    (recipeUsedByIng[r.ingredientId] ?? 0) + r.qty * l.qty;
              }
            }
          }
        } else {
          buffetNet += v;
        }
      }
    }

    var billCount = sales.length;
    if (tot != null) {
      billCount = tot.bills;
      gross = tot.gross;
      net = tot.net;
      a = tot.a;
      c = tot.c;
      f = tot.f;
      buffetNet = tot.buffetNet;
      addonNet = tot.addonNet;
      addonCost = tot.addonCost ?? 0;
      recipeCost = tot.recipeCost ?? 0;
    }

    final expenses = (expBy[k] ?? const <ExpenseRecord>[]).fold<double>(
      0,
      (acc, e) => acc + e.amount,
    );
    final closed = s.ingredients.isEmpty
        ? (cnt != null ||
              billCount > 0 ||
              expenses > 0 ||
              (!isBuffet && k.compareTo(tk) < 0))
        : cnt != null;

    final headsW = a + c * w;
    final activity = isBuffet ? headsW : billCount.toDouble();
    final rows = <IngredientDayRow>[];
    var ingCost = 0.0;

    for (final ing in s.ingredients) {
      final cur =
          st[ing.id] ??
          IngredientLedgerState(
            qty: 0,
            avg: ing.lastCost.toDouble(),
            last: ing.lastCost.toDouble(),
            rate: null,
            sinceUsed: 0,
            sinceHeads: 0,
          );
      var pq = 0.0;
      var pv = 0.0;
      for (final p in purch) {
        for (final l in p.lines) {
          if (l.ingId == ing.id) {
            pq += l.qty;
            pv += l.total;
          }
        }
      }
      final avail = cur.qty + pq;
      final avg = avail > 0
          ? (math.max<double>(cur.qty, 0) * cur.avg + pv) / avail
          : (pq != 0 ? pv / pq : cur.avg);
      final last = pq > 0 ? pv / pq : cur.last;
      final unit = sh.costMethod == 'last' ? last : avg;
      final weekly = ing.countFreq == 'weekly';
      final has = cnt != null && cnt.containsKey(ing.id);
      final recipeUsed = recipeUsedByIng[ing.id] ?? 0.0;

      double? closing;
      double? used;
      double? cost;
      var est = false;
      var next = IngredientLedgerState(
        qty: avail,
        avg: avg,
        last: last,
        rate: cur.rate,
        sinceUsed: cur.sinceUsed,
        sinceHeads: cur.sinceHeads + activity,
      );

      if (has) {
        closing = cnt[ing.id];
        used = avail - closing!;
        if (!weekly) {
          used = math.max<double>(0, used);
        }
        final tu = cur.sinceUsed + used;
        final th = cur.sinceHeads + activity;
        next = IngredientLedgerState(
          qty: closing,
          avg: avg,
          last: last,
          rate: th > 0 ? math.max<double>(0, tu) / th : cur.rate,
          sinceUsed: 0,
          sinceHeads: 0,
        );
      } else if (closed && weekly) {
        est = true;
        if (!isBuffet && recipeUsed > 0) {
          used = math.min<double>(math.max<double>(avail, 0), recipeUsed);
        } else {
          used = cur.rate == null
              ? 0
              : math.min<double>(
                  math.max<double>(avail, 0),
                  cur.rate! * activity,
                );
        }
        closing = avail - used;
        next = IngredientLedgerState(
          qty: closing,
          avg: avg,
          last: last,
          rate: cur.rate,
          sinceUsed: cur.sinceUsed + used,
          sinceHeads: cur.sinceHeads + activity,
        );
      }

      if (used != null) {
        cost = used * unit;
        ingCost += cost;
      }
      st[ing.id] = next;

      final theoreticalClosing = avail - recipeUsed;
      final variance = used != null ? used - recipeUsed : null;

      rows.add(
        IngredientDayRow(
          ing: ing,
          opening: cur.qty,
          pq: pq,
          pv: pv,
          avail: avail,
          avg: avg,
          unit: unit,
          closing: closing,
          used: used,
          cost: cost,
          est: est,
          weekly: weekly,
          rate: cur.rate,
          recipeUsed: recipeUsed,
          theoreticalClosing: theoreticalClosing,
          variance: variance,
        ),
      );
    }

    final fixed = billCount > 0 ? fixedPerDay : 0.0;
    final hasEstimatedRecipeProfit =
        s.ingredients.isNotEmpty && !closed && !isBuffet && recipeCost > 0;
    final double? profit;
    if (closed) {
      // Zero double-counting: counted day uses actual ingCost only.
      final fallbackRecipe = s.ingredients.isEmpty ? recipeCost : 0.0;
      profit = net - ingCost - addonCost - fallbackRecipe;
    } else if (hasEstimatedRecipeProfit) {
      profit = net - recipeCost - addonCost;
    } else {
      profit = null;
    }

    final day = LedgerDaySummary(
      date: k,
      closed: closed,
      isToday: k == tk,
      bills: billCount,
      a: a,
      c: c,
      f: f,
      heads: a + c,
      headsW: headsW,
      gross: gross,
      net: net,
      buffetNet: buffetNet,
      addonNet: addonNet,
      addonCost: addonCost,
      recipeCost: recipeCost,
      hasEstimatedRecipeProfit: hasEstimatedRecipeProfit,
      purchases: purch.fold<double>(
        0,
        (acc, p) => acc + p.lines.fold<double>(0, (s2, l) => s2 + l.total),
      ),
      expenses: expenses,
      fixed: fixed,
      ingCost: closed ? ingCost : null,
      profit: profit,
      netProfit: profit != null ? profit - expenses - fixed : null,
      costPerHead: closed && headsW != 0 ? ingCost / headsW : null,
      foodPct: closed && buffetNet != 0 ? ingCost / buffetNet * 100 : null,
      estItems: rows.where((r) => r.est).length,
      rows: rows,
    );
    days.add(day);
    byDate[k] = day;
  }

  final result = LedgerResult(days: days, byDate: byDate, current: st);
  if (s.isFrozen) {
    _ledgerMemo[s] = (today: tk, result: result);
  }
  return result;
}
