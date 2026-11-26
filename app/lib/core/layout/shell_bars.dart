import 'package:app/core/printer/printer_status_button.dart';
import 'package:app/core/sync/sync_widgets.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/roles.dart';
import 'package:app/domain/shop_mode_profile.dart';
import 'package:flutter/material.dart';

/// Unified top header bar for `AppShell` (`64px` at height `<= 820`, `72px` at
/// `1366x1024`, `52px` on mobile).
class ShellHeaderBar extends StatefulWidget {
  const new({
    required this.height,
    required this.isMobile,
    required this.staffName,
    required this.isShiftOpen,
    required this.actions,
    required this.onOpenDrawer,
    super.key,
    this.horizontalPadding,
    this.pageTitle = 'โต๊ะและขาย',
    this.titleWidget,
    this.searchQuery = '',
    this.searchPlaceholder = 'ค้นหา',
    this.onSearchChanged,
  });

  final double height;
  final double? horizontalPadding;
  final bool isMobile;
  final bool isShiftOpen;
  final String staffName;
  final String pageTitle;
  final String searchQuery;
  final String searchPlaceholder;
  final List<Widget> actions;
  final VoidCallback onOpenDrawer;
  final Widget? titleWidget;
  final ValueChanged<String>? onSearchChanged;

  @override
  State<ShellHeaderBar> createState() => _ShellHeaderBarState();
}

class _ShellHeaderBarState extends State<ShellHeaderBar> {
  bool _mobileSearchOpen = false;

  @override
  void didUpdateWidget(covariant ShellHeaderBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onSearchChanged == null) _mobileSearchOpen = false;
  }

  Widget _buildSearchBox() => SearchBox(
    value: widget.searchQuery,
    placeholder: widget.searchPlaceholder,
    onChanged: widget.onSearchChanged!,
  );

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final topInset = MediaQuery.paddingOf(context).top;
    final screenW = MediaQuery.sizeOf(context).width;
    final hPad =
        widget.horizontalPadding ??
        (widget.isMobile ? 12 : AppDimensions.pagePadding(screenW));
    final hasSearch = widget.onSearchChanged != null;
    final titleNode =
        widget.titleWidget ??
        Text(
          widget.pageTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: (widget.isMobile ? tt.titleMedium : tt.headlineMedium)
              ?.copyWith(color: t.ink, fontWeight: FontWeight.w700),
        );
    final menuBtn = Btn(
      key: const ValueKey('shell-menu-btn'),
      icon: 'sidebar',
      semanticLabel: 'เปิดเมนู',
      onPressed: widget.onOpenDrawer,
    );

    return LayoutBuilder(
      builder: (context, c) {
        final maxW = c.maxWidth.isFinite ? c.maxWidth : screenW;
        final twoRows =
            !widget.isMobile &&
            maxW < 980 &&
            (hasSearch || widget.actions.length > 1);
        final userChip = StaffShiftChip(
          key: const ValueKey('shell-user-btn'),
          staffName: widget.staffName,
          isShiftOpen: widget.isShiftOpen,
          compact: widget.isMobile || maxW < 640,
          onTap: widget.onOpenDrawer,
        );
        final printerChip = PrinterStatusButton(
          compact: widget.isMobile || maxW < 640,
        );
        final syncChip = SyncStatusButton(
          compact: widget.isMobile || maxW < 640,
        );
        return Container(
          key: const ValueKey('shell-header'),
          height: twoRows ? null : widget.height + topInset,
          padding: EdgeInsets.fromLTRB(
            hPad,
            topInset + (twoRows ? 10 : 0),
            hPad,
            twoRows ? 10 : 0,
          ),
          decoration: BoxDecoration(
            color: t.surface,
            border: Border(bottom: BorderSide(color: t.line)),
          ),
          child: twoRows
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        menuBtn,
                        const SizedBox(width: 12),
                        Expanded(child: titleNode),
                        const SizedBox(width: 12),
                        printerChip,
                        syncChip,
                        userChip,
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (hasSearch)
                          Expanded(child: _buildSearchBox())
                        else
                          const Spacer(),
                        for (final a in widget.actions) ...[
                          const SizedBox(width: 8),
                          a,
                        ],
                      ],
                    ),
                  ],
                )
              : Row(
                  children: [
                    menuBtn,
                    if (widget.isMobile) ...[
                      const SizedBox(width: 8),
                      if (_mobileSearchOpen && hasSearch)
                        Expanded(child: _buildSearchBox())
                      else
                        Expanded(child: titleNode),
                      if (hasSearch) ...[
                        const SizedBox(width: 4),
                        Btn(
                          key: const ValueKey('shell-mobile-search-btn'),
                          kind: BtnKind.ghost,
                          icon: _mobileSearchOpen ? 'x' : 'search',
                          semanticLabel: _mobileSearchOpen
                              ? 'ปิดค้นหา'
                              : 'ค้นหา',
                          onPressed: () {
                            if (_mobileSearchOpen) {
                              widget.onSearchChanged?.call('');
                            }
                            setState(
                              () => _mobileSearchOpen = !_mobileSearchOpen,
                            );
                          },
                        ),
                        if (!_mobileSearchOpen) const SizedBox(width: 4),
                      ],
                    ] else ...[
                      const SizedBox(width: 12),
                      Expanded(child: titleNode),
                      const SizedBox(width: 12),
                      if (hasSearch) ...[
                        SizedBox(width: 240, child: _buildSearchBox()),
                        const SizedBox(width: 10),
                      ],
                      for (final a in widget.actions) ...[
                        a,
                        const SizedBox(width: 10),
                      ],
                    ],
                    printerChip,
                    syncChip,
                    userChip,
                  ],
                ),
        );
      },
    );
  }
}

/// Provides the desktop `ShellHeaderBar` builder to split-screen views.
class ShellDesktopHeaderScope extends InheritedWidget {
  const new({required this.headerBuilder, required super.child, super.key});
  final Widget Function({Widget? titleWidget, List<Widget> extraActions})
  headerBuilder;
  static ShellDesktopHeaderScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellDesktopHeaderScope>();
  @override
  bool updateShouldNotify(ShellDesktopHeaderScope oldWidget) => true;
}

/// Mobile bottom navigation bar (`<= 760px`: 4 items + "เพิ่มเติม").
class MobileBottomNavBar extends StatelessWidget {
  const new({
    required this.allowedViews,
    required this.activeViewId,
    required this.onSelectView,
    required this.onOpenMore,
    super.key,
    this.modeProfile,
    this.badges = const <String, int>{},
  });
  final List<AppViewSpec> allowedViews;
  final String activeViewId;
  final ValueChanged<String> onSelectView;
  final VoidCallback onOpenMore;
  final ShopModeProfile? modeProfile;
  final Map<String, int> badges;

  Widget _item(BuildContext context, AppViewSpec? v, bool moreSel) {
    final t = context.tokens;
    final sel = v != null ? v.id == activeViewId : moreSel;
    final rad = BorderRadius.circular(AppDimensions.radiusMd);
    final fg = sel ? t.onPrimary : t.sideInk;
    final badgeCount = v != null ? (badges[v.id] ?? 0) : 0;
    return Expanded(
      child: Material(
        key: ValueKey('bottom-nav-${v?.id ?? "more"}'),
        color: sel ? t.primary : t.side.withValues(alpha: 0),
        borderRadius: rad,
        child: InkWell(
          onTap: v != null ? () => onSelectView(v.id) : onOpenMore,
          borderRadius: rad,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    AppIcon(
                      v?.icon ?? 'menu',
                      size: AppDimensions.iconLg,
                      color: fg,
                    ),
                    if (v != null && badgeCount > 0)
                      Positioned(
                        right: -10,
                        top: -6,
                        child: Container(
                          key: ValueKey('bottom-nav-badge-${v.id}'),
                          constraints: const BoxConstraints(
                            minWidth: 18,
                            minHeight: 18,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: sel ? t.onPrimary : t.danger,
                            borderRadius: BorderRadius.circular(
                              AppDimensions.radiusPill,
                            ),
                            border: Border.all(
                              color: sel ? t.primary : t.side,
                              width: 1.5,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            badgeCount > 99 ? '99+' : '$badgeCount',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: sel ? t.primary : AppRawTokens.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  height: 1.1,
                                  fontFeatures: const <FontFeature>[
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  v?.label ?? 'เพิ่มเติม',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: sel ? t.onPrimary : t.sideInkStrong,
                    fontSize: AppDimensions.fsXs,
                    fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final visible = modeProfile == null
        ? allowedViews
        : allowedViews.where((v) => modeProfile!.isViewEnabled(v.id)).toList();
    final keep = visible.length > 5 ? 4 : visible.length;
    final moreSel =
        visible.length > keep &&
        visible.skip(keep).any((v) => v.id == activeViewId);
    return Container(
      key: const ValueKey('shell-bottom-nav'),
      padding: const EdgeInsets.all(AppDimensions.space1),
      decoration: BoxDecoration(
        color: t.side,
        border: Border(top: BorderSide(color: t.sideLine)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            for (final v in visible.take(keep)) _item(context, v, false),
            if (visible.length > keep) _item(context, null, moreSel),
          ],
        ),
      ),
    );
  }
}
