import 'dart:async';

import 'package:app/core/printer/printer_hub_modal.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/kitchen/presentation/cubit/kitchen_cubit.dart';
import 'package:app/features/kitchen/presentation/widgets/kitchen_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Live Buffet QR Kitchen Display screen (`/kitchen`).
class KitchenPage extends StatelessWidget {
  const new({super.key});

  Future<void> _confirmCancel(
    BuildContext context,
    KitchenCubit cubit,
    QrOrderRecord order,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(AppDimensions.space4),
        child: Confirm(
          title: 'ยกเลิกออเดอร์รอบที่ #${order.orderNo}',
          text: 'ยืนยันยกเลิกออเดอร์ของโต๊ะ ${order.tableName} ใช่หรือไม่?',
          yesLabel: 'ยืนยันยกเลิก',
          danger: true,
          yesKey: ValueKey('kitchen-cancel-confirm-${order.id}'),
          noKey: ValueKey('kitchen-cancel-dismiss-${order.id}'),
          onYes: () => Navigator.of(dialogCtx).pop(true),
          onNo: () => Navigator.of(dialogCtx).pop(false),
        ),
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await cubit.updateOrderStatus(order.id, 'cancelled');
  }

  (String title, String text) _emptyCopy(String tab) => switch (tab) {
    'pending' => (
      'ไม่มีออเดอร์รอทำ',
      'เมื่อลูกค้าสแกน QR สั่งอาหาร ออเดอร์ใหม่จะแสดงที่นี่ทันที',
    ),
    'preparing' => (
      'ไม่มีออเดอร์ที่กำลังทำ',
      'กด "เริ่มทำ" ที่ออเดอร์รอทำเพื่อย้ายมาหน้านี้',
    ),
    'served' => (
      'ยังไม่มีออเดอร์ที่เสิร์ฟแล้ว',
      'ออเดอร์ที่กดเสิร์ฟแล้วจะแสดงประวัติที่นี่',
    ),
    _ => (
      'ยังไม่มีออเดอร์จาก QR',
      'เปิดโต๊ะในโหมดบุฟเฟต์ QR เพื่อให้ลูกค้าเริ่มสั่งอาหาร',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<KitchenCubit>();
    return BlocBuilder<KitchenCubit, KitchenState>(
      builder: (context, state) {
        final t = context.tokens;
        final tt = Theme.of(context).textTheme;
        final now = state.now ?? DateTime.now();
        final openRequests = state.openServiceRequests;
        final orders = state.filteredOrders;
        final shop = state.posState.shop;

        return LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final pad = maxW <= AppDimensions.mobileBp
                ? AppDimensions.space3
                : AppDimensions.pagePadding(maxW);
            final cols = maxW >= 1100 ? 3 : (maxW >= 700 ? 2 : 1);

            return SingleChildScrollView(
              padding: EdgeInsets.all(pad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state.newOrderAlertCount > 0) ...[
                    KitchenNewOrderBanner(
                      count: state.newOrderAlertCount,
                      onDismiss: cubit.dismissNewOrderAlert,
                    ),
                    const SizedBox(height: AppDimensions.space3),
                  ],
                  if (state.error != null) ...[
                    Container(
                      key: const ValueKey('kitchen-error-banner'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppDimensions.space4,
                        vertical: AppDimensions.space3,
                      ),
                      decoration: BoxDecoration(
                        color: t.dangerSoft,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusMd,
                        ),
                        border: Border.all(color: t.danger),
                      ),
                      child: Row(
                        children: [
                          AppIcon(
                            'alert',
                            size: AppDimensions.iconSm,
                            color: t.dangerInk,
                          ),
                          const SizedBox(width: AppDimensions.space2),
                          Expanded(
                            child: Text(
                              state.error!,
                              style: tt.bodyMedium?.copyWith(
                                color: t.dangerInk,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Btn(
                            icon: 'x',
                            kind: BtnKind.ghost,
                            size: BtnSize.sm,
                            semanticLabel: 'ปิดข้อความแจ้งเตือน',
                            onPressed: cubit.clearError,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppDimensions.space3),
                  ],
                  if (openRequests.isNotEmpty) ...[
                    KitchenServiceRequestsStrip(
                      requests: openRequests,
                      busyIds: state.busyRequestIds,
                      now: now,
                      onResolve: (id) =>
                          unawaited(cubit.resolveServiceRequest(id)),
                    ),
                    const SizedBox(height: AppDimensions.space4),
                  ],
                  KitchenFilterTabs(
                    selectedTab: state.selectedTab,
                    pendingCount: state.pendingCount,
                    preparingCount: state.preparingCount,
                    servedCount: state.servedCount,
                    totalCount: state.totalCount,
                    onSelect: cubit.selectTab,
                  ),
                  const SizedBox(height: AppDimensions.space4),
                  if (orders.isEmpty)
                    Container(
                      key: const ValueKey('kitchen-empty-state'),
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(AppDimensions.r),
                        border: Border.all(color: t.line),
                      ),
                      child: Empty(
                        title: _emptyCopy(state.selectedTab).$1,
                        text: _emptyCopy(state.selectedTab).$2,
                      ),
                    )
                  else
                    _buildOrdersGrid(
                      context,
                      cubit: cubit,
                      shop: shop,
                      orders: orders,
                      busyIds: state.busyOrderIds,
                      now: now,
                      cols: cols,
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildOrdersGrid(
    BuildContext context, {
    required KitchenCubit cubit,
    required ShopConfig shop,
    required List<QrOrderRecord> orders,
    required Set<String> busyIds,
    required DateTime now,
    required int cols,
  }) {
    Widget cardFor(QrOrderRecord order) => KitchenOrderCard(
      order: order,
      busy: busyIds.contains(order.id),
      now: now,
      onStartPreparing: () =>
          unawaited(cubit.updateOrderStatus(order.id, 'preparing')),
      onMarkServed: () =>
          unawaited(cubit.updateOrderStatus(order.id, 'served')),
      onPrint: () => unawaited(
        printKitchenTicketWithHub(
          context,
          shop: shop,
          tableName: order.tableName,
          order: order,
        ),
      ),
      onCancel: () => unawaited(_confirmCancel(context, cubit, order)),
    );

    if (cols == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < orders.length; i++) ...[
            if (i > 0) const SizedBox(height: AppDimensions.space3),
            cardFor(orders[i]),
          ],
        ],
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < orders.length; i += cols) {
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < cols; c++) ...[
              if (c > 0) const SizedBox(width: AppDimensions.space3),
              Expanded(
                child: i + c < orders.length
                    ? cardFor(orders[i + c])
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) const SizedBox(height: AppDimensions.space3),
          rows[i],
        ],
      ],
    );
  }
}
