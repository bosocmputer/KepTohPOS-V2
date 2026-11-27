import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/dashboard/presentation/cubit/dashboard_cubit.dart';
import 'package:app/features/dashboard/presentation/widgets/dashboard_breakdown_cards.dart';
import 'package:app/features/dashboard/presentation/widgets/profit_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

export 'package:app/features/dashboard/presentation/cubit/dashboard_cubit.dart';
export 'package:app/features/dashboard/presentation/widgets/dashboard_breakdown_cards.dart';
export 'package:app/features/dashboard/presentation/widgets/profit_chart.dart';

/// Builds the date-range segmented selector (`dashboard-range-seg`) for
/// `/dashboard` shown in the Topbar on tablet/desktop and inline on mobile.
Widget buildDashboardRangeSeg(DashboardCubit cubit) => Seg<String>(
  key: const ValueKey('dashboard-range-seg'),
  value: cubit.state.summary.range,
  items: const [
    SegItem(value: 'today', label: 'วันนี้'),
    SegItem(value: '7', label: '7 วัน'),
    SegItem(value: 'month', label: 'เดือนนี้'),
    SegItem(value: '30', label: '30 วัน'),
  ],
  onChanged: cubit.setRange,
);

/// Profit overview screen (`function DashboardView` in `prototype/index.html`).
class DashboardPage extends StatelessWidget {
  const new({super.key, this.onGoStockCount, this.onGoSetupCosting});

  final VoidCallback? onGoStockCount;
  final VoidCallback? onGoSetupCosting;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final cubit = context.read<DashboardCubit>();

    return BlocBuilder<DashboardCubit, DashboardState>(
      builder: (context, state) {
        final s = state.posState;
        final sh = s.shop;
        final profile = ShopModeProfile.fromShop(sh);
        final isBuffet = profile.useBuffetPackages;
        final hasIngredients = s.ingredients.isNotEmpty;
        final sum = state.summary;
        final showNet = sum.showNetProfit;
        final closed = sum.closedDays;
        final best = sum.bestDay;
        final worst = sum.worstDay;
        final bestVal = best != null ? (sum.dayMetric(best) ?? 0.0) : 0.0;
        final worstVal = worst != null ? (sum.dayMetric(worst) ?? 0.0) : 0.0;
        final firstPkg = s.packages.firstOrNull;
        final pkgSub = firstPkg != null
            ? ' · ราคา ${baht(firstPkg.adultPrice)}'
            : '';
        final td = parseKey(sum.todayKey);
        final mDays = DateTime(td.year, td.month + 1, 0).day;
        final divLbl = sh.fixedCostDivisor == 'calendar'
            ? 'ตามปฏิทิน ${thMonth(sum.todayKey.substring(0, 7))} ($mDays วัน)'
            : 'ต่อวันที่เปิดร้าน (${sh.openDaysPerMonth} วัน)';
        final netFormula = showNet
            ? ' · กำไรสุทธิ = กำไรขั้นต้น − ค่าใช้จ่ายรายวัน − '
                  'ค่าคงที่รายเดือนเฉลี่ย$divLbl (ขายแล้ว ${sum.salesDays} วัน)'
            : '';
        final dailyExp = sum.spend - sum.fixedDeducted;
        final costPct = sum.net > 0 && closed.isNotEmpty
            ? 'คิดเป็น ${fmt(sum.addonCost / sum.net * 100, 1)}% ของยอดขาย'
            : 'จากต้นทุนต่อหน่วย';

        return LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth <= AppDimensions.mobileBp;
            final pad = AppDimensions.pagePadding(constraints.maxWidth);
            return SingleChildScrollView(
              padding: EdgeInsets.all(pad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isMobile) ...[
                    buildDashboardRangeSeg(cubit),
                    const SizedBox(height: AppDimensions.space4),
                  ],
                  DashboardHeroSection(
                    summary: sum,
                    useBuffetPackages: isBuffet,
                    hasIngredients: hasIngredients,
                    onGoStockCount: onGoStockCount,
                    onGoSetupCosting: onGoSetupCosting,
                  ),
                  if (isBuffet) ...[
                    StatsGroup(
                      key: const ValueKey('dashboard-primary-stats'),
                      children: [
                        Stat(
                          label: 'ยอดขาย (ก่อน VAT)',
                          value: baht(sum.net),
                          sub: '${sum.bills} บิล',
                        ),
                        Stat(
                          label: 'ต้นทุนวัตถุดิบที่ใช้',
                          value: closed.isNotEmpty ? baht(sum.ingCost) : '–',
                          sub: 'ต้นทุนเครื่องดื่ม ${baht(sum.addonCost)}',
                        ),
                        Stat(
                          label: 'กำไรขั้นต้น',
                          value: closed.isNotEmpty ? baht(sum.profit) : '–',
                          tone: closed.isEmpty
                              ? StatTone.neutral
                              : (sum.profit >= 0
                                    ? StatTone.green
                                    : StatTone.red),
                          sub: '${closed.length} วันที่ปิดยอดแล้ว',
                        ),
                        if (showNet)
                          Stat(
                            label: 'กำไรสุทธิ (ประมาณ)',
                            value: closed.isNotEmpty
                                ? baht(sum.netProfit)
                                : '–',
                            tone: closed.isEmpty
                                ? StatTone.neutral
                                : (sum.netProfit >= 0
                                      ? StatTone.green
                                      : StatTone.red),
                            sub:
                                'รายวัน ${baht(dailyExp)} · '
                                'คงที่ ${baht(sum.fixedDeducted)} / '
                                '${baht(sum.fixedFullMonth)}',
                          ),
                      ],
                    ),
                    const SizedBox(height: AppDimensions.space4),
                    StatsGroup(
                      key: const ValueKey('dashboard-secondary-stats'),
                      children: [
                        Stat(
                          label: 'ลูกค้า',
                          value: '${fmt(sum.heads)} หัว',
                          sub: sum.days.isNotEmpty
                              ? 'เฉลี่ย ${fmt(sum.avgHeadsPerDay)} หัว/วัน'
                              : '',
                        ),
                        Stat(
                          label: 'ต้นทุนวัตถุดิบต่อหัว',
                          value: sum.costPerHead != null
                              ? baht(sum.costPerHead, 2)
                              : '–',
                          sub: 'เด็กนับ ${fmtQ(sh.childHeadWeight)} หัว$pkgSub',
                        ),
                        Stat(
                          label: 'Food cost บุฟเฟต์',
                          value: sum.foodPct != null
                              ? '${fmt(sum.foodPct, 1)}%'
                              : '–',
                          tone: sum.foodPct != null && sum.foodPct! > 40
                              ? StatTone.red
                              : StatTone.neutral,
                          sub: 'ต้นทุนวัตถุดิบ ÷ ยอดขายบุฟเฟต์',
                        ),
                      ],
                    ),
                  ] else ...[
                    Builder(
                      builder: (context) {
                        final hasProfitData = sum.hasProfitData;
                        final counterCost = hasIngredients
                            ? sum.addonCost + sum.ingCost + sum.recipeCost
                            : sum.addonCost;
                        final costSub = !hasIngredients
                            ? costPct
                            : sum.hasEstimatedDays && closed.isEmpty
                            ? 'สินค้า ${baht(sum.addonCost)} · '
                                  'สูตร (ประมาณการ) ${baht(sum.recipeCost)}'
                            : sum.hasEstimatedDays
                            ? 'สินค้า ${baht(sum.addonCost)} · '
                                  'วัตถุดิบ ${baht(sum.ingCost)} · '
                                  'สูตร (ประมาณ) ${baht(sum.recipeCost)}'
                            : 'สินค้า ${baht(sum.addonCost)} · '
                                  'วัตถุดิบ ${baht(sum.ingCost)}';
                        final profitSub = sum.hasEstimatedDays
                            ? (closed.isEmpty
                                  ? 'ประมาณการจากสูตร · รอนับของจริง '
                                        '(${sum.estimatedDaysCount} วัน)'
                                  : 'ปิดยอดแล้ว ${closed.length} วัน · '
                                        'ประมาณการจากสูตร '
                                        '${sum.estimatedDaysCount} วัน')
                            : '${closed.length} วันที่ปิดยอดแล้ว';
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            StatsGroup(
                              key: const ValueKey('dashboard-primary-stats'),
                              children: [
                                Stat(
                                  label: 'ยอดขายรวม',
                                  value: baht(sum.net),
                                  sub: sum.bills > 0
                                      ? 'เฉลี่ย ${baht(sum.net / sum.bills)} / บิล'
                                      : 'ยอดขายก่อน VAT',
                                ),
                                Stat(
                                  label: 'จำนวนบิล',
                                  value: '${fmt(sum.bills)} บิล',
                                  sub: '${sum.salesDays} วันที่มียอดขาย',
                                ),
                                Stat(
                                  label: sum.hasEstimatedDays && closed.isEmpty
                                      ? 'ต้นทุนสินค้า (ประมาณ)'
                                      : 'ต้นทุนสินค้า',
                                  value: hasProfitData
                                      ? baht(counterCost)
                                      : '–',
                                  sub: costSub,
                                ),
                              ],
                            ),
                            const SizedBox(height: AppDimensions.space4),
                            StatsGroup(
                              key: const ValueKey('dashboard-secondary-stats'),
                              children: [
                                Stat(
                                  label: sum.hasEstimatedDays
                                      ? 'กำไรขั้นต้น (ประมาณ)'
                                      : 'กำไรขั้นต้น',
                                  value: hasProfitData ? baht(sum.profit) : '–',
                                  tone: !hasProfitData
                                      ? StatTone.neutral
                                      : (sum.profit >= 0
                                            ? StatTone.green
                                            : StatTone.red),
                                  sub: profitSub,
                                ),
                                if (showNet)
                                  Stat(
                                    label: 'กำไรสุทธิ (ประมาณ)',
                                    value: hasProfitData
                                        ? baht(sum.netProfit)
                                        : '–',
                                    tone: !hasProfitData
                                        ? StatTone.neutral
                                        : (sum.netProfit >= 0
                                              ? StatTone.green
                                              : StatTone.red),
                                    sub:
                                        'รายวัน ${baht(dailyExp)} · '
                                        'คงที่ ${baht(sum.fixedDeducted)} / '
                                        '${baht(sum.fixedFullMonth)}',
                                  ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: AppDimensions.space4),
                  if (sum.days.length > 1) ...[
                    Container(
                      key: const ValueKey('dashboard-profit-chart-card'),
                      padding: const EdgeInsets.all(AppDimensions.space4),
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(AppDimensions.r),
                        border: Border.all(color: t.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (isMobile)
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              spacing: AppDimensions.space1,
                              children: [
                                Text(
                                  '${sum.fieldName}รายวัน',
                                  style: tt.titleLarge,
                                ),
                                Text(
                                  'เขียว = กำไร · แดง = ขาดทุน · '
                                  'เทา = ยังไม่ปิดยอด',
                                  style: tt.bodySmall?.copyWith(color: t.muted),
                                ),
                              ],
                            )
                          else
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${sum.fieldName}รายวัน',
                                  style: tt.titleLarge,
                                ),
                                Flexible(
                                  child: Text(
                                    'เขียว = กำไร · แดง = ขาดทุน · '
                                    'เทา = ยังไม่ปิดยอด',
                                    style: tt.bodySmall?.copyWith(
                                      color: t.muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          const SizedBox(height: AppDimensions.space2),
                          ProfitChart(
                            days: sum.days,
                            showNetProfit: showNet,
                            selectedDate: state.selectedBarDate,
                            onSelectDate: cubit.selectBarDate,
                          ),
                          if (best != null && worst != null) ...[
                            const SizedBox(height: AppDimensions.space2),
                            Wrap(
                              spacing: AppDimensions.space2,
                              runSpacing: AppDimensions.space2,
                              children: [
                                Pill(
                                  tone: PillTone.green,
                                  label:
                                      'ดีที่สุด ${thDateShort(best.date)} '
                                      '${baht(bestVal)}',
                                ),
                                Pill(
                                  tone: worstVal < 0
                                      ? PillTone.red
                                      : PillTone.neutral,
                                  label:
                                      'ต่ำสุด ${thDateShort(worst.date)} '
                                      '${baht(worstVal)}',
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppDimensions.space4),
                  ],
                  DashboardBreakdownGrid(
                    summary: sum,
                    useBuffetPackages: isBuffet,
                    hasIngredients: hasIngredients,
                  ),
                  const SizedBox(height: AppDimensions.space4),
                  Text(
                    isBuffet
                        ? 'กำไรขั้นต้น = ยอดขายก่อน VAT − '
                              'ต้นทุนวัตถุดิบที่ใช้ − '
                              'ต้นทุนเครื่องดื่ม$netFormula'
                              ' · มูลค่าวัตถุดิบ: '
                              '${kCostMethods[sh.costMethod] ?? "-"}'
                              ' · ทุกสูตรเป็นค่าตั้งต้น รอยืนยันกับร้าน'
                        : hasIngredients
                        ? 'กำไรขั้นต้น = ยอดขายก่อน VAT − '
                              'ต้นทุนสินค้า − '
                              'ต้นทุนวัตถุดิบที่ใช้$netFormula'
                              ' · มูลค่าวัตถุดิบ: '
                              '${kCostMethods[sh.costMethod] ?? "-"}'
                              ' · ทุกสูตรเป็นค่าตั้งต้น รอยืนยันกับร้าน'
                        : 'กำไรขั้นต้น = ยอดขายก่อน VAT − ต้นทุนสินค้า'
                              '$netFormula'
                              ' · ทุกสูตรเป็นค่าตั้งต้น รอยืนยันกับร้าน',
                    style: tt.bodySmall?.copyWith(color: t.muted),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
