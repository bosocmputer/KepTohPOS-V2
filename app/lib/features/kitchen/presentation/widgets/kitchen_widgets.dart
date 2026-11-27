import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:flutter/material.dart';

/// Formats elapsed minutes/hours since [createdAt] relative to [now] in Thai.
String formatKitchenElapsed(DateTime createdAt, DateTime now) {
  final diff = now.difference(createdAt);
  final mins = diff.inMinutes;
  if (mins <= 0) return 'เมื่อสักครู่';
  if (mins < 60) return '$mins นาทีที่แล้ว';
  final hours = mins ~/ 60;
  final rem = mins % 60;
  return rem == 0 ? '$hours ชม. ที่แล้ว' : '$hours ชม. $rem นาทีที่แล้ว';
}

/// Prominent banner shown when new pending QR orders arrive via realtime sync.
class KitchenNewOrderBanner extends StatelessWidget {
  const new({required this.count, required this.onDismiss, super.key});

  final int count;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey('kitchen-new-order-banner'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space4,
        vertical: AppDimensions.space3,
      ),
      decoration: BoxDecoration(
        color: t.primarySoft,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        border: Border.all(color: t.primary, width: AppDimensions.borderThick),
      ),
      child: Row(
        children: [
          Container(
            width: AppDimensions.avatarSm,
            height: AppDimensions.avatarSm,
            decoration: BoxDecoration(color: t.primary, shape: BoxShape.circle),
            child: Center(
              child: AppIcon(
                'bell',
                size: AppDimensions.iconSm,
                color: t.onPrimary,
              ),
            ),
          ),
          const SizedBox(width: AppDimensions.space3),
          Expanded(
            child: Text(
              'มีออเดอร์ใหม่เข้า $count รายการ',
              style: tt.titleSmall?.copyWith(
                color: t.primaryInk,
                fontWeight: FontWeight.w700,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: AppDimensions.space2),
          Btn(
            key: const ValueKey('kitchen-dismiss-alert-btn'),
            label: 'รับทราบ',
            kind: BtnKind.primary,
            size: BtnSize.sm,
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

/// Top alert strip showing open guest service bell requests from QR tables.
class KitchenServiceRequestsStrip extends StatelessWidget {
  const new({
    required this.requests,
    required this.busyIds,
    required this.now,
    required this.onResolve,
    super.key,
  });

  final List<QrServiceRequestRecord> requests;
  final Set<String> busyIds;
  final DateTime now;
  final ValueChanged<String> onResolve;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey('kitchen-service-requests-strip'),
      padding: const EdgeInsets.all(AppDimensions.space4),
      decoration: BoxDecoration(
        color: t.dangerSoft,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        border: Border.all(color: t.danger, width: AppDimensions.borderThick),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AppIcon('bell', color: t.dangerInk),
              const SizedBox(width: AppDimensions.space2),
              Expanded(
                child: Text(
                  'คำขอจากลูกค้า (${requests.length})',
                  style: tt.titleMedium?.copyWith(
                    color: t.dangerInk,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.space3),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 700 ? 2 : 1;
              if (cols == 1) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < requests.length; i++) ...[
                      if (i > 0) const SizedBox(height: AppDimensions.space2),
                      _ServiceRequestCard(
                        request: requests[i],
                        busy: busyIds.contains(requests[i].id),
                        now: now,
                        onResolve: () => onResolve(requests[i].id),
                      ),
                    ],
                  ],
                );
              }
              final rows = <Widget>[];
              for (var i = 0; i < requests.length; i += 2) {
                final first = requests[i];
                final second = i + 1 < requests.length ? requests[i + 1] : null;
                rows.add(
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _ServiceRequestCard(
                          request: first,
                          busy: busyIds.contains(first.id),
                          now: now,
                          onResolve: () => onResolve(first.id),
                        ),
                      ),
                      const SizedBox(width: AppDimensions.space3),
                      Expanded(
                        child: second != null
                            ? _ServiceRequestCard(
                                request: second,
                                busy: busyIds.contains(second.id),
                                now: now,
                                onResolve: () => onResolve(second.id),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0) const SizedBox(height: AppDimensions.space2),
                    rows[i],
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ServiceRequestCard extends StatelessWidget {
  const new({
    required this.request,
    required this.busy,
    required this.now,
    required this.onResolve,
  });

  final QrServiceRequestRecord request;
  final bool busy;
  final DateTime now;
  final VoidCallback onResolve;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppDimensions.space3),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        border: Border.all(color: t.line),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space3,
              vertical: AppDimensions.space2,
            ),
            decoration: BoxDecoration(
              color: t.danger,
              borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
            ),
            child: Text(
              'โต๊ะ ${request.tableName}',
              style: tt.titleSmall?.copyWith(
                color: AppRawTokens.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: AppDimensions.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  request.kindLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyLarge?.copyWith(
                    color: t.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  formatKitchenElapsed(request.createdAt, now),
                  style: tt.labelSmall?.copyWith(
                    color: t.muted,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppDimensions.space2),
          Btn(
            key: ValueKey('resolve-service-${request.id}'),
            label: 'เรียบร้อย',
            icon: 'check',
            kind: BtnKind.primary,
            loading: busy,
            onPressed: onResolve,
          ),
        ],
      ),
    );
  }
}

/// Filter tabs for kitchen order status (`รอทำ`, `กำลังทำ`, `เสิร์ฟแล้ว`,
/// `ทั้งหมด`).
class KitchenFilterTabs extends StatelessWidget {
  const new({
    required this.selectedTab,
    required this.pendingCount,
    required this.preparingCount,
    required this.servedCount,
    required this.totalCount,
    required this.onSelect,
    super.key,
  });

  final String selectedTab;
  final int pendingCount;
  final int preparingCount;
  final int servedCount;
  final int totalCount;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final items = <(String id, String label, int count, String icon)>[
      ('pending', 'รอทำ', pendingCount, 'clock'),
      ('preparing', 'กำลังทำ', preparingCount, 'flame'),
      ('served', 'เสิร์ฟแล้ว', servedCount, 'check'),
      ('all', 'ทั้งหมด', totalCount, 'list'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: AppDimensions.space2),
            _KitchenTabChip(
              id: items[i].$1,
              label: items[i].$2,
              count: items[i].$3,
              icon: items[i].$4,
              selected: selectedTab == items[i].$1,
              onTap: () => onSelect(items[i].$1),
            ),
          ],
        ],
      ),
    );
  }
}

class _KitchenTabChip extends StatelessWidget {
  const new({
    required this.id,
    required this.label,
    required this.count,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String id;
  final String label;
  final int count;
  final String icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: selected ? t.primarySoft : t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(
          color: selected ? t.primary : t.line,
          width: AppDimensions.borderThick,
        ),
      ),
      child: InkWell(
        key: ValueKey('kitchen-tab-$id'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppDimensions.tap),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space3,
              vertical: AppDimensions.space2,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(
                  icon,
                  size: AppDimensions.iconSm,
                  color: selected ? t.primaryInk : t.muted,
                ),
                const SizedBox(width: AppDimensions.space2),
                Text(
                  label,
                  style: tt.bodyMedium?.copyWith(
                    color: selected ? t.primaryInk : t.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: AppDimensions.space1_5),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: selected ? t.primary : t.surface2,
                    borderRadius: BorderRadius.circular(
                      AppDimensions.radiusPill,
                    ),
                  ),
                  child: Text(
                    '$count',
                    style: tt.labelSmall?.copyWith(
                      color: selected ? t.onPrimary : t.muted,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Kitchen ticket card representing one [QrOrderRecord] submitted by a table.
class KitchenOrderCard extends StatelessWidget {
  const new({
    required this.order,
    required this.busy,
    required this.now,
    required this.onStartPreparing,
    required this.onMarkServed,
    required this.onPrint,
    required this.onCancel,
    super.key,
  });

  final QrOrderRecord order;
  final bool busy;
  final DateTime now;
  final VoidCallback onStartPreparing;
  final VoidCallback onMarkServed;
  final VoidCallback onPrint;
  final VoidCallback onCancel;

  (String label, PillTone tone) _statusBadge() => switch (order.status) {
    'pending' => ('รอทำ', PillTone.orange),
    'preparing' => ('กำลังทำ', PillTone.orange),
    'served' => ('เสิร์ฟแล้ว', PillTone.green),
    'cancelled' => ('ยกเลิก', PillTone.red),
    _ => (order.status, PillTone.neutral),
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final (statusLabel, statusTone) = _statusBadge();
    final isActive = order.status == 'pending' || order.status == 'preparing';
    final elapsedMins = now.difference(order.createdAt).inMinutes;
    final isSlaOverdue = isActive && elapsedMins >= 15;
    final isSlaWarning = isActive && elapsedMins >= 10 && elapsedMins < 15;
    final borderColor = isSlaOverdue
        ? t.danger
        : (order.status == 'pending' ? t.primary : t.line);
    final borderWidth = isSlaOverdue
        ? AppDimensions.borderBold
        : (order.status == 'pending'
              ? AppDimensions.borderThick
              : AppDimensions.borderThin);
    final timeColor = isSlaOverdue
        ? t.dangerInk
        : (isSlaWarning ? t.primaryInk : t.muted);
    final timeRow = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon('clock', size: AppDimensions.iconXs, color: timeColor),
        const SizedBox(width: AppDimensions.space1),
        Flexible(
          child: Text(
            '${thTime(order.createdAt.toIso8601String())} น. '
            '· ${formatKitchenElapsed(order.createdAt, now)}',
            style: tt.bodySmall?.copyWith(
              color: timeColor,
              fontWeight: (isSlaOverdue || isSlaWarning)
                  ? FontWeight.w700
                  : null,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
    final timeIndicator = isSlaOverdue
        ? Container(
            key: ValueKey('kitchen-sla-overdue-${order.id}'),
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space2,
              vertical: AppDimensions.space1,
            ),
            decoration: BoxDecoration(
              color: t.dangerSoft,
              borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
              border: Border.all(color: t.danger),
            ),
            child: timeRow,
          )
        : (isSlaWarning
              ? Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimensions.space2,
                    vertical: AppDimensions.space1,
                  ),
                  decoration: BoxDecoration(
                    color: t.primarySoft,
                    borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                    border: Border.all(color: t.primarySoft2),
                  ),
                  child: timeRow,
                )
              : timeRow);

    return Container(
      key: ValueKey('kitchen-order-${order.id}'),
      padding: const EdgeInsets.all(AppDimensions.space4),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        border: Border.all(color: borderColor, width: borderWidth),
        boxShadow: t.shadows,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: AppDimensions.space2,
                  runSpacing: AppDimensions.space1,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'โต๊ะ ${order.tableName}',
                      style: tt.titleLarge?.copyWith(
                        color: t.ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Pill(label: 'รอบที่ #${order.orderNo}'),
                  ],
                ),
              ),
              const SizedBox(width: AppDimensions.space2),
              Pill(label: statusLabel, tone: statusTone),
            ],
          ),
          const SizedBox(height: AppDimensions.space1_5),
          Wrap(
            spacing: AppDimensions.space2,
            runSpacing: AppDimensions.space1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              timeIndicator,
              if (order.submittedBy.trim().isNotEmpty)
                Text(
                  '· โดย ${order.submittedBy.trim()}',
                  style: tt.bodySmall?.copyWith(color: t.muted),
                ),
            ],
          ),
          const SizedBox(height: AppDimensions.space3),
          Divider(height: 1, color: t.line),
          const SizedBox(height: AppDimensions.space3),
          for (var i = 0; i < order.items.length; i++) ...[
            if (i > 0) const SizedBox(height: AppDimensions.space2),
            _OrderLineRow(line: order.items[i]),
          ],
          if (order.note.trim().isNotEmpty) ...[
            const SizedBox(height: AppDimensions.space3),
            Container(
              padding: const EdgeInsets.all(AppDimensions.space2_5),
              decoration: BoxDecoration(
                color: t.primarySoft,
                borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                border: Border.all(color: t.primarySoft2),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppIcon(
                    'note',
                    size: AppDimensions.iconXs,
                    color: t.primaryInk,
                  ),
                  const SizedBox(width: AppDimensions.space2),
                  Expanded(
                    child: Text(
                      order.note.trim(),
                      style: tt.bodySmall?.copyWith(
                        color: t.primaryInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppDimensions.space4),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (order.status == 'pending')
                Btn(
                  key: ValueKey('kitchen-start-${order.id}'),
                  label: 'เริ่มทำ',
                  icon: 'flame',
                  kind: BtnKind.primary,
                  size: BtnSize.lg,
                  block: true,
                  loading: busy,
                  onPressed: onStartPreparing,
                ),
              if (order.status == 'preparing')
                Btn(
                  key: ValueKey('kitchen-serve-${order.id}'),
                  label: 'เสิร์ฟแล้ว',
                  icon: 'check',
                  kind: BtnKind.primary,
                  size: BtnSize.lg,
                  block: true,
                  loading: busy,
                  onPressed: onMarkServed,
                ),
              if (isActive) ...[
                const SizedBox(height: AppDimensions.space2_5),
                Row(
                  children: [
                    Expanded(
                      child: Btn(
                        key: ValueKey('kitchen-print-${order.id}'),
                        label: 'พิมพ์ใบครัว',
                        icon: 'printer',
                        block: true,
                        disabled: busy,
                        onPressed: onPrint,
                      ),
                    ),
                    const SizedBox(width: AppDimensions.space3),
                    Btn(
                      key: ValueKey('kitchen-cancel-${order.id}'),
                      label: 'ยกเลิก',
                      icon: 'x',
                      kind: BtnKind.danger,
                      disabled: busy,
                      onPressed: onCancel,
                    ),
                  ],
                ),
              ] else
                Btn(
                  key: ValueKey('kitchen-print-${order.id}'),
                  label: 'พิมพ์ใบครัว',
                  icon: 'printer',
                  block: true,
                  disabled: busy,
                  onPressed: onPrint,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OrderLineRow extends StatelessWidget {
  const new({required this.line});

  final QrOrderLine line;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                line.itemName,
                style: tt.bodyLarge?.copyWith(
                  color: t.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (line.priceExtra > 0)
                Text(
                  '+${bahtSmart(line.priceExtra)}/รายการ',
                  style: tt.labelSmall?.copyWith(
                    color: t.primaryInk,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: AppDimensions.space2),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space2,
            vertical: 2,
          ),
          decoration: BoxDecoration(
            color: t.surface2,
            borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
          ),
          child: Text(
            'x${line.qty}',
            style: tt.titleSmall?.copyWith(
              color: t.ink,
              fontWeight: FontWeight.w800,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
