import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/setup/presentation/widgets/setup_nav_sidebar.dart';
import 'package:flutter/material.dart';

class _ModeOption {
  const new({
    required this.type,
    required this.icon,
    required this.title,
    required this.desc,
  });

  final BusinessType type;
  final String icon;
  final String title;
  final String desc;
}

const List<_ModeOption> _kModes = <_ModeOption>[
  _ModeOption(
    type: BusinessType.drinkStall,
    icon: 'coffee',
    title: 'ร้านน้ำ / คาเฟ่ข้างทาง',
    desc: 'ขายด่วน + ความหวาน/ท็อปปิ้ง + คิวชง',
  ),
  _ModeOption(
    type: BusinessType.generalPos,
    icon: 'pos',
    title: 'ร้าน POS ทั่วไป',
    desc: 'ตามสั่ง / คาเฟ่ / ค้าปลีกเล็ก',
  ),
  _ModeOption(
    type: BusinessType.buffetClassic,
    icon: 'buffet',
    title: 'บุฟเฟต์ / หมูกระทะคิดเป็นหัว',
    desc: 'เปิดโต๊ะ นับหัว เลือกแพ็กเกจ คิดเงินตามโต๊ะ',
  ),
  _ModeOption(
    type: BusinessType.buffetQr,
    icon: 'qr',
    title: 'บุฟเฟต์สั่งผ่าน QR',
    desc: 'เปิดโต๊ะพิมพ์ QR ให้ลูกค้าสแกนสั่งอาหาร + จอครัวแบบเรียลไทม์',
  ),
];

/// Inline settings card on `/setup` allowing the owner to switch POS business
/// mode (guarded when a shift or table is open) and clear seeded sample data.
class SetupModeSwitcherCard extends StatefulWidget {
  const new({
    required this.posState,
    required this.onRequestSwitchMode,
    required this.onRequestClearSamples,
    required this.onGoShift,
    required this.onGoTables,
    this.isSaving = false,
    super.key,
  });

  final PosState posState;
  final void Function(BusinessType next, {required bool useTables})
  onRequestSwitchMode;
  final VoidCallback onRequestClearSamples;
  final VoidCallback onGoShift;
  final VoidCallback onGoTables;
  final bool isSaving;

  @override
  State<SetupModeSwitcherCard> createState() => _SetupModeSwitcherCardState();
}

class _SetupModeSwitcherCardState extends State<SetupModeSwitcherCard> {
  late BusinessType _selected = widget.posState.shop.businessType;

  @override
  void didUpdateWidget(covariant SetupModeSwitcherCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldShop = oldWidget.posState.shop;
    final newShop = widget.posState.shop;
    if (oldShop.businessType != newShop.businessType) {
      _selected = newShop.businessType;
    }
  }

  bool get _hasChanges {
    final shop = widget.posState.shop;
    if (_selected != shop.businessType) return true;
    if (_selected == BusinessType.generalPos && shop.generalPosUseTables) {
      return true;
    }
    return false;
  }

  String _guardText({
    required bool hasOpenShift,
    required int openTablesCount,
  }) {
    if (hasOpenShift && openTablesCount > 0) {
      return 'ไม่สามารถเปลี่ยนโหมดได้ขณะนี้: มีกะเปิดอยู่และมีโต๊ะเปิดอยู่ '
          '$openTablesCount โต๊ะ กรุณาปิดโต๊ะและปิดกะก่อนเปลี่ยนรูปแบบร้าน';
    }
    if (hasOpenShift) {
      return 'ไม่สามารถเปลี่ยนโหมดได้ขณะนี้: มีกะเปิดอยู่ '
          'กรุณาปิดกะก่อนเปลี่ยนรูปแบบร้าน';
    }
    return 'ไม่สามารถเปลี่ยนโหมดได้ขณะนี้: มีโต๊ะเปิดอยู่ '
        '$openTablesCount โต๊ะ '
        'กรุณาปิดโต๊ะทั้งหมดก่อนเปลี่ยนรูปแบบร้าน';
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final s = widget.posState;
    final hasOpenShift = openShiftOf(s) != null;
    final openTablesCount = s.openTables.length;
    final isLocked = hasOpenShift || openTablesCount > 0;

    final samplePackages = s.packages.where((p) => p.isSample).length;
    final sampleAddons = s.addons.where((a) => a.isSample).length;
    final sampleTables = s.tables.where((tb) => tb.isSample).length;
    final sampleQrItems = s.qrMenuItems.where((m) => m.isSample).length;
    final sampleTotal =
        samplePackages + sampleAddons + sampleTables + sampleQrItems;

    return SetupCard(
      key: const ValueKey('setup-mode-switcher-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'รูปแบบร้านค้า (POS Mode)',
                      style: tt.titleMedium?.copyWith(
                        color: t.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppDimensions.spaceHalf),
                    Text(
                      'ปรับหน้าขายและเมนูนำทางให้เหมาะกับร้านของคุณ '
                      'โดยไม่ลบข้อมูลเมนู โต๊ะ หรือบิลเดิม',
                      style: tt.bodySmall?.copyWith(color: t.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppDimensions.space3),
              Btn(
                key: const ValueKey('setup-mode-apply-btn'),
                label: 'บันทึกการเปลี่ยนโหมด',
                kind: BtnKind.primary,
                icon: 'check',
                loading: widget.isSaving,
                disabled: isLocked || widget.isSaving || !_hasChanges,
                onPressed: () =>
                    widget.onRequestSwitchMode(_selected, useTables: false),
              ),
            ],
          ),
          if (isLocked) ...[
            const SizedBox(height: AppDimensions.space3),
            Container(
              key: const ValueKey('setup-mode-guard-banner'),
              padding: const EdgeInsets.all(AppDimensions.space3),
              decoration: BoxDecoration(
                color: t.dangerSoft,
                borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                border: Border.all(color: t.danger),
              ),
              child: Wrap(
                spacing: AppDimensions.space2,
                runSpacing: AppDimensions.space2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppIcon('alert', color: t.dangerInk),
                      const SizedBox(width: AppDimensions.space2),
                      Flexible(
                        child: Text(
                          _guardText(
                            hasOpenShift: hasOpenShift,
                            openTablesCount: openTablesCount,
                          ),
                          style: tt.bodySmall?.copyWith(
                            color: t.dangerInk,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (openTablesCount > 0)
                    Btn(
                      key: const ValueKey('setup-mode-go-tables-btn'),
                      label: 'ไปหน้าโต๊ะ',
                      size: BtnSize.sm,
                      onPressed: widget.onGoTables,
                    ),
                  if (hasOpenShift)
                    Btn(
                      key: const ValueKey('setup-mode-go-shift-btn'),
                      label: 'ไปปิดกะ',
                      size: BtnSize.sm,
                      onPressed: widget.onGoShift,
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppDimensions.space3),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCol = constraints.maxWidth >= 640;
              if (!twoCol) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < _kModes.length; i++) ...[
                      if (i > 0) const SizedBox(height: AppDimensions.space2),
                      _modeOptionCard(context, _kModes[i], isLocked: isLocked),
                    ],
                  ],
                );
              }
              return Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _modeOptionCard(
                          context,
                          _kModes[0],
                          isLocked: isLocked,
                        ),
                      ),
                      const SizedBox(width: AppDimensions.space2_5),
                      Expanded(
                        child: _modeOptionCard(
                          context,
                          _kModes[1],
                          isLocked: isLocked,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDimensions.space2_5),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _modeOptionCard(
                          context,
                          _kModes[2],
                          isLocked: isLocked,
                        ),
                      ),
                      const SizedBox(width: AppDimensions.space2_5),
                      Expanded(
                        child: _modeOptionCard(
                          context,
                          _kModes[3],
                          isLocked: isLocked,
                        ),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
          if (_selected == BusinessType.generalPos) ...[
            const SizedBox(height: AppDimensions.space3),
            Container(
              key: const ValueKey('setup-general-tables-info-note'),
              padding: const EdgeInsets.all(AppDimensions.space3),
              decoration: BoxDecoration(
                color: t.surface2,
                borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                border: Border.all(color: t.line),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppIcon('alert', size: AppDimensions.iconSm, color: t.muted),
                  const SizedBox(width: AppDimensions.space2),
                  Expanded(
                    child: Text(
                      'โหมดผังโต๊ะสำหรับร้านอาหารตามสั่งจะเปิดให้ใช้งานเมื่อรองรับโต๊ะไม่ผูกแพ็กเกจบุฟเฟต์ (ขณะนี้ขายผ่านหน้าขายด่วน /pos)',
                      style: tt.bodySmall?.copyWith(color: t.muted),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (sampleTotal > 0) ...[
            const SizedBox(height: AppDimensions.space4),
            Container(
              padding: const EdgeInsets.all(AppDimensions.space3),
              decoration: BoxDecoration(
                color: t.surface2,
                borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                border: Border.all(color: t.line),
              ),
              child: Wrap(
                spacing: AppDimensions.space3,
                runSpacing: AppDimensions.space2,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'ข้อมูลตัวอย่างในร้าน ($sampleTotal รายการ)',
                        style: tt.titleSmall?.copyWith(
                          color: t.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppDimensions.spaceHalf),
                      Text(
                        _sampleSummary(
                          samplePackages,
                          sampleAddons,
                          sampleTables,
                          sampleQrItems,
                        ),
                        style: tt.bodySmall?.copyWith(color: t.muted),
                      ),
                    ],
                  ),
                  Btn(
                    key: const ValueKey('setup-clear-sample-btn'),
                    label: 'ล้างข้อมูลตัวอย่าง',
                    icon: 'trash',
                    kind: BtnKind.danger,
                    size: BtnSize.sm,
                    disabled: widget.isSaving,
                    onPressed: widget.onRequestClearSamples,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _sampleSummary(int pkg, int addons, int tables, int qrItems) {
    final parts = <String>[
      if (pkg > 0) 'แพ็กเกจ $pkg รายการ',
      if (addons > 0) 'เมนู/สินค้า $addons รายการ',
      if (tables > 0) 'โต๊ะ $tables โต๊ะ',
      if (qrItems > 0) '$qrItems เมนู QR',
    ];
    return parts.join(' · ');
  }

  Widget _modeOptionCard(
    BuildContext context,
    _ModeOption opt, {
    required bool isLocked,
  }) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final selected = _selected == opt.type;
    final current = widget.posState.shop.businessType == opt.type;
    final radius = BorderRadius.circular(AppDimensions.radiusMd);

    return Opacity(
      opacity: isLocked ? 0.65 : 1,
      child: Material(
        color: selected ? t.primarySoft : t.surface,
        borderRadius: radius,
        child: InkWell(
          key: ValueKey('setup-mode-card-${opt.type.code}'),
          borderRadius: radius,
          onTap: isLocked || widget.isSaving
              ? null
              : () => setState(() => _selected = opt.type),
          child: Container(
            padding: const EdgeInsets.all(AppDimensions.space3),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: selected ? t.primary : t.line,
                width: selected
                    ? AppDimensions.borderThick
                    : AppDimensions.borderThin,
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: AppDimensions.avatarSm / 2 + 4,
                  backgroundColor: selected ? t.primary : t.surface2,
                  child: AppIcon(
                    opt.icon,
                    size: AppDimensions.iconSm,
                    color: selected ? t.onPrimary : t.muted,
                  ),
                ),
                const SizedBox(width: AppDimensions.space2_5),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: AppDimensions.space1_5,
                        runSpacing: AppDimensions.space1,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            opt.title,
                            style: tt.titleSmall?.copyWith(
                              color: selected ? t.primaryInk : t.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (current)
                            const Pill(
                              tone: PillTone.green,
                              child: Text('ใช้งานอยู่'),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppDimensions.spaceHalf),
                      Text(
                        opt.desc,
                        style: tt.bodySmall?.copyWith(color: t.muted),
                      ),
                    ],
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
