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
  late bool _useTables = widget.posState.shop.generalPosUseTables;

  @override
  void didUpdateWidget(covariant SetupModeSwitcherCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldShop = oldWidget.posState.shop;
    final newShop = widget.posState.shop;
    if (oldShop.businessType != newShop.businessType ||
        oldShop.generalPosUseTables != newShop.generalPosUseTables) {
      _selected = newShop.businessType;
      _useTables = newShop.generalPosUseTables;
    }
  }

  bool get _hasChanges {
    final shop = widget.posState.shop;
    if (_selected != shop.businessType) return true;
    if (_selected == BusinessType.generalPos &&
        _useTables != shop.generalPosUseTables) {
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
                onPressed: () => widget.onRequestSwitchMode(
                  _selected,
                  useTables:
                      _selected == BusinessType.generalPos && _useTables,
                ),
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
              padding: const EdgeInsets.all(AppDimensions.space3),
              decoration: BoxDecoration(
                color: t.surface2,
                borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
                border: Border.all(color: t.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppSwitch(
                    key: const ValueKey('setup-general-use-tables-switch'),
                    value: _useTables,
                    label:
                        'เปิดใช้งานผังโต๊ะสำหรับร้านนั่งทาน '
                        '(ไม่ต้องผูกแพ็กเกจบุฟเฟต์)',
                    onChanged: isLocked || widget.isSaving
                        ? null
                        : (v) => setState(() => _useTables = v),
                  ),
                  const SizedBox(height: AppDimensions.space1_5),
                  Text(
                    'เมื่อเปิดจะแสดงเมนู โต๊ะ และหน้าสั่งอาหารรายโต๊ะ '
                    'ควบคู่กับหน้าขายด่วน (/pos) — '
                    'หากปิดจะใช้เฉพาะหน้าขายด่วนที่เคาน์เตอร์',
                    style: tt.bodySmall?.copyWith(color: t.muted),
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

/// Ready-to-sell business template import card on `/setup`, supporting
/// template selection and selective section toggles (`isSample = false`,
/// `cost = 0`).
class SetupTemplateImportCard extends StatefulWidget {
  const new({
    required this.posState,
    required this.onImportTemplate,
    this.isSaving = false,
    super.key,
  });

  final PosState posState;
  final Future<Map<String, int>?> Function({
    required BusinessType businessType,
    required bool includeAddons,
    required bool includePackages,
    required bool includeTables,
    required bool includeQrMenu,
  })
  onImportTemplate;
  final bool isSaving;

  @override
  State<SetupTemplateImportCard> createState() =>
      _SetupTemplateImportCardState();
}

class _SetupTemplateImportCardState extends State<SetupTemplateImportCard> {
  late BusinessType _templateType = widget.posState.shop.businessType;
  bool _includeAddons = true;
  bool _includePackages = true;
  bool _includeQrMenu = true;
  late bool _includeTables = widget.posState.tables.isEmpty;
  bool _importing = false;
  Map<String, int>? _lastResult;

  @override
  void didUpdateWidget(covariant SetupTemplateImportCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldShopType = oldWidget.posState.shop.businessType;
    final newShopType = widget.posState.shop.businessType;
    if (oldShopType != newShopType) {
      _templateType = newShopType;
      _includeAddons = true;
      _includePackages = true;
      _includeQrMenu = true;
      _includeTables = widget.posState.tables.isEmpty;
      _lastResult = null;
    } else if (oldWidget.posState.tables.isEmpty !=
            widget.posState.tables.isEmpty &&
        _lastResult == null) {
      _includeTables = widget.posState.tables.isEmpty;
    }
  }

  bool get _isBuffet =>
      _templateType == BusinessType.buffetClassic ||
      _templateType == BusinessType.buffetQr;

  bool get _supportsTables =>
      _isBuffet ||
      (_templateType == BusinessType.generalPos &&
          widget.posState.shop.generalPosUseTables);

  bool get _hasAnySelected =>
      _includeAddons ||
      (_isBuffet && _includePackages) ||
      (_supportsTables && _includeTables) ||
      (_templateType == BusinessType.buffetQr && _includeQrMenu);

  void _selectTemplate(BusinessType type) {
    setState(() {
      _templateType = type;
      _includeAddons = true;
      _includePackages = true;
      _includeQrMenu = true;
      _includeTables = widget.posState.tables.isEmpty;
      _lastResult = null;
    });
  }

  Future<void> _handleImport() async {
    setState(() => _importing = true);
    try {
      final res = await widget.onImportTemplate(
        businessType: _templateType,
        includeAddons: _includeAddons,
        includePackages: _isBuffet && _includePackages,
        includeTables: _supportsTables && _includeTables,
        includeQrMenu: _templateType == BusinessType.buffetQr && _includeQrMenu,
      );
      if (mounted && res != null) {
        setState(() {
          _lastResult = res;
          _includeTables = widget.posState.tables.isEmpty;
        });
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Widget _sectionCheckbox(
    BuildContext context, {
    required Key checkboxKey,
    required bool value,
    required ValueChanged<bool> onChanged,
    required String label,
  }) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final busy = widget.isSaving || _importing;
    return InkWell(
      borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
      onTap: busy ? null : () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppDimensions.spaceHalf),
        child: Row(
          children: [
            Checkbox(
              key: checkboxKey,
              value: value,
              onChanged: busy ? null : (v) => onChanged(v ?? false),
            ),
            Expanded(
              child: Text(label, style: tt.bodyMedium?.copyWith(color: t.ink)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final busy = widget.isSaving || _importing;
    final currentShopType = widget.posState.shop.businessType;
    final existingTablesCount = widget.posState.tables.length;
    final addonsCount = _isBuffet ? 3 : 8;

    final addedCount = _lastResult == null
        ? 0
        : (_lastResult!['packages'] ?? 0) +
              (_lastResult!['addons'] ?? 0) +
              (_lastResult!['tables'] ?? 0) +
              (_lastResult!['qr_menu_items'] ?? 0);

    return SetupCard(
      key: const ValueKey('setup-template-import-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppDimensions.space3,
            runSpacing: AppDimensions.space2,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'นำเข้าชุดเมนูสำเร็จรูป (พร้อมขาย)',
                      style: tt.titleMedium?.copyWith(
                        color: t.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppDimensions.spaceHalf),
                    Text(
                      'เลือกชุดเมนูพร้อมรูปภาพและตัวเลือกเสริมเพื่อใช้งานทันที '
                      'รายการที่มีชื่อซ้ำอยู่แล้วจะถูกข้ามให้อัตโนมัติ',
                      style: tt.bodySmall?.copyWith(color: t.muted),
                    ),
                  ],
                ),
              ),
              Btn(
                key: const ValueKey('setup-template-import-btn'),
                label: 'นำเข้าชุดเมนูที่เลือก',
                kind: BtnKind.primary,
                icon: 'plus',
                loading: _importing,
                disabled: busy || !_hasAnySelected,
                onPressed: _handleImport,
              ),
            ],
          ),
          const SizedBox(height: AppDimensions.space3),
          Wrap(
            spacing: AppDimensions.space2,
            runSpacing: AppDimensions.space2,
            children: [
              for (final opt in _kModes)
                _templateChip(
                  context,
                  opt,
                  selected: _templateType == opt.type,
                  isCurrentShopMode: currentShopType == opt.type,
                  disabled: busy,
                ),
            ],
          ),
          const SizedBox(height: AppDimensions.space3),
          Container(
            padding: const EdgeInsets.all(AppDimensions.space3),
            decoration: BoxDecoration(
              color: t.surface2,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              border: Border.all(color: t.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'เลือกส่วนที่ต้องการนำเข้า',
                  style: tt.labelLarge?.copyWith(
                    color: t.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppDimensions.space1),
                _sectionCheckbox(
                  context,
                  checkboxKey: const ValueKey('setup-template-include-addons'),
                  value: _includeAddons,
                  onChanged: (v) => setState(() => _includeAddons = v),
                  label: 'เมนู/สินค้า ($addonsCount รายการ)',
                ),
                if (_isBuffet)
                  _sectionCheckbox(
                    context,
                    checkboxKey: const ValueKey(
                      'setup-template-include-packages',
                    ),
                    value: _includePackages,
                    onChanged: (v) => setState(() => _includePackages = v),
                    label: 'แพ็กเกจบุฟเฟต์ (2 แพ็กเกจ)',
                  ),
                if (_templateType == BusinessType.buffetQr)
                  _sectionCheckbox(
                    context,
                    checkboxKey: const ValueKey('setup-template-include-qr'),
                    value: _includeQrMenu,
                    onChanged: (v) => setState(() => _includeQrMenu = v),
                    label: 'เมนูสั่งผ่าน QR (12 รายการ)',
                  ),
                if (_supportsTables)
                  _sectionCheckbox(
                    context,
                    checkboxKey: const ValueKey(
                      'setup-template-include-tables',
                    ),
                    value: _includeTables,
                    onChanged: (v) => setState(() => _includeTables = v),
                    label: existingTablesCount == 0
                        ? 'โต๊ะ T01–T08 (8 โต๊ะ)'
                        : 'โต๊ะ T01–T08 (8 โต๊ะ · ร้านมีโต๊ะอยู่แล้ว '
                              '$existingTablesCount โต๊ะ)',
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppDimensions.space2_5),
          Container(
            key: const ValueKey('setup-template-cost-note'),
            padding: const EdgeInsets.all(AppDimensions.space2_5),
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
                    'สินค้าที่นำเข้าจะตั้งต้นทุนเป็น 0฿ '
                    'เพื่อให้กรอกต้นทุนจริงก่อนดูกำไรสุทธิ',
                    style: tt.bodySmall?.copyWith(color: t.muted),
                  ),
                ),
              ],
            ),
          ),
          if (_lastResult != null) ...[
            const SizedBox(height: AppDimensions.space2_5),
            Container(
              key: const ValueKey('setup-template-import-result'),
              padding: const EdgeInsets.all(AppDimensions.space3),
              decoration: BoxDecoration(
                color: addedCount > 0 ? t.successSoft : t.surface2,
                borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                border: Border.all(color: addedCount > 0 ? t.success : t.line),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppIcon(
                    addedCount > 0 ? 'check' : 'alert',
                    size: AppDimensions.iconSm,
                    color: addedCount > 0 ? t.successInk : t.muted,
                  ),
                  const SizedBox(width: AppDimensions.space2),
                  Expanded(
                    child: Text(
                      formatTemplateImportSummary(_lastResult!),
                      style: tt.bodySmall?.copyWith(
                        color: addedCount > 0 ? t.successInk : t.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _templateChip(
    BuildContext context,
    _ModeOption opt, {
    required bool selected,
    required bool isCurrentShopMode,
    required bool disabled,
  }) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppDimensions.radiusMd);
    return Material(
      color: selected ? t.primarySoft : t.surface,
      borderRadius: radius,
      child: InkWell(
        key: ValueKey('setup-template-type-${opt.type.code}'),
        borderRadius: radius,
        onTap: disabled ? null : () => _selectTemplate(opt.type),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space3,
            vertical: AppDimensions.space2,
          ),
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
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(
                opt.icon,
                size: AppDimensions.iconSm,
                color: selected ? t.primaryInk : t.muted,
              ),
              const SizedBox(width: AppDimensions.space1_5),
              Flexible(
                child: Text(
                  opt.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelLarge?.copyWith(
                    color: selected ? t.primaryInk : t.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (isCurrentShopMode) ...[
                const SizedBox(width: AppDimensions.space1_5),
                const Pill(tone: PillTone.green, child: Text('โหมดร้าน')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
