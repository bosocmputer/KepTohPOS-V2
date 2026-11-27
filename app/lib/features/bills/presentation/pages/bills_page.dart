import 'package:app/core/sync/sync_widgets.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/bills/presentation/cubit/bills_cubit.dart';
import 'package:app/features/bills/presentation/widgets/bills_filter_drawer.dart';
import 'package:app/features/bills/presentation/widgets/reissue_bill_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Builds the date dropdown and filter button for `/bills`, shown in the
/// unified Topbar on tablet/desktop and inline on mobile (`<= 760px`).
List<Widget> buildBillsHeaderActions(BillsCubit cubit) {
  final state = cubit.state;
  return <Widget>[
    SizedBox(
      width: 176,
      child: Dropdown<String>(
        key: const ValueKey('bills-date-dropdown'),
        value: state.selectedDate,
        onChanged: cubit.setDate,
        options: [
          for (final d in state.availableDates)
            DropdownOption<String>(
              value: d,
              label: d == state.todayDate ? 'วันนี้ · ${thDate(d)}' : thDate(d),
            ),
        ],
      ),
    ),
    Btn(
      key: const ValueKey('bills-filter-btn'),
      icon: 'filter',
      kind: state.activeFilterCount > 0 ? BtnKind.primary : BtnKind.normal,
      label: state.activeFilterCount > 0
          ? 'ตัวกรอง (${state.activeFilterCount})'
          : 'ตัวกรอง',
      onPressed: () => cubit.setFilterDrawerOpen(open: true),
    ),
  ];
}

/// Daily sales bills history screen (`BillsView` in `prototype/index.html` &
/// `design/figma/history.png`).
class BillsPage extends StatelessWidget {
  const new({required this.staff, super.key});

  final StaffMember staff;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final state = context.watch<BillsCubit>().state;
    final cubit = context.read<BillsCubit>();
    final profile = ShopModeProfile.fromShop(state.posState.shop);
    final showBuffetHeads = profile.useBuffetPackages;
    final showTableCol = profile.useTables || profile.useQueueNumber;
    final selectedBill = state.selectedBill;
    final voided = state.voidedCount > 0;
    final totalHeads = state.totalPaidHeads + state.totalFreeHeads;
    const tabFeat = [FontFeature.tabularFigures()];
    final tabular = tt.bodyMedium?.copyWith(
      color: t.ink,
      fontFeatures: tabFeat,
    );
    final boldInk = tabular?.copyWith(fontWeight: FontWeight.w700);
    TextStyle? rowBold(BillRecord b) =>
        boldInk?.copyWith(color: b.voided ? t.muted : t.ink);
    Widget oneLine(String v, [TextStyle? st]) =>
        Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: st);

    return BlocListener<BillsCubit, BillsState>(
      listenWhen: (p, c) =>
          c.toastMessage.isNotEmpty && c.toastMessage != p.toastMessage,
      listener: (context, s) {
        showAppToast(context, s.toastMessage);
        context.read<BillsCubit>().clearToast();
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final screenW = constraints.maxWidth;
          final isMobile = screenW <= AppDimensions.mobileBp;
          final useMobileCards = screenW <= 640;
          final pagePad = AppDimensions.pagePadding(screenW);
          final emptyWidget = state.loading
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: WalkingOrangeLoader(label: 'กำลังโหลดบิล…'),
                  ),
                )
              : Empty(
                  title: 'ไม่มีบิล',
                  text: state.olderFailed
                      ? 'ต้องออนไลน์เพื่อดูบิลย้อนหลัง'
                      : 'ยังไม่มีรายการขายตามเงื่อนไขที่เลือก',
                );
          return Stack(
            children: [
              SingleChildScrollView(
                padding: EdgeInsets.all(pagePad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isMobile) ...[
                      Wrap(
                        spacing: AppDimensions.space2_5,
                        runSpacing: AppDimensions.space2,
                        children: buildBillsHeaderActions(cubit),
                      ),
                      const SizedBox(height: AppDimensions.space4),
                    ],
                    StatsGroup(
                      key: const ValueKey('bills-stats-group'),
                      children: [
                        Stat(
                          label: 'ยอดขาย (${thDate(state.selectedDate)})',
                          value: bahtSmart(state.totalSales),
                          sub: '${state.okBills.length} บิลที่ชำระสำเร็จ',
                          tone: StatTone.green,
                        ),
                        if (state.totalVat > 0)
                          Stat(
                            label: 'ภาษีขายรวม (VAT)',
                            value: baht(state.totalVat, 2),
                            sub: 'มูลค่าก่อนภาษี ${baht(state.totalPreVat, 2)}',
                          ),
                        Stat(
                          label: 'จำนวนบิล',
                          value: '${state.okBills.length}',
                          sub: voided
                              ? 'ยกเลิก ${state.voidedCount} บิล'
                              : 'ไม่มีบิลยกเลิก',
                          tone: voided ? StatTone.red : StatTone.neutral,
                        ),
                        if (showBuffetHeads)
                          Stat(
                            label: 'ลูกค้า (หัว)',
                            value: '${state.totalPaidHeads}',
                            sub: 'ทานฟรี ${state.totalFreeHeads} คน',
                          ),
                      ],
                    ),
                    if (state.salesByMethod.isNotEmpty) ...[
                      const SizedBox(height: AppDimensions.space3),
                      BillsMethodSummaryBar(salesByMethod: state.salesByMethod),
                    ],
                    if (state.activeFilterCount > 0) ...[
                      const SizedBox(height: AppDimensions.space3),
                      BillsActiveFiltersRow(
                        state: state,
                        onClear: cubit.clearFilters,
                      ),
                    ],
                    const SizedBox(height: AppDimensions.space4),
                    if (useMobileCards)
                      if (state.loading || state.pagedBills.isEmpty)
                        Container(
                          decoration: BoxDecoration(
                            color: t.surface,
                            borderRadius: BorderRadius.circular(
                              AppDimensions.r,
                            ),
                            border: Border.all(color: t.line),
                          ),
                          child: emptyWidget,
                        )
                      else
                        Column(
                          key: const ValueKey('bills-mobile-list'),
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (
                              var i = 0;
                              i < state.pagedBills.length;
                              i++
                            ) ...[
                              if (i > 0)
                                const SizedBox(height: AppDimensions.space2_5),
                              _MobileBillCard(
                                bill: state.pagedBills[i],
                                profile: profile,
                                showTableCol: showTableCol,
                                onTap: () =>
                                    cubit.selectBill(state.pagedBills[i].id),
                              ),
                            ],
                          ],
                        )
                    else
                      PosDataTable<BillRecord>(
                        rows: state.pagedBills,
                        onRowTap: (b) => cubit.selectBill(b.id),
                        empty: emptyWidget,
                        columns: [
                          DataTableCol<BillRecord>(
                            key: 'no',
                            label: 'เลขที่',
                            flex: 3,
                            cellBuilder: (_, b) => Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: AppDimensions.space1_5,
                              children: [
                                Flexible(
                                  child: Text(
                                    b.no,
                                    key: ValueKey('bill-row-no-${b.id}'),
                                    overflow: TextOverflow.ellipsis,
                                    style: rowBold(b),
                                  ),
                                ),
                                if (b.isFullInvoice)
                                  const Pill(
                                    label: 'เต็มรูป',
                                    tone: PillTone.green,
                                  ),
                                if (b.voided)
                                  const Pill(
                                    label: 'ยกเลิก',
                                    tone: PillTone.red,
                                  ),
                                BillSyncBadge(billId: b.id),
                              ],
                            ),
                          ),
                          DataTableCol<BillRecord>(
                            key: 'at',
                            label: 'เวลา',
                            cellBuilder: (_, b) =>
                                Text(thTime(b.at), style: tabular),
                          ),
                          if (showTableCol)
                            DataTableCol<BillRecord>(
                              key: 'table',
                              label: profile.useTables ? 'โต๊ะ' : 'คิว',
                              cellBuilder: (_, b) => oneLine(
                                profile.useTables
                                    ? b.tableName
                                    : (b.queueNo != null
                                          ? 'คิว #${padInt(b.queueNo!)}'
                                          : b.tableName),
                                rowBold(b),
                              ),
                            ),
                          if (showBuffetHeads)
                            DataTableCol<BillRecord>(
                              key: 'heads',
                              label: 'ลูกค้า',
                              cellBuilder: (_, b) => oneLine(
                                '${b.heads.a + b.heads.c + b.heads.f} คน',
                                tabular,
                              ),
                            ),
                          DataTableCol<BillRecord>(
                            key: 'method',
                            label: 'ชำระโดย',
                            flex: 2,
                            cellBuilder: (_, b) => Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: AppDimensions.space1_5,
                              children: [
                                AppIcon(
                                  billsMethodIcon(b.methodType),
                                  size: 14,
                                  color: t.muted,
                                ),
                                Flexible(
                                  child: Text(
                                    (b.bankAccountInfo ?? '').isNotEmpty
                                        ? '${b.methodName} · '
                                              '${b.bankAccountInfo}'
                                        : b.methodName,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          DataTableCol<BillRecord>(
                            key: 'staff',
                            label: 'แคชเชียร์',
                            cellBuilder: (_, b) => oneLine(b.staffName),
                          ),
                          DataTableCol<BillRecord>(
                            key: 'total',
                            label: 'ยอด',
                            flex: 2,
                            align: ColAlign.right,
                            cellBuilder: (_, b) => Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              mainAxisSize: MainAxisSize.min,
                              spacing: AppDimensions.space1_5,
                              children: [
                                Text(
                                  baht(b.total, 2),
                                  textAlign: TextAlign.right,
                                  style: rowBold(b)?.copyWith(
                                    decoration: b.voided
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                Text(
                                  '›',
                                  style: tabular?.copyWith(color: t.muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                        footerCells: state.pagedBills.isEmpty
                            ? null
                            : [
                                Text(
                                  'รวม (${state.okBills.length} บิล)',
                                  style: boldInk,
                                ),
                                const SizedBox.shrink(),
                                if (showTableCol) const SizedBox.shrink(),
                                if (showBuffetHeads)
                                  Text('$totalHeads คน', style: boldInk),
                                const SizedBox.shrink(),
                                const SizedBox.shrink(),
                                Text(
                                  baht(state.totalSales, 2),
                                  textAlign: TextAlign.right,
                                  style: boldInk?.copyWith(color: t.successInk),
                                ),
                              ],
                      ),
                    const SizedBox(height: AppDimensions.space3),
                    Pagination(
                      page: state.currentPage,
                      pages: state.totalPages,
                      onChanged: cubit.setPage,
                    ),
                  ],
                ),
              ),
              if (state.filterDrawerOpen)
                Positioned.fill(
                  child: BillsFilterDrawer(
                    state: state,
                    onToggleMethod: cubit.toggleMethodFilter,
                    onStatusChanged: cubit.setStatusFilter,
                    onClear: cubit.clearFilters,
                    onClose: () => cubit.setFilterDrawerOpen(open: false),
                  ),
                ),
              if (selectedBill != null)
                Positioned.fill(
                  child: billReceiptOverlay(
                    context,
                    cubit,
                    selectedBill,
                    staff,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MobileBillCard extends StatelessWidget {
  const new({
    required this.bill,
    required this.profile,
    required this.showTableCol,
    required this.onTap,
  });

  final BillRecord bill;
  final ShopModeProfile profile;
  final bool showTableCol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    const tabFeat = <FontFeature>[FontFeature.tabularFigures()];
    final numberStyle = tt.bodyMedium?.copyWith(
      color: bill.voided ? t.muted : t.ink,
      fontWeight: FontWeight.w700,
      fontFeatures: tabFeat,
    );
    final metaStyle = tt.bodySmall?.copyWith(
      color: t.muted,
      fontFeatures: tabFeat,
    );
    final tableOrQueue = profile.useTables
        ? bill.tableName
        : (bill.queueNo != null
              ? 'คิว #${padInt(bill.queueNo!)}'
              : bill.tableName);

    return Material(
      color: t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(color: t.line),
      ),
      child: InkWell(
        key: ValueKey('bill-card-${bill.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppDimensions.tap),
          child: Padding(
            padding: const EdgeInsets.all(AppDimensions.space3_5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: AppDimensions.space1_5,
                        runSpacing: AppDimensions.space1,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            bill.no,
                            key: ValueKey('bill-row-no-${bill.id}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: numberStyle,
                          ),
                          if (bill.isFullInvoice)
                            const Pill(label: 'เต็มรูป', tone: PillTone.green),
                          if (bill.voided)
                            const Pill(label: 'ยกเลิก', tone: PillTone.red),
                          BillSyncBadge(billId: bill.id),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppDimensions.space2),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          baht(bill.total, 2),
                          style: numberStyle?.copyWith(
                            decoration: bill.voided
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                        const SizedBox(width: AppDimensions.space1),
                        Text('›', style: metaStyle),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: AppDimensions.space1_5),
                Wrap(
                  spacing: AppDimensions.space1_5,
                  runSpacing: AppDimensions.space1,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(thTime(bill.at), style: metaStyle),
                    if (showTableCol && tableOrQueue.trim().isNotEmpty) ...[
                      Text('·', style: metaStyle),
                      Text(tableOrQueue, style: metaStyle),
                    ],
                    Text('·', style: metaStyle),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: AppDimensions.space1,
                      children: [
                        AppIcon(
                          billsMethodIcon(bill.methodType),
                          size: 13,
                          color: t.muted,
                        ),
                        Text(bill.methodName, style: metaStyle),
                      ],
                    ),
                    if (bill.staffName.trim().isNotEmpty) ...[
                      Text('·', style: metaStyle),
                      Text(bill.staffName, style: metaStyle),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
