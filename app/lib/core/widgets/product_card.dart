import 'package:app/core/media/menu_item_image.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/app_icon.dart';
import 'package:app/core/widgets/pill.dart';
import 'package:flutter/material.dart';

/// Product / menu card with image or placeholder (`ProductCard` per Figma
/// `design/figma/cashier.png`). Never embeds the Figma burger photos.
/// Selected state uses an orange border with normal card/image background in
/// both light and dark modes.
class ProductCard extends StatelessWidget {
  const new({
    required this.name,
    required this.price,
    super.key,
    this.category,
    this.imageUrl = '',
    this.subtitle,
    this.stock,
    this.icon,
    this.iconData,
    this.imageHeight,
    this.trailingFooter,
    this.showCategoryPill = true,
    this.selected = false,
    this.onTap,
  });

  final String name;
  final int price;
  final String? category;
  final String imageUrl;
  final String? subtitle;
  final int? stock;
  final String? icon;
  final IconData? iconData;
  final double? imageHeight;
  final Widget? trailingFooter;
  final bool showCategoryPill;
  final bool selected;
  final VoidCallback? onTap;

  List<Widget> _buildDetailChildren(AppTokens tokens, TextTheme textTheme) => [
    Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: textTheme.bodyMedium?.copyWith(
        color: tokens.ink,
        fontWeight: FontWeight.w600,
      ),
    ),
    if (subtitle != null && subtitle!.isNotEmpty) ...[
      const SizedBox(height: AppDimensions.spaceHalf),
      Text(
        subtitle!,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textTheme.labelSmall?.copyWith(
          color: tokens.muted,
          fontSize: AppDimensions.fsXs,
        ),
      ),
    ],
    const SizedBox(height: AppDimensions.space1_5),
    ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppDimensions.btnSmH),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (showCategoryPill &&
              trailingFooter == null &&
              category != null &&
              category!.isNotEmpty)
            Flexible(
              child: Pill(label: category, tone: PillTone.orange),
            ),
          Text(
            baht(price),
            style: textTheme.titleLarge?.copyWith(
              color: selected ? tokens.primary : tokens.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          ?trailingFooter,
        ],
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final textTheme = Theme.of(context).textTheme;
    final outOfStock = stock != null && stock! <= 0;
    final resolvedIcon = icon ?? AppIcons.forCategory(category);
    final boxHeight = imageHeight ?? AppDimensions.productCardImgH;
    final hasImage = imageUrl.trim().isNotEmpty;
    final detailChildren = _buildDetailChildren(tokens, textTheme);

    return Opacity(
      opacity: outOfStock ? 0.5 : 1,
      child: Material(
        clipBehavior: hasImage ? Clip.antiAlias : Clip.none,
        color: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
          side: BorderSide(
            color: selected ? tokens.primary : tokens.line,
            width: selected
                ? AppDimensions.borderBold
                : AppDimensions.borderThin,
          ),
        ),
        child: InkWell(
          onTap: outOfStock ? null : onTap,
          borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
          child: hasImage
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: boxHeight,
                      width: double.infinity,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: ClipRRect(
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(AppDimensions.radiusMd),
                              ),
                              child: MenuItemImage(
                                imageUrl: imageUrl,
                                category: category ?? '',
                                name: name,
                                width: double.infinity,
                                height: boxHeight,
                                borderRadius: 0,
                              ),
                            ),
                          ),
                          if (stock != null)
                            Positioned(
                              right: AppDimensions.space2,
                              top: AppDimensions.space2,
                              child: Pill(
                                label: outOfStock ? 'หมด' : 'เหลือ $stock',
                                tone: outOfStock
                                    ? PillTone.red
                                    : PillTone.neutral,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(AppDimensions.space3),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: detailChildren,
                      ),
                    ),
                  ],
                )
              : Padding(
                  padding: const EdgeInsets.all(AppDimensions.space3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        height: boxHeight,
                        decoration: BoxDecoration(
                          color: tokens.surface2,
                          borderRadius: BorderRadius.circular(
                            AppDimensions.radiusSm,
                          ),
                        ),
                        child: Stack(
                          children: [
                            Center(
                              child: iconData != null
                                  ? Icon(
                                      iconData,
                                      size: AppDimensions.icon2xl,
                                      color: selected
                                          ? tokens.primary
                                          : tokens.muted,
                                    )
                                  : AppIcon(
                                      resolvedIcon,
                                      size: AppDimensions.icon2xl,
                                      color: selected
                                          ? tokens.primary
                                          : tokens.muted,
                                    ),
                            ),
                            if (stock != null)
                              Positioned(
                                right: AppDimensions.space2,
                                top: AppDimensions.space2,
                                child: Pill(
                                  label: outOfStock ? 'หมด' : 'เหลือ $stock',
                                  tone: outOfStock
                                      ? PillTone.red
                                      : PillTone.neutral,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppDimensions.space2),
                      ...detailChildren,
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
