import 'dart:async';

import 'package:app/core/media/menu_item_image.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/pos/presentation/cubit/quick_pos_cubit.dart';
import 'package:app/features/pos/presentation/widgets/modifier_picker_modal.dart';
import 'package:app/features/pos/presentation/widgets/pos_cart_panel.dart';
import 'package:app/features/pos/presentation/widgets/pos_checkout_modal.dart';
import 'package:app/features/pos/presentation/widgets/pos_success_modal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

export 'package:app/features/pos/presentation/cubit/quick_pos_cubit.dart';

/// Quick Counter POS screen (`/pos`) for drink stalls, cafes, and counter-sale
/// shops with responsive single-hand mobile and 2-column tablet layouts.
class PosPage extends StatelessWidget {
  const new({
    super.key,
    this.repo,
    this.onRequestOpenShift,
    this.onGoSetup,
    this.setupGuide,
    this.now,
  });

  final PosRepository? repo;
  final VoidCallback? onRequestOpenShift;
  final VoidCallback? onGoSetup;
  final Widget? setupGuide;
  final DateTime? now;

  T? _maybe<T>(BuildContext context) {
    try {
      return context.read<T>();
    } on Object {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = _maybe<QuickPosCubit>(context);
    if (existing != null) {
      return _PosView(
        onRequestOpenShift: onRequestOpenShift,
        onGoSetup: onGoSetup,
        setupGuide: setupGuide,
      );
    }
    final resolvedRepo = repo ?? _maybe<PosRepository>(context);
    if (resolvedRepo == null) {
      return const Center(
        key: ValueKey('quick-pos-page'),
        child: Empty(
          title: 'ขายหน้าร้าน',
          text: 'กำลังเตรียมข้อมูลหน้าร้าน...',
        ),
      );
    }
    return BlocProvider<QuickPosCubit>(
      key: ValueKey<PosRepository>(resolvedRepo),
      create: (_) => QuickPosCubit(resolvedRepo, now: now),
      child: _PosView(
        onRequestOpenShift: onRequestOpenShift,
        onGoSetup: onGoSetup,
        setupGuide: setupGuide,
      ),
    );
  }
}

class _PosView extends StatefulWidget {
  const new({this.onRequestOpenShift, this.onGoSetup, this.setupGuide});

  final VoidCallback? onRequestOpenShift;
  final VoidCallback? onGoSetup;
  final Widget? setupGuide;

  @override
  State<_PosView> createState() => _PosViewState();
}

class _PosViewState extends State<_PosView> {
  late final FocusNode _searchFocus;

  @override
  void initState() {
    super.initState();
    _searchFocus = FocusNode();
  }

  @override
  void dispose() {
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _onTapProduct(
    BuildContext context,
    QuickPosCubit cubit,
    AddonItem addon,
  ) async {
    if (addon.modifierGroups.isNotEmpty) {
      final result = await showModifierPickerModal(
        context,
        addon,
        businessType: cubit.state.posState.shop.businessType,
      );
      if (result != null) {
        cubit.addItem(
          addon,
          modifiers: result.modifiers,
          qty: result.qty,
          note: result.note,
        );
      }
      return;
    }
    cubit.addItem(addon);
  }

  Future<void> _onEditCartItem(
    BuildContext context,
    QuickPosCubit cubit,
    int index,
  ) async {
    final state = cubit.state;
    if (index < 0 || index >= state.cart.length) return;
    final line = state.cart[index];
    final addon = state.posState.addons
        .where((a) => a.id == line.addonId)
        .firstOrNull;
    if (addon == null) return;
    final result = await showModifierPickerModal(
      context,
      addon,
      initialModifiers: line.modifiers,
      initialQty: line.qty,
      initialNote: line.note,
      isEditMode: true,
      businessType: state.posState.shop.businessType,
    );
    if (result != null) {
      cubit.updateCartItem(
        index,
        modifiers: result.modifiers,
        qty: result.qty,
        note: result.note,
      );
    }
  }

  void _onClearCart(BuildContext context, QuickPosCubit cubit) {
    final prevCount = cubit.state.itemCount;
    final snap = cubit.clearCart();
    if (prevCount < 2 || snap.cart.isEmpty) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text('ล้างตะกร้าแล้ว ($prevCount รายการ)'),
          action: SnackBarAction(
            label: 'เลิกทำ',
            onPressed: () => cubit.restoreCart(snap),
          ),
        ),
      );
  }

  Future<void> _onSubmitSearch(
    BuildContext context,
    QuickPosCubit cubit,
    QuickPosState state,
    String raw,
  ) async {
    final code = raw.trim();
    if (code.isEmpty) return;
    AddonItem? matched;
    for (final a in state.posState.addons) {
      if (a.active && a.barcode.trim().isNotEmpty && a.barcode.trim() == code) {
        matched = a;
        break;
      }
    }
    if (matched == null) {
      cubit.setSearchQuery('');
      showAppToast(context, 'ไม่พบสินค้าบาร์โค้ด $code');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
      return;
    }
    cubit.setSearchQuery('');
    await _onTapProduct(context, cubit, matched);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  Future<void> _openCheckout(BuildContext context, QuickPosCubit cubit) async {
    await showPosCheckoutModal(
      context,
      cubit: cubit,
      onGoSetup: widget.onGoSetup,
    );
  }

  Future<void> _openMobileCartSheet(
    BuildContext context,
    QuickPosCubit cubit,
  ) async {
    final maxH = MediaQuery.sizeOf(context).height * 0.85;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => BlocBuilder<QuickPosCubit, QuickPosState>(
        bloc: cubit,
        builder: (ctx, state) => SafeArea(
          top: false,
          child: Container(
            key: const ValueKey('pos-mobile-cart-sheet'),
            height: maxH,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: ctx.tokens.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppDimensions.radiusLg),
              ),
              border: Border.all(color: ctx.tokens.line),
            ),
            child: PosCartPanel(
              state: state,
              isBottomSheet: true,
              onUpdateQty: cubit.updateCartQty,
              onRemoveItem: cubit.removeCartItem,
              onEditItem: (idx) => unawaited(_onEditCartItem(ctx, cubit, idx)),
              onEditNote: cubit.updateCartNote,
              onClearCart: () => _onClearCart(context, cubit),
              onDiscountChanged: cubit.setDiscountBaht,
              onDiscountModeChanged: cubit.setDiscountMode,
              onDiscountPercentChanged: cubit.setDiscountPercent,
              onApplyPresetPercent: cubit.applyPresetPercent,
              onCheckout: () {
                Navigator.of(sheetCtx).pop();
                unawaited(_openCheckout(context, cubit));
              },
            ),
          ),
        ),
      ),
    );
  }

  static bool _catalogShouldRebuild(QuickPosState prev, QuickPosState curr) {
    if (!identical(prev.posState, curr.posState)) return true;
    if (prev.searchQuery != curr.searchQuery) return true;
    if (prev.selectedCategory != curr.selectedCategory) return true;
    if (prev.hasOpenShift != curr.hasOpenShift) return true;
    final prevQty = prev.cartQtyByAddonId;
    final currQty = curr.cartQtyByAddonId;
    if (prevQty.length != currQty.length) return true;
    for (final entry in currQty.entries) {
      if (prevQty[entry.key] != entry.value) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<QuickPosCubit>();
    final t = context.tokens;

    Widget buildCatalog({required bool isWide}) =>
        BlocBuilder<QuickPosCubit, QuickPosState>(
          buildWhen: _catalogShouldRebuild,
          builder: (context, state) =>
              _buildCatalogColumn(context, cubit, state, isWide: isWide),
        );

    return Stack(
      key: const ValueKey('quick-pos-page'),
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 820;
            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: buildCatalog(isWide: true)),
                  SizedBox(
                    width: AppDimensions.posCartWidth(constraints.maxWidth),
                    child: BlocBuilder<QuickPosCubit, QuickPosState>(
                      builder: (context, state) => PosCartPanel(
                        state: state,
                        onUpdateQty: cubit.updateCartQty,
                        onRemoveItem: cubit.removeCartItem,
                        onEditItem: (idx) =>
                            unawaited(_onEditCartItem(context, cubit, idx)),
                        onEditNote: cubit.updateCartNote,
                        onClearCart: () => _onClearCart(context, cubit),
                        onDiscountChanged: cubit.setDiscountBaht,
                        onDiscountModeChanged: cubit.setDiscountMode,
                        onDiscountPercentChanged: cubit.setDiscountPercent,
                        onApplyPresetPercent: cubit.applyPresetPercent,
                        onCheckout: () => _openCheckout(context, cubit),
                      ),
                    ),
                  ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: buildCatalog(isWide: false)),
                BlocBuilder<QuickPosCubit, QuickPosState>(
                  builder: (context, state) => _MobileCartBar(
                    state: state,
                    onOpenCart: () => _openMobileCartSheet(context, cubit),
                    onCheckout: () => _openCheckout(context, cubit),
                  ),
                ),
              ],
            );
          },
        ),
        BlocSelector<QuickPosCubit, QuickPosState, (ShopConfig, BillRecord?)>(
          selector: (s) => (s.posState.shop, s.lastCompletedBill),
          builder: (context, tuple) {
            final (shop, bill) = tuple;
            if (bill == null) return const SizedBox.shrink();
            return Positioned.fill(
              child: Material(
                color: t.scrim,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(AppDimensions.space4),
                    child: PosSuccessModal(
                      shop: shop,
                      bill: bill,
                      onNextBill: cubit.dismissCompletedBill,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildCatalogColumn(
    BuildContext context,
    QuickPosCubit cubit,
    QuickPosState state, {
    required bool isWide,
  }) {
    final addons = state.filteredAddons;
    final categories = state.categories;
    final cartQtyMap = state.cartQtyByAddonId;
    final pad = isWide ? AppDimensions.space5 : AppDimensions.space3;
    final guideWidget =
        widget.setupGuide ??
        SetupGuideCard(
          posState: state.posState,
          margin: const EdgeInsets.only(bottom: AppDimensions.space3),
          onGoShopSetup: () {
            if (widget.onGoSetup != null) {
              widget.onGoSetup!();
            } else {
              GoRouter.maybeOf(context)?.go('/setup');
            }
          },
          onGoMenuSetup: () {
            if (widget.onGoSetup != null) {
              widget.onGoSetup!();
            } else {
              GoRouter.maybeOf(context)?.go('/setup');
            }
          },
          onOpenShiftOrSell: () {
            if (widget.onRequestOpenShift != null) {
              widget.onRequestOpenShift!();
            } else {
              GoRouter.maybeOf(context)?.go('/shift');
            }
          },
          onDismiss: cubit.dismissSetupGuide,
        );

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad, pad, pad, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                guideWidget,
                if (widget.setupGuide != null)
                  const SizedBox(height: AppDimensions.space3),
                if (!state.hasOpenShift) ...[
                  _ShiftClosedBanner(
                    onRequestOpenShift: widget.onRequestOpenShift,
                  ),
                  const SizedBox(height: AppDimensions.space3),
                ],
                AppTextInput(
                  key: const ValueKey('pos-search-input'),
                  value: state.searchQuery,
                  focusNode: _searchFocus,
                  textInputAction: TextInputAction.search,
                  placeholder: 'ค้นหาเมนู หรือสแกนบาร์โค้ด...',
                  onChanged: cubit.setSearchQuery,
                  onSubmitted: (raw) =>
                      unawaited(_onSubmitSearch(context, cubit, state, raw)),
                ),
                const SizedBox(height: AppDimensions.space2_5),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _CategoryChip(
                        key: const ValueKey('pos-cat-all'),
                        label: 'ทั้งหมด',
                        selected: state.selectedCategory == 'all',
                        onTap: () => cubit.setCategory('all'),
                      ),
                      for (final cat in categories) ...[
                        const SizedBox(width: AppDimensions.space2),
                        _CategoryChip(
                          key: ValueKey('pos-cat-$cat'),
                          label: cat,
                          selected: state.selectedCategory == cat,
                          onTap: () => cubit.setCategory(cat),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppDimensions.space3),
              ],
            ),
          ),
        ),
        if (addons.isEmpty)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, pad),
            sliver: const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Empty(
                  title: 'ไม่พบสินค้า',
                  text: 'ลองเปลี่ยนคำค้นหาหรือเพิ่มสินค้าในหน้าตั้งค่า',
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, pad),
            sliver: SliverGrid(
              gridDelegate: isWide
                  ? const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 210,
                      mainAxisExtent: 196,
                      crossAxisSpacing: AppDimensions.space3,
                      mainAxisSpacing: AppDimensions.space3,
                    )
                  : const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisExtent: 178,
                      crossAxisSpacing: AppDimensions.space2_5,
                      mainAxisSpacing: AppDimensions.space2_5,
                    ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final addon = addons[index];
                return _ProductCard(
                  addon: addon,
                  cartQty: cartQtyMap[addon.id] ?? 0,
                  imageHeight: isWide ? 112 : 96,
                  onTap: () => _onTapProduct(context, cubit, addon),
                );
              }, childCount: addons.length),
            ),
          ),
      ],
    );
  }
}

class _ShiftClosedBanner extends StatelessWidget {
  const new({this.onRequestOpenShift});

  final VoidCallback? onRequestOpenShift;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Container(
      key: const ValueKey('pos-shift-closed-banner'),
      padding: const EdgeInsets.all(AppDimensions.space3_5),
      decoration: BoxDecoration(
        color: t.dangerSoft,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        border: Border.all(color: t.danger),
      ),
      child: Wrap(
        spacing: AppDimensions.space3,
        runSpacing: AppDimensions.space2,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon('alert', color: t.danger),
              const SizedBox(width: AppDimensions.space2),
              Flexible(
                child: Text(
                  'ยังไม่เปิดกะ กรุณาเปิดกะก่อนเริ่มขาย',
                  style: tt.bodyMedium?.copyWith(
                    color: t.dangerInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          Btn(
            key: const ValueKey('pos-open-shift-btn'),
            kind: BtnKind.primary,
            icon: 'clock',
            label: 'เปิดกะเพื่อเริ่มขาย',
            onPressed: onRequestOpenShift,
          ),
        ],
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const new({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: selected ? t.primary : t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(color: selected ? t.primary : t.line),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppDimensions.tap),
          child: Center(
            widthFactor: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space3_5,
                vertical: AppDimensions.space2,
              ),
              child: Text(
                label,
                style: tt.bodySmall?.copyWith(
                  color: selected ? t.onPrimary : t.ink,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const new({
    required this.addon,
    required this.cartQty,
    required this.imageHeight,
    required this.onTap,
  });

  final AddonItem addon;
  final int cartQty;
  final double imageHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final inCart = cartQty > 0;

    return Material(
      key: ValueKey('pos-product-${addon.id}'),
      clipBehavior: Clip.antiAlias,
      color: t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(
          color: inCart ? t.primary : t.line,
          width: inCart ? AppDimensions.borderBold : AppDimensions.borderThin,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: imageHeight,
              width: double.infinity,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(AppDimensions.radiusMd),
                      ),
                      child: MenuItemImage(
                        imageUrl: addon.imageUrl,
                        category: addon.category,
                        name: addon.name,
                        width: double.infinity,
                        height: imageHeight,
                        borderRadius: 0,
                      ),
                    ),
                  ),
                  if (addon.isSample)
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Pill(
                        key: ValueKey('pos-sample-badge-${addon.id}'),
                        label: 'ตัวอย่าง',
                        tone: PillTone.orange,
                      ),
                    ),
                  if (inCart)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Container(
                        key: ValueKey('pos-cart-badge-${addon.id}'),
                        constraints: const BoxConstraints(
                          minWidth: 26,
                          minHeight: 26,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        decoration: BoxDecoration(
                          color: t.primary,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '$cartQty',
                          style: tt.labelSmall?.copyWith(
                            color: t.onPrimary,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const <FontFeature>[
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (addon.stockMode == 'tracked' && addon.stock <= 0)
                    const Positioned(
                      right: 6,
                      top: 6,
                      child: Pill(label: 'สต็อก 0', tone: PillTone.red),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      addon.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyMedium?.copyWith(
                        color: t.ink,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            bahtSmart(addon.price),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.titleMedium?.copyWith(
                              color: t.primaryInk,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: inCart ? t.primary : t.primarySoft,
                            borderRadius: BorderRadius.circular(
                              AppDimensions.radiusSm,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: AppIcon(
                            'plus',
                            size: AppDimensions.iconXs,
                            color: inCart ? t.onPrimary : t.primaryInk,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileCartBar extends StatelessWidget {
  const new({
    required this.state,
    required this.onOpenCart,
    required this.onCheckout,
  });

  final QuickPosState state;
  final VoidCallback onOpenCart;
  final VoidCallback onCheckout;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final calc = state.calc;
    final canCheckout =
        state.cart.isNotEmpty && state.hasOpenShift && !state.isSubmitting;

    return Container(
      key: const ValueKey('pos-mobile-cart-bar'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space3,
        vertical: AppDimensions.space2_5,
      ),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(top: BorderSide(color: t.line)),
        boxShadow: t.shadows,
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: const ValueKey('pos-mobile-open-cart-btn'),
              onTap: onOpenCart,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppDimensions.tap),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: AppDimensions.space1,
                  ),
                  child: Row(
                    children: [
                      Pill(
                        label: '${state.itemCount}',
                        tone: state.itemCount > 0
                            ? PillTone.orange
                            : PillTone.neutral,
                      ),
                      const SizedBox(width: AppDimensions.space2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'ตะกร้าสินค้า',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.labelSmall?.copyWith(color: t.muted),
                            ),
                            Text(
                              bahtSmart(calc.total),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.titleMedium?.copyWith(
                                color: t.ink,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppDimensions.space2),
          Btn(
            key: const ValueKey('pos-mobile-checkout-btn'),
            kind: BtnKind.primary,
            size: BtnSize.lg,
            disabled: !canCheckout,
            loading: state.isSubmitting,
            label: 'คิดเงิน',
            onPressed: canCheckout ? onCheckout : null,
          ),
        ],
      ),
    );
  }
}
