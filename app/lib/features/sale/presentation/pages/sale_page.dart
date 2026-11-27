import 'dart:async';

import 'package:app/core/layout/shell_bars.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/sale/presentation/bloc/sale_bloc.dart';
import 'package:app/features/sale/presentation/widgets/sale_main_content.dart';
import 'package:app/features/sale/presentation/widgets/sale_modals.dart';
import 'package:app/features/sale/presentation/widgets/table_qr_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

export 'package:app/features/sale/presentation/bloc/sale_bloc.dart';
export 'package:app/features/sale/presentation/widgets/sale_main_content.dart';
export 'package:app/features/sale/presentation/widgets/sale_modals.dart';

/// Cashier sale & order-pad screen (`function SaleView` in `prototype/index.html`).
class SalePage extends StatefulWidget {
  const new({
    required this.staff,
    required this.onBackToTables,
    required this.onSelectTable,
    super.key,
    this.onRequestOpenShift,
  });
  final StaffMember staff;
  final VoidCallback onBackToTables;
  final ValueChanged<String> onSelectTable;
  final VoidCallback? onRequestOpenShift;
  @override
  State<SalePage> createState() => _SalePageState();
}

class _SalePageState extends State<SalePage> {
  final ScrollController _mobileScrollCtrl = ScrollController();
  bool _showNoteModal = false;
  String? _removeSelection;
  bool _showCloseConfirm = false;
  bool _showPosSlipModal = false;
  bool _showTableQrModal = false;
  bool _showJustOpenedQrPrompt = false;
  bool _mobileSheetOpen = false;
  String? _lastTrackedTableId;
  bool _lastTrackedWasOpen = false;

  @override
  void initState() {
    super.initState();
    final initial = context.read<SaleBloc>().state;
    _lastTrackedTableId = initial.tableId;
    _lastTrackedWasOpen = initial.openTable != null;
  }

  @override
  void dispose() {
    _mobileScrollCtrl.dispose();
    super.dispose();
  }

  Widget _buildPanel(
    SaleState state, {
    required bool fullHeight,
    BuildContext? sheetContext,
  }) => state.step == 'pay'
      ? SalePaymentPanel(
          state: state,
          staff: widget.staff,
          fullHeight: fullHeight,
        )
      : SaleOrderPanel(
          state: state,
          staff: widget.staff,
          fullHeight: fullHeight,
          onSelectTable: (id) {
            if (sheetContext != null && Navigator.of(sheetContext).canPop()) {
              Navigator.of(sheetContext).pop();
            }
            widget.onSelectTable(id);
          },
          onOpenNoteModal: () {
            if (sheetContext != null && Navigator.of(sheetContext).canPop()) {
              Navigator.of(sheetContext).pop();
            }
            setState(() => _showNoteModal = true);
          },
          onOpenRemoveModal: (sel) {
            if (sheetContext != null && Navigator.of(sheetContext).canPop()) {
              Navigator.of(sheetContext).pop();
            }
            setState(() => _removeSelection = sel);
          },
          onOpenPosSlipModal: state.openTable != null
              ? () {
                  if (sheetContext != null &&
                      Navigator.of(sheetContext).canPop()) {
                    Navigator.of(sheetContext).pop();
                  }
                  setState(() => _showPosSlipModal = true);
                }
              : null,
        );

  Future<void> _openMobileOrderSheet(
    BuildContext context,
    SaleBloc bloc,
  ) async {
    if (_mobileSheetOpen) return;
    setState(() => _mobileSheetOpen = true);
    final sheetH = MediaQuery.sizeOf(context).height * 0.88;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetCtx) => BlocProvider<SaleBloc>.value(
          value: bloc,
          child: BlocConsumer<SaleBloc, SaleState>(
            listenWhen: (prev, curr) =>
                prev.settledBillId == null && curr.settledBillId != null,
            listener: (ctx, _) {
              if (Navigator.of(ctx).canPop()) {
                Navigator.of(ctx).pop();
              }
            },
            builder: (ctx, sheetState) {
              if (sheetState.table == null) {
                return const SizedBox.shrink();
              }
              return SafeArea(
                top: false,
                child: Container(
                  key: const ValueKey('sale-mobile-order-sheet'),
                  height: sheetH,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: ctx.tokens.surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(AppDimensions.radiusLg),
                    ),
                    border: Border.all(color: ctx.tokens.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(
                            vertical: AppDimensions.space2,
                          ),
                          width: 36,
                          height: 4,
                          decoration: BoxDecoration(
                            color: ctx.tokens.line,
                            borderRadius: BorderRadius.circular(
                              AppDimensions.radiusPill,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: MediaQuery.removePadding(
                          context: ctx,
                          removeTop: true,
                          child: _buildPanel(
                            sheetState,
                            fullHeight: true,
                            sheetContext: ctx,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _mobileSheetOpen = false);
      }
    }
  }

  Widget _buildMain(
    SaleState state,
    DiningTable tb, {
    required bool canShowTableQr,
  }) => SaleMainContent(
    state: state,
    table: tb,
    onBackToTables: widget.onBackToTables,
    onSelectTable: widget.onSelectTable,
    onRequestOpenShift: widget.onRequestOpenShift,
    onRequestCloseTable: () => setState(() => _showCloseConfirm = true),
    onRequestViewSlip: () => setState(() => _showPosSlipModal = true),
    onRequestShowTableQr: canShowTableQr
        ? () => setState(() {
            _showTableQrModal = true;
            _showJustOpenedQrPrompt = false;
          })
        : null,
    showJustOpenedQrBanner: canShowTableQr && _showJustOpenedQrPrompt,
    onDismissJustOpenedQrBanner: () =>
        setState(() => _showJustOpenedQrPrompt = false),
  );

  @override
  Widget build(BuildContext context) {
    final headerScope = ShellDesktopHeaderScope.maybeOf(context);
    return BlocConsumer<SaleBloc, SaleState>(
      listenWhen: (prev, curr) =>
          (curr.toastMessage.isNotEmpty &&
              curr.toastMessage != prev.toastMessage) ||
          prev.tableId != curr.tableId ||
          (prev.openTable == null) != (curr.openTable == null),
      listener: (context, state) {
        if (state.toastMessage.isNotEmpty) {
          showAppToast(context, state.toastMessage);
          context.read<SaleBloc>().add(const SaleToastCleared());
        }
        final sameTable = _lastTrackedTableId == state.tableId;
        final isOpen = state.openTable != null;
        final useQr = ShopModeProfile.fromShop(state.posState.shop)
            .useQrSelfOrder;
        if (!sameTable || !isOpen) {
          if (_showJustOpenedQrPrompt || _showTableQrModal) {
            setState(() {
              _showJustOpenedQrPrompt = false;
              _showTableQrModal = false;
            });
          }
        } else if (!_lastTrackedWasOpen &&
            isOpen &&
            useQr &&
            state.effectiveTiming == 'after') {
          setState(() => _showJustOpenedQrPrompt = true);
        }
        _lastTrackedTableId = state.tableId;
        _lastTrackedWasOpen = isOpen;
      },
      builder: (context, state) {
        final tb = state.table;
        if (tb == null) {
          return Empty(
            title: 'ไม่พบโต๊ะนี้',
            text: 'โต๊ะอาจถูกลบไปแล้ว',
            action: Btn(
              label: 'กลับหน้าโต๊ะ',
              kind: BtnKind.primary,
              onPressed: widget.onBackToTables,
            ),
          );
        }
        final bloc = context.read<SaleBloc>();
        final useQrSelfOrder = ShopModeProfile.fromShop(state.posState.shop)
            .useQrSelfOrder;
        final sessionId = state.openTable != null
            ? bloc.sessionIdForTable(tb.id)
            : null;
        final canShowTableQr = useQrSelfOrder && sessionId != null;
        final desktopHeader = headerScope?.headerBuilder(
          titleWidget: buildSaleTopbarTitle(
            context,
            state,
            tb,
            widget.onBackToTables,
          ),
          extraActions: <Widget>[
            if (state.openTable != null) ...[
              if (!useQrSelfOrder)
                Btn(
                  key: const ValueKey('topbar-pos-slip-btn'),
                  icon: 'receipt',
                  label: 'ดูสลิป POS',
                  onPressed: () => setState(() => _showPosSlipModal = true),
                ),
              Btn(
                key: const ValueKey('topbar-close-table-btn'),
                kind: BtnKind.danger,
                label: 'เก็บโต๊ะ',
                onPressed: () => setState(() => _showCloseConfirm = true),
              ),
            ],
          ],
        );
        return Stack(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final screenW = constraints.maxWidth;
                if (screenW > AppDimensions.mobileBp) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ?desktopHeader,
                            Expanded(
                              child: SafeArea(
                                top: false,
                                right: false,
                                child: SingleChildScrollView(
                                  padding: EdgeInsets.all(
                                    AppDimensions.pagePadding(screenW),
                                  ),
                                  child: _buildMain(
                                    state,
                                    tb,
                                    canShowTableQr: canShowTableQr,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: AppDimensions.rightPanelWidth(screenW),
                        height: double.infinity,
                        child: _buildPanel(state, fullHeight: true),
                      ),
                    ],
                  );
                }
                final payTotal = state.payOrder.total;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        controller: _mobileScrollCtrl,
                        padding: const EdgeInsets.all(AppDimensions.space4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildMain(
                              state,
                              tb,
                              canShowTableQr: canShowTableQr,
                            ),
                            if (!_mobileSheetOpen) ...[
                              const SizedBox(height: AppDimensions.space4),
                              _buildPanel(state, fullHeight: false),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (state.hasCart || payTotal > 0)
                      buildSaleMobileBottomBar(
                        context,
                        state,
                        tb,
                        _mobileScrollCtrl,
                        onTap: () =>
                            unawaited(_openMobileOrderSheet(context, bloc)),
                      ),
                  ],
                );
              },
            ),
            ..._buildOverlays(context, state, tb),
          ],
        );
      },
    );
  }

  List<Widget> _buildOverlays(
    BuildContext context,
    SaleState state,
    DiningTable tb,
  ) {
    final bloc = context.read<SaleBloc>();
    final isSettled = state.settledBill != null;
    final modalBill =
        state.settledBill ?? (_showPosSlipModal ? state.tablePosSlip : null);
    final openTable = state.openTable;
    final useQrSelfOrder = ShopModeProfile.fromShop(state.posState.shop)
        .useQrSelfOrder;
    final sessionId = openTable != null ? bloc.sessionIdForTable(tb.id) : null;
    final canShowTableQr = useQrSelfOrder && sessionId != null;
    return [
      if (_showNoteModal)
        NoteModal(
          initialValue: state.effectiveNotes,
          onClose: () => setState(() => _showNoteModal = false),
          onSave: (notes) {
            bloc.add(SaleNotesSaved(notes));
            setState(() => _showNoteModal = false);
          },
        ),
      if (_removeSelection != null)
        RemoveItemModal(
          lines: state.sentRows,
          initialSelection: _removeSelection!,
          onClose: () => setState(() => _removeSelection = null),
          onSave: (k, key, q, r) {
            bloc.add(
              SaleSentItemAdjusted(
                kind: k,
                key: key,
                qty: q,
                reason: r,
                staff: widget.staff,
              ),
            );
            setState(() => _removeSelection = null);
          },
        ),
      if (_showCloseConfirm)
        CloseTableConfirmModal(
          tableName: tb.name,
          due: state.due,
          onClose: () => setState(() => _showCloseConfirm = false),
          onConfirm: () {
            bloc.add(const SaleTableClosed());
            setState(() => _showCloseConfirm = false);
            widget.onBackToTables();
          },
        ),
      if (modalBill != null)
        ReceiptModal(
          shop: state.posState.shop,
          bill: modalBill,
          fresh: isSettled,
          staff: widget.staff,
          allowCashierVoid: true,
          tableSummary: buildTableSummarySlip(
            state.posState,
            tb.id,
            now: state.now,
          ),
          onShowTableQr: canShowTableQr
              ? () => setState(() => _showTableQrModal = true)
              : null,
          onResolveTableQrUrl: canShowTableQr
              ? () async =>
                    buildTableQrUrl(await bloc.issueTableQrToken(sessionId))
              : null,
          doneLabel:
              isSettled &&
                  state.effectiveTiming == 'after' &&
                  state.openTable != null
              ? 'เสร็จสิ้น · เก็บโต๊ะ'
              : null,
          onVoid: (reason) {
            bloc.add(
              SaleSettledBillVoided(
                staff: widget.staff,
                billId: modalBill.id,
                reason: reason,
              ),
            );
            setState(() => _showPosSlipModal = false);
          },
          onVoidSubBill: (billId, r) => bloc.add(
            SaleSettledBillVoided(
              staff: widget.staff,
              billId: billId,
              reason: r,
            ),
          ),
          onCancelTable: () {
            bloc.add(const SaleOpenTableCancelled());
            setState(() => _showPosSlipModal = false);
            widget.onBackToTables();
          },
          onDone: () {
            if (!isSettled) {
              setState(() => _showPosSlipModal = false);
              return;
            }
            if (state.effectiveTiming == 'after' &&
                state.openTable != null &&
                state.due == 0) {
              bloc.add(const SaleTableClosed());
            }
            bloc.add(const SaleReceiptDismissed());
            widget.onBackToTables();
          },
        ),
      if (_showTableQrModal && canShowTableQr && openTable != null)
        TableQrModal(
          shop: state.posState.shop,
          tableName: tb.name,
          packageName: state.activePackage?.name ?? '',
          openedAt: DateTime.tryParse(openTable.openedAt) ?? DateTime.now(),
          eatUntil: computeTableEatUntil(state.posState, openTable),
          sessionId: sessionId,
          fixedNow: state.now,
          onIssueToken: ({regenerate = false}) =>
              bloc.issueTableQrToken(sessionId, regenerate: regenerate),
          onClose: () => setState(() => _showTableQrModal = false),
        ),
    ];
  }
}
