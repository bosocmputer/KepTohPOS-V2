import 'package:app/core/printer/printer_hub_modal.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/app_icon.dart';
import 'package:app/core/widgets/btn.dart';
import 'package:app/domain/domain.dart';
import 'package:flutter/material.dart';

class _SetupStepItem {
  const new({
    required this.index,
    required this.label,
    required this.done,
    required this.onTap,
  });

  final int index;
  final String label;
  final bool done;
  final VoidCallback onTap;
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
    super.key,
  });

  final PosState posState;
  final VoidCallback onGoShopSetup;
  final VoidCallback onGoMenuSetup;
  final VoidCallback onOpenShiftOrSell;
  final VoidCallback onDismiss;
  final EdgeInsetsGeometry margin;

  @override
  State<SetupGuideCard> createState() => _SetupGuideCardState();
}

class _SetupGuideCardState extends State<SetupGuideCard> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final shop = widget.posState.shop;
    if (shop.setupGuideDismissed) return const SizedBox.shrink();

    final hub = PrinterHub.instance;
    return ListenableBuilder(
      listenable: hub,
      builder: (context, _) {
        final profile = ShopModeProfile.fromShop(shop);
        final step1Done =
            shop.name.trim().isNotEmpty && shop.promptpay.trim().isNotEmpty;
        final step2Done = profile.useBuffetPackages
            ? widget.posState.packages.any((p) => !p.isSample)
            : widget.posState.addons.any((a) => !a.isSample);
        final step3Done = hub.isReadyToPrint;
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
            label: profile.useBuffetPackages
                ? 'ตรวจหรือเพิ่มแพ็กเกจบุฟเฟต์และเมนู'
                : 'ตรวจหรือเพิ่มเมนูเครื่องดื่ม/สินค้าของร้าน',
            done: step2Done,
            onTap: widget.onGoMenuSetup,
          ),
          _SetupStepItem(
            index: 3,
            label: 'เชื่อมต่อเครื่องพิมพ์ใบเสร็จ (ข้ามได้)',
            done: step3Done,
            onTap: () => showPrinterHubModal(context, shop: shop),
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
                    label: _expanded ? 'ย่อ' : 'ขยาย',
                    size: BtnSize.sm,
                    onPressed: () => setState(() => _expanded = !_expanded),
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
              if (_expanded) ...[
                const SizedBox(height: AppDimensions.space3),
                for (var i = 0; i < steps.length; i++) ...[
                  if (i > 0) const SizedBox(height: AppDimensions.space1_5),
                  _buildStepRow(context, steps[i]),
                ],
              ],
            ],
          ),
        );
      },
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
