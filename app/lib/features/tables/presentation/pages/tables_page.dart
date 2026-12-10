import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/sale/presentation/widgets/sale_receipt_modal.dart';
import 'package:app/features/sale/presentation/widgets/table_qr_modal.dart';
import 'package:app/features/tables/presentation/cubit/tables_cubit.dart';
import 'package:app/features/tables/presentation/widgets/tables_zone_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

export 'package:app/features/tables/presentation/cubit/tables_cubit.dart';
export 'package:app/features/tables/presentation/widgets/table_card.dart';

/// Builds the zone filter dropdown (`tables-zone-dropdown`) shown in the
/// unified Topbar on tablet/desktop and inline on mobile (`<= 760px`).
Widget buildTablesZoneDropdown(TablesCubit cubit, TablesState state) =>
    SizedBox(
      width: 172,
      child: Dropdown<String>(
        key: const ValueKey('tables-zone-dropdown'),
        value: state.selectedZone,
        options: <DropdownOption<String>>[
          DropdownOption<String>(
            value: 'all',
            label: 'ทุกโซน',
            sub: '${state.totalTables} โต๊ะ',
          ),
          for (final z in state.zones)
            DropdownOption<String>(
              value: z,
              label: z,
              sub: 'ว่าง ${state.freeInZone(z)} จาก ${state.totalInZone(z)}',
            ),
        ],
        onChanged: cubit.selectZone,
      ),
    );

/// Floor and table overview screen (`function TablesView` in
/// `prototype/index.html` & `design/figma/table.png`).
const String _kFailed = 'ทำรายการไม่สำเร็จ กรุณาลองใหม่';

class TablesPage extends StatefulWidget {
  const new({
    required this.onSelectTable,
    super.key,
    this.onRequestOpenShift,
    this.onGoSetupTables,
  });

  final ValueChanged<String> onSelectTable;
  final VoidCallback? onRequestOpenShift;
  final VoidCallback? onGoSetupTables;

  @override
  State<TablesPage> createState() => _TablesPageState();
}

class _TablesPageState extends State<TablesPage> {
  Future<void> _runSlipAction(
    Future<bool> Function() action,
    String doneMessage, {
    bool closeSlip = true,
  }) async {
    final ok = await action();
    if (!mounted) return;
    if (closeSlip) setState(() => _slipTableId = null);
    showAppToast(context, ok ? doneMessage : _kFailed);
  }

  String? _slipTableId;
  String? _qrTableId;

  Widget? _buildTableQrOverlay(TablesCubit cubit, TablesState state) {
    final tableId = _qrTableId;
    if (tableId == null) return null;
    final tb = state.posState.tables.where((x) => x.id == tableId).firstOrNull;
    final openTable = state.posState.openTables[tableId];
    final sessionId = cubit.sessionIdForTable(tableId);
    if (tb == null || openTable == null || sessionId == null) return null;
    final pkg = state.posState.packages
        .where((p) => p.id == openTable.packageId)
        .firstOrNull;
    final openedAt = DateTime.tryParse(openTable.openedAt) ?? DateTime.now();
    return TableQrModal(
      shop: state.posState.shop,
      tableName: tb.name,
      packageName: pkg?.name ?? '',
      openedAt: openedAt,
      eatUntil: computeTableEatUntil(state.posState, openTable),
      sessionId: sessionId,
      fixedNow: state.now,
      onIssueToken: ({regenerate = false}) =>
          cubit.issueTableQrToken(sessionId, regenerate: regenerate),
      onClose: () => setState(() => _qrTableId = null),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;

    return BlocBuilder<TablesCubit, TablesState>(
      builder: (context, state) {
        final cubit = context.read<TablesCubit>();
        final screenW = MediaQuery.sizeOf(context).width;
        final isMobile = screenW <= AppDimensions.mobileBp;
        final pagePad = AppDimensions.pagePadding(screenW);
        final slip = _slipTableId != null
            ? cubit.tablePosSlip(_slipTableId!)
            : null;
        final profile = ShopModeProfile.fromShop(state.posState.shop);
        final isBuffet = profile.useBuffetPackages;
        final useQrSelfOrder = profile.useQrSelfOrder;
        final slipSessionId = _slipTableId != null
            ? cubit.sessionIdForTable(_slipTableId!)
            : null;
        final qrOverlay = useQrSelfOrder
            ? _buildTableQrOverlay(cubit, state)
            : null;
        final defaultStaff = state.posState.staff.firstOrNull;

        return Stack(
          children: [
            SingleChildScrollView(
              padding: EdgeInsets.all(pagePad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isMobile) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: buildTablesZoneDropdown(cubit, state),
                    ),
                    const SizedBox(height: AppDimensions.space3),
                  ],
                  SetupGuideCard(
                    posState: state.posState,
                    onGoShopSetup: () {
                      final router = GoRouter.maybeOf(context);
                      if (router != null) {
                        router.go('/setup');
                      } else {
                        widget.onGoSetupTables?.call();
                      }
                    },
                    onGoMenuSetup: () {
                      final router = GoRouter.maybeOf(context);
                      if (router != null) {
                        router.go('/setup');
                      } else {
                        widget.onGoSetupTables?.call();
                      }
                    },
                    onOpenShiftOrSell: () {
                      if (widget.onRequestOpenShift != null) {
                        widget.onRequestOpenShift!();
                      } else {
                        GoRouter.maybeOf(context)?.go('/shift');
                      }
                    },
                    onDismiss: cubit.dismissSetupGuide,
                  ),
                  StatsGroup(
                    children: [
                      Stat(
                        label: 'โต๊ะว่าง',
                        value: '${state.freeCount} / ${state.totalTables}',
                      ),
                      Stat(
                        label: isBuffet
                            ? 'ลูกค้าในร้านตอนนี้'
                            : 'โต๊ะที่เปิดอยู่',
                        value: isBuffet
                            ? '${state.inStoreHeads} คน'
                            : '${state.totalTables - state.freeCount} โต๊ะ',
                        sub: isBuffet
                            ? null
                            : (state.owingTablesCount > 0
                                  ? 'รอเช็กบิล ${state.owingTablesCount} โต๊ะ'
                                  : 'ทุกรายการเรียบร้อย'),
                      ),
                      Stat(
                        label: 'ยอดขายวันนี้',
                        value: baht(state.todaySalesTotal),
                        sub: isBuffet
                            ? '${state.todayBillsCount} บิล · '
                                  '${state.todayPaidHeads} หัว'
                            : '${state.todayBillsCount} บิล',
                      ),
                      if (state.owingTablesCount > 0)
                        Stat(
                          label: 'ค้างชำระ (กินก่อนจ่าย)',
                          value: baht(state.owingTotal),
                          tone: StatTone.red,
                          sub: '${state.owingTablesCount} โต๊ะ',
                        ),
                    ],
                  ),
                  if (!state.hasOpenShift) ...[
                    const SizedBox(height: AppDimensions.space4),
                    Container(
                      padding: const EdgeInsets.all(AppDimensions.space4),
                      decoration: BoxDecoration(
                        color: t.primarySoft,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusMd,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'ยังไม่เปิดกะ ต้องเปิดกะก่อนจึงรับเงินได้',
                              style: tt.bodyMedium?.copyWith(
                                color: t.primaryInk,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (widget.onRequestOpenShift != null)
                            Btn(
                              key: const ValueKey('tables-open-shift-btn'),
                              label: 'เปิดกะ',
                              kind: BtnKind.primary,
                              size: BtnSize.sm,
                              onPressed: widget.onRequestOpenShift,
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppDimensions.space5),
                  if (state.posState.tables.isEmpty)
                    Container(
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(AppDimensions.r),
                        border: Border.all(color: t.line),
                      ),
                      child: Empty(
                        title: 'ยังไม่มีโต๊ะ',
                        text: 'เพิ่มโต๊ะที่ ตั้งค่า › โต๊ะ',
                        action: widget.onGoSetupTables != null
                            ? Btn(
                                label: 'ไปตั้งค่าโต๊ะ',
                                kind: BtnKind.primary,
                                onPressed: widget.onGoSetupTables,
                              )
                            : null,
                      ),
                    )
                  else
                    for (final z in state.visibleZones) ...[
                      ZoneTablesSection(
                        zone: z,
                        state: state,
                        onSelectTable: widget.onSelectTable,
                        onViewSlip: (tableId) =>
                            setState(() => _slipTableId = tableId),
                        onShowQr: useQrSelfOrder
                            ? (tableId) => setState(() => _qrTableId = tableId)
                            : null,
                      ),
                      const SizedBox(height: AppDimensions.space5),
                    ],
                ],
              ),
            ),
            if (slip != null && _slipTableId != null)
              ReceiptModal(
                shop: state.posState.shop,
                bill: slip,
                fresh: false,
                staff: defaultStaff,
                allowCashierVoid: true,
                tableSummary: buildTableSummarySlip(
                  state.posState,
                  _slipTableId!,
                  now: state.now,
                ),
                onShowTableQr: useQrSelfOrder && slipSessionId != null
                    ? () => setState(() => _qrTableId = _slipTableId)
                    : null,
                onResolveTableQrUrl: useQrSelfOrder && slipSessionId != null
                    ? () async => buildTableQrUrl(
                        await cubit.issueTableQrToken(slipSessionId),
                      )
                    : null,
                onVoid: defaultStaff == null
                    ? null
                    : (reason) => _runSlipAction(
                        () => cubit.voidBill(slip.id, reason, defaultStaff),
                        'ยกเลิกบิลและคืนสถานะโต๊ะเรียบร้อย',
                      ),
                onVoidSubBill: defaultStaff == null
                    ? null
                    : (billId, reason) => _runSlipAction(
                        () => cubit.voidBill(billId, reason, defaultStaff),
                        'ยกเลิกบิลย่อยเรียบร้อย',
                        closeSlip: false,
                      ),
                onCancelTable: () => _runSlipAction(
                  () => cubit.cancelTable(_slipTableId!),
                  'ยกเลิกรายการโต๊ะเรียบร้อย',
                ),
                onDone: () => setState(() => _slipTableId = null),
              ),
            ?qrOverlay,
          ],
        );
      },
    );
  }
}
