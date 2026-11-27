import 'dart:convert';
import 'dart:typed_data';

import 'package:app/core/theme/tokens.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';

/// Returns a category- and item-aware fallback [IconData] from [HugeIcons] so
/// menu cards without photos reflect drinks, coffee, desserts, meats, veggies,
/// or noodles rather than repeating a single generic icon.
IconData menuCategoryIcon(String category, [String name = '']) {
  final text = '${category.trim()} ${name.trim()}'.toLowerCase();
  if (text.contains('ขนมปัง') || text.contains('ปิ้ง')) {
    return HugeIcons.strokeRoundedBread01;
  }
  if (text.contains('ขนม') ||
      text.contains('ของหวาน') ||
      text.contains('บราวนี่') ||
      text.contains('เค้ก') ||
      text.contains('ไอศกรีม') ||
      text.contains('dessert') ||
      text.contains('cake')) {
    return HugeIcons.strokeRoundedIceCream01;
  }
  if (text.contains('กาแฟ') ||
      text.contains('อเมริกาโน่') ||
      text.contains('ลาเต้') ||
      text.contains('เอสเพรสโซ') ||
      text.contains('coffee') ||
      text.contains('latte')) {
    return HugeIcons.strokeRoundedCoffee01;
  }
  if (text.contains('ชา') ||
      text.contains('นม') ||
      text.contains('โกโก้') ||
      text.contains('โซดา') ||
      text.contains('เครื่องดื่ม') ||
      text.contains('น้ำแข็ง') ||
      text.contains('น้ำอัดลม') ||
      text.contains('น้ำเปล่า') ||
      text.contains('น้ำดื่ม') ||
      text.contains('รีฟิล') ||
      text.contains('drink') ||
      text.contains('tea')) {
    return HugeIcons.strokeRoundedSoftDrink01;
  }
  if (text.contains('เนื้อ') ||
      text.contains('หมู') ||
      text.contains('วัว') ||
      text.contains('เบคอน') ||
      text.contains('ซีฟู้ด') ||
      text.contains('ทะเล') ||
      text.contains('กุ้ง') ||
      text.contains('ปลาหมึก')) {
    return HugeIcons.strokeRoundedSteak;
  }
  if (text.contains('เส้น') || text.contains('ก๋วยเตี๋ยว')) {
    return HugeIcons.strokeRoundedNoodles;
  }
  if (text.contains('ผัก') || text.contains('เห็ด')) {
    return HugeIcons.strokeRoundedBroccoli;
  }
  return HugeIcons.strokeRoundedDish01;
}

/// Shared product / QR menu image thumbnail with graceful loading, `data:` URL
/// decoding, and category-aware fallback icon.
class MenuItemImage extends StatelessWidget {
  const new({
    required this.imageUrl,
    super.key,
    this.category = '',
    this.name = '',
    this.size = 64,
    this.width,
    this.height,
    this.borderRadius = AppDimensions.radiusMd,
    this.fit = BoxFit.cover,
  });

  final String imageUrl;
  final String category;
  final String name;
  final double size;
  final double? width;
  final double? height;
  final double borderRadius;
  final BoxFit fit;

  static const int _maxDataUrlCache = 64;
  static final Map<String, Uint8List> _dataUrlCache = <String, Uint8List>{};

  static Uint8List? _tryDecodeDataUrl(String url) {
    if (!url.startsWith('data:image/')) return null;
    final cached = _dataUrlCache.remove(url);
    if (cached != null) {
      _dataUrlCache[url] = cached;
      return cached;
    }
    final comma = url.indexOf(',');
    if (comma < 0) return null;
    final b64 = url.substring(comma + 1).trim();
    if (b64.isEmpty) return null;
    try {
      final bytes = base64Decode(b64);
      if (bytes.isEmpty) return null;
      if (_dataUrlCache.length >= _maxDataUrlCache) {
        _dataUrlCache.remove(_dataUrlCache.keys.first);
      }
      _dataUrlCache[url] = bytes;
      return bytes;
    } on Object {
      return null;
    }
  }

  Widget _placeholder(BuildContext context, double w, double h) {
    final t = context.tokens;
    final iconSize = (w < h ? w : h) * 0.44;
    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: t.surface2,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: t.line),
      ),
      alignment: Alignment.center,
      child: Icon(
        menuCategoryIcon(category, name),
        size: iconSize.clamp(16, 40),
        color: t.muted,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = width ?? size;
    final h = height ?? size;
    final trimmed = imageUrl.trim();
    if (trimmed.isEmpty) {
      return _placeholder(context, w, h);
    }

    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 3.0);
    final cacheW = w.isFinite && w > 0
        ? (w * dpr).round().clamp(32, 1024)
        : null;
    final cacheH = h.isFinite && h > 0
        ? (h * dpr).round().clamp(32, 1024)
        : null;

    final memoryBytes = _tryDecodeDataUrl(trimmed);
    if (memoryBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Image.memory(
          memoryBytes,
          width: w,
          height: h,
          cacheWidth: cacheW,
          cacheHeight: cacheH,
          gaplessPlayback: true,
          fit: fit,
          errorBuilder: (_, _, _) => _placeholder(context, w, h),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Image.network(
        trimmed,
        width: w,
        height: h,
        cacheWidth: cacheW,
        cacheHeight: cacheH,
        gaplessPlayback: true,
        fit: fit,
        loadingBuilder: (ctx, child, progress) =>
            progress == null ? child : _placeholder(ctx, w, h),
        errorBuilder: (ctx, _, _) => _placeholder(ctx, w, h),
      ),
    );
  }
}
