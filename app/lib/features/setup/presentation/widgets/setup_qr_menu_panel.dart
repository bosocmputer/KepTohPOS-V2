import 'dart:async';

import 'package:app/core/media/menu_item_image.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/setup/presentation/cubit/setup_cubit.dart';
import 'package:app/features/setup/presentation/widgets/setup_finance_catalog_panels.dart';
import 'package:app/features/setup/presentation/widgets/setup_nav_sidebar.dart';
import 'package:flutter/material.dart';

/// Setup panel for managing buffet QR self-ordering menu items grouped by
/// category, with 1-click availability toggle (`มีของ` / `หมด`).
class SetupQrMenuPanel extends StatelessWidget {
  const new({
    required this.state,
    required this.cubit,
    required this.onOpenEditor,
    required this.onRequestDelete,
    super.key,
  });

  final SetupState state;
  final SetupCubit cubit;
  final SetupEditCallback onOpenEditor;
  final SetupDeleteCallback onRequestDelete;

  String _packageScopeLabel(QrMenuItem item, List<PackageItem> packages) {
    if (item.packageIds.isEmpty) return 'ทุกแพ็กเกจ';
    final byId = <String, String>{for (final p in packages) p.id: p.name};
    final names = <String>[
      for (final id in item.packageIds)
        if ((byId[id] ?? '').isNotEmpty) byId[id]!,
    ];
    return names.isEmpty ? 'ทุกแพ็กเกจ' : names.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final s = state.posState;
    final items = state.filteredQrMenuItems;
    final availCount = s.qrMenuItems.where((x) => x.available).length;
    final canWrite = cubit.canEditSetup;

    final grouped = <String, List<QrMenuItem>>{};
    for (final item in items) {
      final cat = item.category.trim().isEmpty
          ? 'ทั่วไป'
          : item.category.trim();
      grouped.putIfAbsent(cat, () => <QrMenuItem>[]).add(item);
    }

    return Column(
      key: const ValueKey('setup-qr-menu-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'เมนูสั่งผ่าน QR',
          desc:
              'รายการที่ลูกค้าสแกน QR ที่โต๊ะแล้วกดสั่งเข้าครัวได้เอง '
              'ปรับสถานะมีของ/หมดได้ทันที',
          actions: [
            Pill(
              tone: PillTone.green,
              child: Text('มีของ $availCount/${s.qrMenuItems.length}'),
            ),
            if (canWrite)
              Btn(
                key: const ValueKey('add-qr-menu-btn'),
                kind: BtnKind.primary,
                icon: 'plus',
                label: 'เพิ่มเมนู QR',
                onPressed: () => onOpenEditor('qrMenu', null),
              ),
          ],
        ),
        const SizedBox(height: AppDimensions.space3),
        AppTextInput(
          key: const ValueKey('qr-menu-search-input'),
          value: state.searchQuery,
          placeholder: 'ค้นหาชื่อเมนู หมวดหมู่ หรือคำอธิบาย...',
          onChanged: cubit.setSearchQuery,
        ),
        const SizedBox(height: AppDimensions.space4),
        if (grouped.isEmpty)
          SetupCard(
            child: Empty(
              title: state.searchQuery.trim().isNotEmpty
                  ? 'ไม่พบเมนูที่ค้นหา'
                  : 'ยังไม่มีเมนูสั่งผ่าน QR',
              text: state.searchQuery.trim().isNotEmpty
                  ? 'ลองค้นหาด้วยคำอื่น หรือล้างช่องค้นหา'
                  : 'กดปุ่ม "เพิ่มเมนู QR" ด้านบนเพื่อสร้างเมนูสั่งผ่าน QR',
              action: canWrite && state.searchQuery.trim().isEmpty
                  ? Btn(
                      kind: BtnKind.primary,
                      icon: 'plus',
                      label: 'เพิ่มเมนู QR',
                      onPressed: () => onOpenEditor('qrMenu', null),
                    )
                  : null,
            ),
          )
        else
          for (final entry in grouped.entries) ...[
            SetupCard(
              padding: const EdgeInsets.all(AppDimensions.space4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      AppIcon(
                        AppIcons.forCategory(entry.key),
                        size: 16,
                        color: t.primaryInk,
                      ),
                      const SizedBox(width: AppDimensions.space2),
                      Expanded(
                        child: Text(
                          entry.key,
                          style: tt.titleMedium?.copyWith(
                            color: t.ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Pill(label: '${entry.value.length} รายการ'),
                    ],
                  ),
                  const SizedBox(height: AppDimensions.space3),
                  for (var i = 0; i < entry.value.length; i++) ...[
                    if (i > 0) Divider(height: 16, color: t.line),
                    _QrMenuRow(
                      item: entry.value[i],
                      packageScope: _packageScopeLabel(
                        entry.value[i],
                        s.packages,
                      ),
                      canWrite: canWrite,
                      onToggleAvailable: (on) => unawaited(
                        cubit.toggleQrMenuAvailable(
                          entry.value[i].id,
                          available: on,
                        ),
                      ),
                      onEdit: () => onOpenEditor('qrMenu', entry.value[i]),
                      onDelete: () => onRequestDelete(
                        'qrMenu',
                        entry.value[i].id,
                        entry.value[i].name,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppDimensions.space3),
          ],
      ],
    );
  }
}

class _QrMenuRow extends StatelessWidget {
  const new({
    required this.item,
    required this.packageScope,
    required this.canWrite,
    required this.onToggleAvailable,
    required this.onEdit,
    required this.onDelete,
  });

  final QrMenuItem item;
  final String packageScope;
  final bool canWrite;
  final ValueChanged<bool> onToggleAvailable;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final priceLabel = item.priceExtra > 0
        ? '+${bahtSmart(item.priceExtra)}'
        : 'รวมในบุฟเฟต์';

    return Row(
      children: [
        MenuItemImage(
          imageUrl: item.imageUrl,
          category: item.category,
          name: item.name,
          size: 48,
          borderRadius: AppDimensions.radiusSm,
        ),
        const SizedBox(width: AppDimensions.space3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppDimensions.space1_5,
                runSpacing: AppDimensions.space1,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    item.name,
                    style: tt.bodyMedium?.copyWith(
                      color: item.available ? t.ink : t.muted,
                      fontWeight: FontWeight.w700,
                      decoration: item.available
                          ? null
                          : TextDecoration.lineThrough,
                    ),
                  ),
                  if (item.isSample)
                    const Pill(tone: PillTone.orange, label: 'ตัวอย่าง'),
                ],
              ),
              if (item.description.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  item.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(color: t.muted),
                ),
              ],
              const SizedBox(height: AppDimensions.space1_5),
              Wrap(
                spacing: AppDimensions.space1_5,
                runSpacing: AppDimensions.space1,
                children: [
                  Pill(label: packageScope),
                  Pill(label: 'สูงสุด ${item.maxPerRound}/รอบ'),
                  Pill(
                    tone: item.priceExtra > 0
                        ? PillTone.orange
                        : PillTone.green,
                    label: priceLabel,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: AppDimensions.space3),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppSwitch(
              key: ValueKey('qr-menu-avail-${item.id}'),
              value: item.available,
              semanticLabel: 'สถานะ ${item.name}',
              onChanged: canWrite ? onToggleAvailable : null,
            ),
            const SizedBox(width: AppDimensions.space1_5),
            SizedBox(
              width: 58,
              child: Pill(
                tone: item.available ? PillTone.green : PillTone.red,
                child: Text(
                  item.available ? 'มีของ' : 'หมด',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            if (canWrite) ...[
              const SizedBox(width: AppDimensions.space2),
              Btn(
                key: ValueKey('qr-menu-edit-${item.id}'),
                size: BtnSize.sm,
                icon: 'edit',
                semanticLabel: 'แก้ไข ${item.name}',
                onPressed: onEdit,
              ),
              const SizedBox(width: AppDimensions.space1_5),
              Btn(
                key: ValueKey('qr-menu-delete-${item.id}'),
                size: BtnSize.sm,
                kind: BtnKind.danger,
                icon: 'trash',
                semanticLabel: 'ลบ ${item.name}',
                onPressed: onDelete,
              ),
            ],
          ],
        ),
      ],
    );
  }
}
