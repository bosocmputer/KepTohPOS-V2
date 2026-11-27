import 'package:app/domain/ledger.dart';
import 'package:app/domain/models.dart';
import 'package:app/domain/roles.dart';

/// Immutable computed summary for `/reports` (`ReportsView` in
/// `prototype/index.html:1585-1615`).
class MonthlyReportSummary {
  const new({
    required this.availableMonths,
    required this.selectedMonth,
    required this.showNetProfit,
    required this.days,
    required this.reversedDays,
    required this.closedDays,
    required this.totalBills,
    required this.totalHeads,
    required this.totalBuffetNet,
    required this.totalAddonNet,
    required this.totalNet,
    required this.totalPurchases,
    required this.closedIngCost,
    required this.closedAddonCost,
    required this.closedProfit,
    required this.closedSpend,
    required this.closedNetProfit,
    required this.closedHeadsW,
    required this.closedBuffetNet,
    required this.closedCostPerHead,
    required this.closedFoodPct,
    this.fixedDeducted = 0,
    this.fixedFullMonth = 0,
    this.salesDays = 0,
    this.estimatedRecipeCost = 0,
    this.estimatedDaysCount = 0,
  });

  final List<String> availableMonths;
  final String selectedMonth;
  final bool showNetProfit;
  final List<LedgerDaySummary> days;
  final List<LedgerDaySummary> reversedDays;
  final List<LedgerDaySummary> closedDays;
  final int totalBills;
  final int totalHeads;
  final double totalBuffetNet;
  final double totalAddonNet;
  final double totalNet;
  final double totalPurchases;
  final double closedIngCost;
  final double closedAddonCost;
  final double estimatedRecipeCost;
  final int estimatedDaysCount;
  final double closedProfit;
  final double closedSpend;
  final double closedNetProfit;
  final double closedHeadsW;
  final double closedBuffetNet;
  final double? closedCostPerHead;
  final double? closedFoodPct;
  final double fixedDeducted;
  final double fixedFullMonth;
  final int salesDays;

  bool get hasEstimatedDays => estimatedDaysCount > 0;
  bool get hasProfitData => closedDays.isNotEmpty || hasEstimatedDays;
}

/// Computes `MonthlyReportSummary` for [month] (`YYYY-MM`), defaulting to the
/// latest month in [ledger], matching `ReportsView` in `prototype/index.html`.
MonthlyReportSummary computeMonthlyReport(
  PosState s,
  LedgerResult ledger, {
  String? month,
}) {
  final monthSet = <String>{
    for (final d in ledger.days) d.date.substring(0, 7),
  };
  final months = monthSet.toList().reversed.toList();
  final selected = (month != null && months.contains(month))
      ? month
      : (months.isNotEmpty
            ? months.first
            : dkey(DateTime.now()).substring(0, 7));
  final days = ledger.days.where((d) => d.date.startsWith(selected)).toList();
  final closed = days.where((d) => d.closed).toList();
  final estimated = days
      .where((d) => !d.closed && d.hasEstimatedRecipeProfit)
      .toList();
  final profitDays = <LedgerDaySummary>[...closed, ...estimated];

  final totalBills = days.fold<int>(0, (a, d) => a + d.bills);
  final totalHeads = days.fold<int>(0, (a, d) => a + d.heads);
  final totalBuffetNet = days.fold<double>(0, (a, d) => a + d.buffetNet);
  final totalAddonNet = days.fold<double>(0, (a, d) => a + d.addonNet);
  final totalNet = days.fold<double>(0, (a, d) => a + d.net);
  final totalPurchases = days.fold<double>(0, (a, d) => a + d.purchases);

  final closedIngCost = closed.fold<double>(0, (a, d) => a + (d.ingCost ?? 0));
  final estimatedRecipeCost = estimated.fold<double>(
    0,
    (a, d) => a + d.recipeCost,
  );
  final closedAddonCost = profitDays.fold<double>(0, (a, d) => a + d.addonCost);
  final closedProfit = profitDays.fold<double>(
    0,
    (a, d) => a + (d.profit ?? 0),
  );
  final closedSpend = profitDays.fold<double>(
    0,
    (a, d) => a + d.expenses + d.fixed,
  );
  final closedNetProfit = profitDays.fold<double>(
    0,
    (a, d) => a + (d.netProfit ?? 0),
  );
  final closedHeadsW = closed.fold<double>(0, (a, d) => a + d.headsW);
  final closedBuffetNet = closed.fold<double>(0, (a, d) => a + d.buffetNet);
  final fixedDeducted = profitDays.fold<double>(0, (a, d) => a + d.fixed);
  final fixedFullMonth = s.fixedCosts
      .where((x) => x.active)
      .fold<double>(0, (a, x) => a + x.amount);
  final salesDays = days.where((d) => d.bills > 0).length;

  return MonthlyReportSummary(
    availableMonths: months,
    selectedMonth: selected,
    showNetProfit: s.shop.showNetProfit,
    days: days,
    reversedDays: days.reversed.toList(),
    closedDays: closed,
    totalBills: totalBills,
    totalHeads: totalHeads,
    totalBuffetNet: totalBuffetNet,
    totalAddonNet: totalAddonNet,
    totalNet: totalNet,
    totalPurchases: totalPurchases,
    closedIngCost: closedIngCost,
    closedAddonCost: closedAddonCost,
    estimatedRecipeCost: estimatedRecipeCost,
    estimatedDaysCount: estimated.length,
    closedProfit: closedProfit,
    closedSpend: closedSpend,
    closedNetProfit: closedNetProfit,
    closedHeadsW: closedHeadsW,
    closedBuffetNet: closedBuffetNet,
    closedCostPerHead: closedHeadsW > 0 ? closedIngCost / closedHeadsW : null,
    closedFoodPct: closedBuffetNet > 0
        ? closedIngCost / closedBuffetNet * 100
        : null,
    fixedDeducted: fixedDeducted,
    fixedFullMonth: fixedFullMonth,
    salesDays: salesDays,
  );
}
