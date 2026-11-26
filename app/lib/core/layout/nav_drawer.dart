import 'package:app/core/layout/nav_panel_sections.dart';
import 'package:app/core/theme/app_theme.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/roles.dart';
import 'package:app/domain/shop_mode_profile.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

export 'package:app/core/layout/nav_panel_sections.dart';

/// Slide-over navigation panel content (`NavPanel` in `prototype/index.html`
/// & Figma `design/figma/cashier_sidebar.png`).
class NavPanel extends StatelessWidget {
  const new({
    required this.activeViewId,
    required this.staffName,
    required this.staffRole,
    required this.onSelectView,
    super.key,
    this.shiftOpenTimeText,
    this.shiftStaffName,
    this.onClose,
    this.onShiftAction,
    this.onLogout,
    this.seesCosts = true,
    this.modeProfile,
    this.badges = const <String, int>{},
  });

  final String activeViewId;
  final String staffName;
  final String staffRole;
  final ValueChanged<String> onSelectView;
  final String? shiftOpenTimeText;
  final String? shiftStaffName;
  final VoidCallback? onClose;
  final VoidCallback? onShiftAction;
  final VoidCallback? onLogout;

  /// False hides the cost views (see `allowedViewsFor`).
  final bool seesCosts;

  /// Active shop mode profile; defaults to classic buffet when omitted.
  final ShopModeProfile? modeProfile;

  /// Optional per-view numeric badges keyed by view ID (e.g. `'kitchen'`).
  final Map<String, int> badges;

  ThemeCubit? _maybeThemeCubit(BuildContext context) {
    try {
      return context.watch<ThemeCubit>();
    } on Object {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final baseId = activeViewId.split('/').first;
    final views = allowedViewsFor(
      staffRole,
      seesCosts: seesCosts,
      modeProfile: modeProfile,
    );
    final isOpen = shiftOpenTimeText != null;
    final themeCubit = _maybeThemeCubit(context);
    final compactH = MediaQuery.sizeOf(context).height < 840;
    final gap = compactH ? AppDimensions.space2_5 : AppDimensions.space4;

    return Container(
      width: AppDimensions.drawerW,
      height: double.infinity,
      decoration: BoxDecoration(
        color: t.side,
        border: Border(right: BorderSide(color: t.sideLine)),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: AppDimensions.space4,
        vertical: compactH ? AppDimensions.space3 : AppDimensions.space5,
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildBrandRow(t, tt),
            SizedBox(height: gap),
            NavUserAndShiftCard(
              staffName: staffName,
              staffRole: staffRole,
              isOpen: isOpen,
              shiftOpenTimeText: shiftOpenTimeText,
              onShiftPressed: onShiftAction ?? () => onSelectView('shift'),
            ),
            SizedBox(height: gap),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final v in views)
                      NavItemTile(
                        id: v.id,
                        icon: v.icon,
                        label: v.label,
                        selected: v.id == baseId,
                        badgeCount: badges[v.id] ?? 0,
                        onTap: () => onSelectView(v.id),
                      ),
                    if (kDebugMode)
                      NavItemTile(
                        id: 'dev/components',
                        icon: 'grid',
                        label: 'Components (dev)',
                        selected: activeViewId == 'dev/components',
                        onTap: () => onSelectView('dev/components'),
                      ),
                  ],
                ),
              ),
            ),
            if (themeCubit != null) ...[
              const SizedBox(height: AppDimensions.space2),
              NavThemeShortcut(cubit: themeCubit),
            ],
            SizedBox(
              height: compactH ? AppDimensions.space1_5 : AppDimensions.space3,
            ),
            NavLogoutButton(onLogout: onLogout),
          ],
        ),
      ),
    );
  }

  Widget _buildBrandRow(AppTokens t, TextTheme tt) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Row(
        children: [
          const BrandLogo(),
          const SizedBox(width: AppDimensions.space3),
          Text(
            'KepToh POS',
            style: tt.displaySmall?.copyWith(color: t.sideInkStrong),
          ),
        ],
      ),
      if (onClose != null)
        Btn(
          kind: BtnKind.ghost,
          icon: 'sidebar',
          semanticLabel: 'ปิดเมนู',
          onPressed: onClose,
        ),
    ],
  );
}
