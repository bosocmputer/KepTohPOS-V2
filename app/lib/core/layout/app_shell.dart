import 'package:app/core/layout/nav_drawer.dart';
import 'package:app/core/layout/shell_bars.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

export 'package:app/core/layout/nav_drawer.dart';
export 'package:app/core/layout/shell_bars.dart';

/// Responsive application shell (`AppShell` in Section 1 & 4 of
/// `docs/llms/flutter-plan.md`):
/// - `>= 761`: Header `88px` + slide-over Sidebar `365px` with dark backdrop.
/// - `<= 760`: Compact Header + Bottom navigation bar (4 items + "เพิ่มเติม").
class AppShell extends StatefulWidget {
  const new({
    required this.activeViewId,
    required this.onNavigate,
    required this.child,
    super.key,
    this.pageTitle = 'โต๊ะและขาย',
    this.shopName = 'ร้านหมูกระทะ เก็บโต๊ะ',
    this.dateKey = '2026-11-04',
    this.staffName = 'พี่ต้อม (เจ้าของร้าน)',
    this.staffRole = 'owner',
    this.seesCosts = true,
    this.modeProfile,
    this.posState,
    this.shiftOpenTimeText = '09:00',
    this.shiftStaffName = 'พี่ต้อม (เจ้าของร้าน)',
    this.initialDrawerOpen = false,
    this.delegateDesktopHeader = false,
    this.headerActions = const <Widget>[],
    this.searchQuery = '',
    this.searchPlaceholder = 'ค้นหา',
    this.onSearchChanged,
    this.onShiftAction,
    this.onLogout,
  });

  final String activeViewId;
  final ValueChanged<String> onNavigate;
  final Widget child;
  final String pageTitle;
  final String shopName;
  final String dateKey;
  final String staffName;
  final String staffRole;

  /// False for a manager the owner has not allowed to see costs.
  final bool seesCosts;

  /// Active shop mode profile; defaults to classic buffet when omitted.
  final ShopModeProfile? modeProfile;

  /// Optional live [PosState] snapshot (overrides ambient [PosRepository]).
  final PosState? posState;
  final String? shiftOpenTimeText;
  final String? shiftStaffName;
  final bool initialDrawerOpen;
  final bool delegateDesktopHeader;
  final List<Widget> headerActions;
  final String searchQuery;
  final String searchPlaceholder;
  final ValueChanged<String>? onSearchChanged;
  final VoidCallback? onShiftAction;
  final VoidCallback? onLogout;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late bool _drawerOpen;

  @override
  void initState() {
    super.initState();
    _drawerOpen = widget.initialDrawerOpen;
  }

  void _handleSelectView(String viewId) {
    setState(() => _drawerOpen = false);
    widget.onNavigate(viewId);
  }

  PosRepository? _maybeRepo(BuildContext context) {
    try {
      return context.read<PosRepository>();
    } on Object {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.posState != null) {
      return _buildWithState(context, widget.posState);
    }
    final repo = _maybeRepo(context);
    if (repo == null) {
      return _buildWithState(context, null);
    }
    return StreamBuilder<PosState>(
      stream: repo.stream,
      initialData: repo.state,
      builder: (context, snapshot) =>
          _buildWithState(context, snapshot.data ?? repo.state),
    );
  }

  Widget _buildWithState(BuildContext context, PosState? posState) {
    final tokens = context.tokens;
    final effectiveMode =
        widget.modeProfile ??
        (posState != null
            ? ShopModeProfile.fromShop(posState.shop)
            : ShopModeProfile.forType(BusinessType.buffetClassic));
    final kitchenBadgeCount = effectiveMode.useQrSelfOrder && posState != null
        ? posState.qrOrders.where((o) => o.status == 'pending').length +
              posState.qrServiceRequests.where((r) => r.status == 'open').length
        : 0;
    final navBadges = kitchenBadgeCount > 0
        ? <String, int>{'kitchen': kitchenBadgeCount}
        : const <String, int>{};
    final allowedViews = allowedViewsFor(
      widget.staffRole,
      seesCosts: widget.seesCosts,
      modeProfile: effectiveMode,
    );
    final hasAccess =
        widget.activeViewId == 'dev/components' ||
        canAccessViewIdFor(
          widget.staffRole,
          widget.activeViewId,
          seesCosts: widget.seesCosts,
          modeProfile: effectiveMode,
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenW = constraints.maxWidth;
        final screenH = constraints.maxHeight;
        final isMobile = screenW <= AppDimensions.mobileBp;
        final headerHeight = AppDimensions.topbarHeight(screenW, screenH);
        final pagePad = isMobile
            ? AppDimensions.space3
            : AppDimensions.pagePadding(screenW);
        final delegateHeader =
            !isMobile && widget.delegateDesktopHeader && hasAccess;

        ShellHeaderBar buildHeader({
          Widget? titleWidget,
          List<Widget> extraActions = const [],
        }) => ShellHeaderBar(
          height: headerHeight,
          isMobile: isMobile,
          horizontalPadding: pagePad,
          pageTitle: widget.pageTitle,
          titleWidget: titleWidget,
          staffName: widget.staffName,
          isShiftOpen: widget.shiftOpenTimeText != null,
          actions: <Widget>[...extraActions, ...widget.headerActions],
          searchQuery: widget.searchQuery,
          searchPlaceholder: widget.searchPlaceholder,
          onSearchChanged: widget.onSearchChanged,
          onOpenDrawer: () => setState(() => _drawerOpen = true),
        );

        final defaultViewId = effectiveMode.defaultRoute.startsWith('/')
            ? effectiveMode.defaultRoute.substring(1)
            : effectiveMode.defaultRoute;

        return Scaffold(
          backgroundColor: tokens.bg,
          body: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!delegateHeader) buildHeader(),
                  Expanded(
                    child: hasAccess
                        ? (delegateHeader
                              ? ShellDesktopHeaderScope(
                                  headerBuilder: buildHeader,
                                  child: widget.child,
                                )
                              : SafeArea(
                                  top: false,
                                  bottom: !isMobile,
                                  child: widget.child,
                                ))
                        : SafeArea(
                            top: false,
                            bottom: !isMobile,
                            child: Padding(
                              padding: EdgeInsets.all(pagePad),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: tokens.surface,
                                  borderRadius: BorderRadius.circular(
                                    AppDimensions.r,
                                  ),
                                  border: Border.all(color: tokens.line),
                                ),
                                child: Empty(
                                  title: 'ไม่มีสิทธิ์เข้าหน้านี้',
                                  text:
                                      '${kRoles[widget.staffRole] ?? ""}'
                                      ' เข้าหน้านี้ไม่ได้',
                                  action: Btn(
                                    label: effectiveMode.useTables
                                        ? 'กลับหน้าโต๊ะ'
                                        : 'กลับหน้าขายหน้าร้าน',
                                    kind: BtnKind.primary,
                                    onPressed: () =>
                                        _handleSelectView(defaultViewId),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                  if (isMobile)
                    MobileBottomNavBar(
                      allowedViews: allowedViews,
                      activeViewId: widget.activeViewId.split('/').first,
                      modeProfile: effectiveMode,
                      badges: navBadges,
                      onSelectView: _handleSelectView,
                      onOpenMore: () => setState(() => _drawerOpen = true),
                    ),
                ],
              ),
              if (_drawerOpen)
                NavDrawer(
                  onClose: () => setState(() => _drawerOpen = false),
                  panel: NavPanel(
                    activeViewId: widget.activeViewId,
                    staffName: widget.staffName,
                    staffRole: widget.staffRole,
                    seesCosts: widget.seesCosts,
                    modeProfile: effectiveMode,
                    badges: navBadges,
                    shiftOpenTimeText: widget.shiftOpenTimeText,
                    shiftStaffName: widget.shiftStaffName,
                    onSelectView: _handleSelectView,
                    onClose: () => setState(() => _drawerOpen = false),
                    onShiftAction: widget.onShiftAction,
                    onLogout: widget.onLogout,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Overlay slide-over drawer (`365px` width + dark scrim backdrop per Figma).
class NavDrawer extends StatelessWidget {
  const new({required this.panel, required this.onClose, super.key});

  final NavPanel panel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            key: const ValueKey('drawer-scrim'),
            behavior: HitTestBehavior.opaque,
            onTap: onClose,
            child: ColoredBox(color: tokens.scrim),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: AppDimensions.drawerW),
            child: DecoratedBox(
              decoration: BoxDecoration(boxShadow: tokens.shadows),
              child: panel,
            ),
          ),
        ),
      ],
    );
  }
}
