import 'package:app/core/data/web_storage.dart';
import 'package:app/core/printer/printer_hub_modal.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/app_icon.dart';
import 'package:app/core/widgets/btn.dart';
import 'package:app/domain/domain.dart';
import 'package:flutter/material.dart';

const String _kSkipPrinterStorageKey = 'keptoh-setup-guide-skip-printer';

class _SetupStepItem {
  const new({
    required this.index,
    required this.label,
    required this.done,
    required this.onTap,
    this.trailingAction,
  });

  final int index;
  final String label;
  final bool done;
  final VoidCallback onTap;
  final Widget? trailingAction;
}

/// Non-blocking collapsible onboarding checklist card shown inline at the top
/// of primary POS landing screens until dismissed or all 4 steps are completed.
class SetupGuideCard extends StatefulWidget {
  const new({
    required this.posState,
    required this.onGoShopSetup,
    required this.onGoMenuSetup,
    required this.onOpenShiftOrSell,
    required this.onDismiss,
    this.margin = const EdgeInsets.only(bottom: AppDimensions.space4),
    this.initiallyExpanded,
    super.key,
  });

  final PosState posState;
  final VoidCallback onGoShopSetup;
  final VoidCallback onGoMenuSetup;
  final VoidCallback onOpenShiftOrSell;
  final VoidCallback onDismiss;
  final EdgeInsetsGeometry margin;
  final bool? initiallyExpanded;

  static bool? _skipPrinterMemory;

  /// Resets the persisted printer-skip flag for deterministic widget tests.
  @visibleForTesting
  static void resetSkipPrinterForTest() {
    _skipPrinterMemory = null;
    removeWebLocalStorage(_kSkipPrinterStorageKey);
  }

  @override
  State<SetupGuideCard> createState() => _SetupGuideCardState();
}

class _SetupGuideCardState extends State<SetupGuideCard> {
  bool? _userExpanded;
  late bool _printerSkipped;

  @override
  void initState() {
    super.initState();
    _printerSkipped = _readPrinterSkipped();
  }

  bool _readPrinterSkipped() {
    final cached = SetupGuideCard._skipPrinterMemory;
    if (cached != null) return cached;
    final stored = readWebLocalStorage(_kSkipPrinterStorageKey) == '1';
    SetupGuideCard._skipPrinterMemory = stored;
    return stored;
  }

  void _skipPrinterStep() {
    SetupGuideCard._skipPrinterMemory = true;
    writeWebLocalStorage(_kSkipPrinterStorageKey, '1');
    setState(() => _printerSkipped = true);
  }

  @override
  Widget build(BuildContext context) {
    final shop = widget.posState.shop;
    if (shop.setupGuideDismissed) return const SizedBox.shrink();

    final hub = PrinterHub.instance;
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        final profile = ShopModeProfile.fromShop(shop);
        final isBuffetQr = shop.businessType == BusinessType.buffetQr;
        final step1Done =
            shop.name.trim().isNotEmpty && shop.promptpay.trim().isNotEmpty;
        final step2Done = isBuffetQr
            ? (widget.posState.packages.any((p) => !p.isSample) ||
                  widget.posState.qrMenuItems.any((m) => !m.isSample))
            : profile.useBuffetPackages
            ? widget.posState.packages.any((p) => !p.isSample)
            : widget.posState.addons.any((a) => !a.isSample);
        final step3Done = hub.isReadyToPrint || _printerSkipped;
        final step4Done =
            openShiftOf(widget.posState) != null ||
            widget.posState.sales.isNotEmpty;

        final steps = <_SetupStepItem>[
          _SetupStepItem(
            index: 1,
            label: 'ตั้งชื่อร้าน & เบอร์พร้อมเพย์',
            done: step1Done,
            onTap: widget.onGoShopSetup,
          ),
          _SetupStepItem(
            index: 2,
            label: isBuffetQr
                ? 'เพิ่มแพ็กเกจหรือเมนู QR จริงของร้าน'
                : profile.useBuffetPackages
                ? 'ตรวจหรือเพิ่มแพ็กเกจบุฟเฟต์และเมนู'
                : 'ตรวจหรือเพิ่มเมนูเครื่องดื่ม/สินค้าของร้าน',
            done: step2Done,
            onTap: widget.onGoMenuSetup,
          ),
          _SetupStepItem(
            index: 3,
            label: !hub.isReadyToPrint && _printerSkipped
                ? 'ข้ามแล้ว (ไม่ใช้เครื่องพิมพ์)'
                : 'เชื่อมต่อเครื่องพิมพ์ใบเสร็จ (ข้ามได้)',
            done: step3Done,
            onTap: () => showPrinterHubModal(context, shop: shop),
            trailingAction: !hub.isReadyToPrint && !_printerSkipped
                ? Btn(
                    key: const ValueKey('setup-guide-skip-printer-btn'),
                    label: 'ข้ามขั้นนี้',
                    kind: BtnKind.ghost,
                    size: BtnSize.sm,
                    onPressed: _skipPrinterStep,
                  )
                : null,
          ),
          _SetupStepItem(
            index: 4,
            label: 'เปิดกะและลองขายบิลแรก',
            done: step4Done,
            onTap: widget.onOpenShiftOrSell,
          ),
        ];

        final completedCount = steps.where((s) => s.done).length;
        if (completedCount >= steps.length) return const SizedBox.shrink();

        final t = context.tokens;
        final tt = Theme.of(context).textTheme;

        return LayoutBuilder(
          builder: (context, constraints) {
            final availWidth = constraints.hasBoundedWidth
                ? constraints.maxWidth
                : MediaQuery.sizeOf(context).width;
            final expanded =
                _userExpanded ??
                widget.initiallyExpanded ??
                (availWidth >= 640 && !profile.useQuickCounterPos);

            if (!expanded) {
              return _buildCompactBar(
                context,
                t: t,
                tt: tt,
                completedCount: completedCount,
                totalSteps: steps.length,
              );
            }

            return Container(
              key: const ValueKey('setup-guide-card'),
              margin: widget.margin,
              padding: const EdgeInsets.all(AppDimensions.space4),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(AppDimensions.r),
                border: Border.all(color: t.line),
                boxShadow: t.shadows,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'เริ่มต้นใช้งานร้านของคุณ ($completedCount/4)',
                              style: tt.titleMedium?.copyWith(
                                color: t.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: AppDimensions.space2),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                AppDimensions.radiusXs,
                              ),
                              child: LinearProgressIndicator(
                                value: completedCount / steps.length,
                                minHeight: 6,
                                backgroundColor: t.surface2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  t.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppDimensions.space3),
                      Btn(
                        key: const ValueKey('setup-guide-toggle-btn'),
                        label: 'ย่อ',
                        size: BtnSize.sm,
                        onPressed: () => setState(() => _userExpanded = false),
                      ),
                      const SizedBox(width: AppDimensions.space2),
                      Btn(
                        key: const ValueKey('setup-guide-dismiss-btn'),
                        label: 'ซ่อน',
                        kind: BtnKind.ghost,
                        size: BtnSize.sm,
                        onPressed: widget.onDismiss,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDimensions.space3),
                  for (var i = 0; i < steps.length; i++) ...[
                    if (i > 0) const SizedBox(height: AppDimensions.space1_5),
                    _buildStepRow(context, steps[i]),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildCompactBar(
    BuildContext context, {
    required AppTokens t,
    required TextTheme tt,
    required int completedCount,
    required int totalSteps,
  }) {
    final radius = BorderRadius.circular(AppDimensions.r);
    return Container(
      key: const ValueKey('setup-guide-card'),
      margin: widget.margin,
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: radius,
        border: Border.all(color: t.line),
        boxShadow: t.shadows,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          key: const ValueKey('setup-guide-compact-bar'),
          borderRadius: radius,
          onTap: () => setState(() => _userExpanded = true),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space3,
              vertical: AppDimensions.space2,
            ),
            child: Row(
              children: [
                AppIcon('setup', size: AppDimensions.iconSm, color: t.primary),
                const SizedBox(width: AppDimensions.space2),
                Expanded(
                  child: Text(
                    'ตั้งค่าร้านเริ่มต้น ($completedCount/$totalSteps)',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodyMedium?.copyWith(
                      color: t.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: AppDimensions.space2),
                SizedBox(
                  width: 48,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppDimensions.radiusXs),
                    child: LinearProgressIndicator(
                      value: completedCount / totalSteps,
                      minHeight: 6,
                      backgroundColor: t.surface2,
                      valueColor: AlwaysStoppedAnimation<Color>(t.primary),
                    ),
                  ),
                ),
                const SizedBox(width: AppDimensions.space1_5),
                Btn(
                  key: const ValueKey('setup-guide-toggle-btn'),
                  icon: 'chevron',
                  kind: BtnKind.ghost,
                  size: BtnSize.sm,
                  semanticLabel: 'ขยายรายการตั้งค่าร้าน',
                  onPressed: () => setState(() => _userExpanded = true),
                ),
                Btn(
                  key: const ValueKey('setup-guide-dismiss-btn'),
                  icon: 'x',
                  kind: BtnKind.ghost,
                  size: BtnSize.sm,
                  semanticLabel: 'ซ่อนรายการตั้งค่าร้าน',
                  onPressed: widget.onDismiss,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStepRow(BuildContext context, _SetupStepItem step) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppDimensions.radiusSm);

    return Material(
      color: step.done ? t.successSoft : t.surface2,
      borderRadius: radius,
      child: InkWell(
        key: ValueKey('setup-guide-step-${step.index}'),
        borderRadius: radius,
        onTap: step.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimensions.space3,
            vertical: AppDimensions.space2,
          ),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: step.done ? t.success : t.surface,
                  border: Border.all(color: step.done ? t.success : t.line),
                ),
                child: step.done
                    ? AppIcon(
                        'check',
                        key: ValueKey('setup-guide-step-${step.index}-done'),
                        size: 14,
                        color: t.onPrimary,
                      )
                    : Text(
                        '${step.index}',
                        style: tt.labelSmall?.copyWith(
                          color: t.muted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
              const SizedBox(width: AppDimensions.space2_5),
              Expanded(
                child: Text(
                  step.label,
                  style: tt.bodyMedium?.copyWith(
                    color: step.done ? t.successInk : t.ink,
                    fontWeight: step.done ? FontWeight.w500 : FontWeight.w600,
                    decoration: step.done
                        ? TextDecoration.lineThrough
                        : TextDecoration.none,
                  ),
                ),
              ),
              if (step.trailingAction != null) ...[
                const SizedBox(width: AppDimensions.space2),
                step.trailingAction!,
              ],
              const SizedBox(width: AppDimensions.space1),
              AppIcon(
                'forward',
                size: AppDimensions.iconSm,
                color: step.done ? t.successInk : t.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
