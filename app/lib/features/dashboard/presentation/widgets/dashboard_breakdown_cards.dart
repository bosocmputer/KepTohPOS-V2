import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:flutter/material.dart';

export 'package:app/features/reports/presentation/pages/reports_page.dart'
    show PendingBadge;

/// Latest closed day hero card + unclosed-today warning banner (`today-hero`
/// in `prototype/index.html:1542-1557`).
class DashboardHeroSection extends StatelessWidget {
  const new({
    required this.summary,
    super.key,
    this.useBuffetPackages = true,
    this.hasIngredients = true,
    this.onGoStockCount,
    this.onGoSetupCosting,
  });

  final DashboardSummary summary;
  final bool useBuffetPackages;
  final bool hasIngredients;
  final VoidCallback? onGoStockCount;
  final VoidCallback? onGoSetupCosting;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final last = summary.lastClosedDay;
    final lastVal = last != null ? (summary.dayMetric(last) ?? 0.0) : 0.0;
    final spendPart = summary.showNetProfit && last != null
        ? ' − ค่าใช้จ่าย ${baht(last.expenses + last.fixed)}'
        : '';
    final estPart = last != null && last.estItems > 0
        ? ' · มีของประมาณการ ${last.estItems} รายการ'
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (last != null) ...[
          Container(
            key: const ValueKey('dashboard-hero-card'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(AppDimensions.r),
              border: Border.all(color: t.line),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final textCol = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      'ปิดยอดล่าสุด · ${thDate(last.date)}'
                      '${last.isToday ? " (วันนี้)" : ""}',
                      style: tt.labelSmall?.copyWith(
                        color: t.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${lastVal >= 0 ? "กำไร" : "ขาดทุน"} '
                      '${baht(lastVal.abs())}',
                      style: tt.displayMedium?.copyWith(
                        color: lastVal >= 0 ? t.successInk : t.dangerInk,
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      useBuffetPackages
                          ? '${summary.fieldName} · ขาย ${baht(last.net)} − '
                                'วัตถุดิบ ${baht(last.ingCost)} − '
                                'เครื่องดื่ม ${baht(last.addonCost)}'
                                '$spendPart$estPart'
                          : !hasIngredients
                          ? '${summary.fieldName} · ขาย ${baht(last.net)} − '
                                'ต้นทุนสินค้า ${baht(last.addonCost)}'
                                '$spendPart$estPart'
                          : '${summary.fieldName} · ขาย ${baht(last.net)} − '
                                'วัตถุดิบ ${baht(last.ingCost)} − '
                                'ต้นทุนสินค้า ${baht(last.addonCost)}'
                                '$spendPart$estPart',
                      style: tt.bodySmall?.copyWith(color: t.muted),
                    ),
                  ],
                );
                if (constraints.maxWidth < 420) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 12,
                    children: [
                      textCol,
                      PendingBadge(onTap: onGoSetupCosting),
                    ],
                  );
                }
                return Row(
                  spacing: 12,
                  children: [
                    Expanded(child: textCol),
                    PendingBadge(onTap: onGoSetupCosting),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (summary.todayOpen && hasIngredients) ...[
          Container(
            key: const ValueKey('dashboard-today-open-banner'),
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              border: Border.all(color: t.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: t.primary, width: 3)),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const pill = Pill(
                    label: 'วันนี้ยังไม่ปิดยอด',
                    tone: PillTone.orange,
                  );
                  final todayEstimated = summary.days.any(
                    (d) => d.isToday && d.hasEstimatedRecipeProfit,
                  );
                  final desc = Text(
                    todayEstimated
                        ? 'วันนี้ยังไม่ได้นับของเหลือ '
                              'ตัวเลขวันนี้แสดงกำไรประมาณการจากสูตร '
                              '· รอนับของจริง'
                        : 'วันนี้ยังไม่ได้นับของเหลือ '
                              'กำไรของวันนี้จึงยังไม่รวมในตัวเลขด้านล่าง',
                    style: tt.bodyMedium?.copyWith(color: t.ink),
                  );
                  if (constraints.maxWidth < 520) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: AppDimensions.space2,
                      children: [
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: pill,
                        ),
                        desc,
                        Btn(
                          key: const ValueKey('dashboard-go-stock-btn'),
                          kind: BtnKind.primary,
                          block: true,
                          label: 'ไปนับของเหลือ',
                          onPressed: onGoStockCount,
                        ),
                      ],
                    );
                  }
                  return Row(
                    spacing: 12,
                    children: [
                      pill,
                      Expanded(child: desc),
                      Btn(
                        key: const ValueKey('dashboard-go-stock-btn'),
                        kind: BtnKind.primary,
                        label: 'ไปนับของเหลือ',
                        onPressed: onGoStockCount,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}

/// Two-column breakdown section (`ต้นทุนวัตถุดิบแยกรายการ` and
/// `ขายเสริม · เครื่องดื่ม`) in `DashboardView` (`prototype/index.html:1570-1579`).
class DashboardBreakdownGrid extends StatelessWidget {
  const new({
    required this.summary,
    this.useBuffetPackages = true,
    this.hasIngredients = true,
    super.key,
  });

  final DashboardSummary summary;
  final bool useBuffetPackages;
  final bool hasIngredients;

  Widget _card(
    BuildContext ctx,
    String title,
    Widget table, [
    Widget? trailing,
  ]) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: ctx.tokens.surface,
      borderRadius: BorderRadius.circular(AppDimensions.r),
      border: Border.all(color: ctx.tokens.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          spacing: AppDimensions.space2,
          children: [
            Expanded(
              child: Text(title, style: Theme.of(ctx).textTheme.titleLarge),
            ),
            ?trailing,
          ],
        ),
        table,
      ],
    ),
  );

  DataTableCol<T> _col<T>(
    String k,
    String l,
    Widget Function(T) b, [
    int flex = 1,
    ColAlign align = ColAlign.left,
  ]) => DataTableCol(
    key: k,
    label: l,
    flex: flex,
    align: align,
    cellBuilder: (_, x) => b(x),
  );

  Widget _progressBar(AppTokens t, double ratio) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 8,
        child: LinearProgressIndicator(
          value: ratio.clamp(0.0, 1.0),
          backgroundColor: t.surface2,
          valueColor: AlwaysStoppedAnimation<Color>(t.primary),
        ),
      ),
    ),
  );

  Widget _buildIngShareCard(BuildContext context) {
    final t = context.tokens;
    const bold = TextStyle(fontWeight: FontWeight.w600);
    return _card(
      context,
      'ต้นทุนวัตถุดิบแยกรายการ',
      PosDataTable<IngredientCostShareRow>(
        label: 'ต้นทุนวัตถุดิบแยกรายการ',
        rows: summary.ingredientShares,
        empty: const Empty(title: 'ยังไม่มีวันที่ปิดยอดในช่วงนี้'),
        columns: [
          _col(
            'n',
            'วัตถุดิบ',
            (x) => Text(x.ing.name, overflow: TextOverflow.ellipsis),
            4,
          ),
          _col('bar', 'สัดส่วน', (x) => _progressBar(t, x.barRatio), 3),
          _col(
            'v',
            'บาท',
            (x) => Text(fmtBaht(x.cost), style: bold),
            2,
            ColAlign.right,
          ),
          _col(
            'p',
            '%',
            (x) =>
                Text('${fmt(x.sharePct)}%', style: TextStyle(color: t.muted)),
            1,
            ColAlign.right,
          ),
        ],
      ),
      summary.ingredientShares.isNotEmpty
          ? Pill(tone: PillTone.orange, label: 'รวม ${baht(summary.ingCost)}')
          : null,
    );
  }

  Widget _buildAddonSalesCard(BuildContext context) {
    final t = context.tokens;
    final totalGp = summary.addonSales.fold<double>(
      0,
      (sum, x) => sum + x.grossProfit,
    );
    final gpText = TextStyle(color: t.successInk, fontWeight: FontWeight.w600);
    return _card(
      context,
      useBuffetPackages
          ? 'ขายเสริม · เครื่องดื่ม'
          : 'ยอดขายแยกตามเมนู / สินค้า',
      PosDataTable<AddonSalesSummaryRow>(
        label: useBuffetPackages ? 'ขายเสริม' : 'ยอดขายแยกตามเมนู / สินค้า',
        rows: summary.addonSales,
        empty: Empty(
          title: useBuffetPackages
              ? 'ยังไม่มีการขายเสริม'
              : 'ยังไม่มียอดขายสินค้า',
        ),
        columns: [
          _col(
            'name',
            'สินค้า',
            (x) => Text(x.name, overflow: TextOverflow.ellipsis),
            4,
          ),
          _col('q', 'จำนวน', (x) => Text(fmt(x.qty)), 2, ColAlign.right),
          _col('rev', 'ยอดขาย', (x) => Text(fmtBaht(x.rev)), 2, ColAlign.right),
          _col(
            'gp',
            'กำไร',
            (x) => Text(fmtBaht(x.grossProfit), style: gpText),
            2,
            ColAlign.right,
          ),
        ],
      ),
      summary.addonSales.isNotEmpty
          ? Pill(tone: PillTone.green, label: 'กำไรรวม ${baht(totalGp)}')
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final add = _buildAddonSalesCard(context);
    if (!useBuffetPackages && !hasIngredients) {
      return add;
    }
    final ing = _buildIngShareCard(context);
    return LayoutBuilder(
      builder: (_, c) => c.maxWidth >= 720
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [
                for (final w in [ing, add]) Expanded(child: w),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [ing, add],
            ),
    );
  }
}
