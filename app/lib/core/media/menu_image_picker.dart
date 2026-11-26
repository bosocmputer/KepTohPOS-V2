import 'dart:async';

import 'package:app/core/media/menu_image_picker_stub.dart'
    if (dart.library.js_interop) 'package:app/core/media/menu_image_picker_web.dart';
import 'package:app/core/media/menu_item_image.dart';
import 'package:app/core/media/picked_menu_image.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/btn.dart';
import 'package:flutter/material.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

export 'package:app/core/media/menu_item_image.dart';
export 'package:app/core/media/picked_menu_image.dart';

const String _kMenuImagesBucket = 'menu-images';
const Uuid _kUuid = Uuid();

/// Opens the platform menu image picker (`400×400` center-cropped WebP/JPEG on
/// Web, `null` stub on non-web tests).
Future<PickedMenuImage?> pickMenuImage() => pickMenuImageImpl();

SupabaseClient? _resolveSupabaseClient(SupabaseClient? explicit) {
  if (explicit != null) return explicit;
  try {
    return Supabase.instance.client;
  } on Object {
    return null;
  }
}

/// Uploads [picked] to the Supabase Storage `menu-images` bucket under
/// `$shopId/<uuid>.<ext>` and returns its public URL.
///
/// Falls back cleanly to [PickedMenuImage.previewDataUrl] when Supabase is not
/// initialized (mock/local test mode) or [shopId] is empty.
Future<String> uploadMenuImage({
  required PickedMenuImage picked,
  required String shopId,
  SupabaseClient? client,
}) async {
  final trimmedShop = shopId.trim();
  final resolved = _resolveSupabaseClient(client);
  if (resolved == null || trimmedShop.isEmpty) {
    return picked.previewDataUrl;
  }
  final path = '$trimmedShop/${_kUuid.v4()}.${picked.ext}';
  await resolved.storage
      .from(_kMenuImagesBucket)
      .uploadBinary(
        path,
        picked.bytes,
        fileOptions: FileOptions(contentType: picked.mimeType),
      );
  return resolved.storage.from(_kMenuImagesBucket).getPublicUrl(path);
}

/// Extracts the Storage object path (`<shopId>/<file>`) if [imageUrl] points
/// to a previously uploaded object in `menu-images/<shopId>/...`.
///
/// Returns `null` for empty URLs, `data:` URLs, static `/images/templates/...`
/// assets, or URLs belonging to another shop.
String? extractUploadedMenuImagePath(
  String imageUrl, {
  required String shopId,
}) {
  final trimmed = imageUrl.trim();
  final sid = shopId.trim();
  if (trimmed.isEmpty ||
      sid.isEmpty ||
      trimmed.startsWith('data:') ||
      trimmed.startsWith('/images/templates/')) {
    return null;
  }
  const marker = '/$_kMenuImagesBucket/';
  final idx = trimmed.indexOf(marker);
  if (idx < 0) return null;
  var path = trimmed.substring(idx + marker.length);
  final cut = path.indexOf(RegExp('[?#]'));
  if (cut >= 0) path = path.substring(0, cut);
  if (path.contains('..')) return null;
  final prefix = '$sid/';
  if (!path.startsWith(prefix) || path.length <= prefix.length) {
    return null;
  }
  return path;
}

/// Best-effort deletion of a previously uploaded image in
/// `menu-images/<shopId>/...`. Never throws and never touches static
/// `/images/templates/...` files.
Future<void> deleteMenuImageIfUploaded(
  String imageUrl, {
  required String shopId,
  SupabaseClient? client,
}) async {
  final path = extractUploadedMenuImagePath(imageUrl, shopId: shopId);
  if (path == null) return;
  final resolved = _resolveSupabaseClient(client);
  if (resolved == null) return;
  try {
    await resolved.storage.from(_kMenuImagesBucket).remove(<String>[path]);
  } on Object {
    // Best-effort cleanup only.
  }
}

/// Reusable menu item photo upload/remove field (`400×400` square preview,
/// upload button with loading state, remove button, and size hint).
class MenuImagePickerField extends StatefulWidget {
  const new({
    required this.imageUrl,
    required this.shopId,
    required this.onChanged,
    super.key,
    this.category = '',
    this.itemName = '',
    this.client,
    this.picker,
    this.compact = false,
  });

  final String imageUrl;
  final String shopId;
  final ValueChanged<String> onChanged;
  final String category;
  final String itemName;
  final SupabaseClient? client;
  final Future<PickedMenuImage?> Function()? picker;
  final bool compact;

  @override
  State<MenuImagePickerField> createState() => _MenuImagePickerFieldState();
}

class _MenuImagePickerFieldState extends State<MenuImagePickerField> {
  bool _uploading = false;
  String? _error;

  Future<void> _handlePick() async {
    if (_uploading) return;
    setState(() => _error = null);
    final picked = await (widget.picker ?? pickMenuImage)();
    if (picked == null) return;
    if (!mounted) return;
    setState(() => _uploading = true);
    try {
      final previousUrl = widget.imageUrl;
      final uploadedUrl = await uploadMenuImage(
        picked: picked,
        shopId: widget.shopId,
        client: widget.client,
      );
      if (!mounted) return;
      widget.onChanged(uploadedUrl);
      if (previousUrl.isNotEmpty && previousUrl != uploadedUrl) {
        unawaited(
          deleteMenuImageIfUploaded(
            previousUrl,
            shopId: widget.shopId,
            client: widget.client,
          ),
        );
      }
    } on Object {
      if (mounted) {
        setState(() => _error = 'อัปโหลดรูปไม่สำเร็จ กรุณาลองใหม่');
      }
    } finally {
      if (mounted) {
        setState(() => _uploading = false);
      }
    }
  }

  void _handleRemove() {
    if (_uploading) return;
    final previousUrl = widget.imageUrl;
    setState(() => _error = null);
    widget.onChanged('');
    if (previousUrl.isNotEmpty) {
      unawaited(
        deleteMenuImageIfUploaded(
          previousUrl,
          shopId: widget.shopId,
          client: widget.client,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final hasImage = widget.imageUrl.trim().isNotEmpty;
    final thumbSize = widget.compact ? 48.0 : 64.0;

    return Container(
      key: const ValueKey('menu-image-picker-field'),
      padding: EdgeInsets.symmetric(
        horizontal: AppDimensions.space3,
        vertical: widget.compact ? AppDimensions.space2 : AppDimensions.space3,
      ),
      decoration: BoxDecoration(
        color: widget.compact ? t.surface : t.surface2,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        border: Border.all(color: t.line),
      ),
      child: Row(
        children: [
          Stack(
            alignment: Alignment.center,
            children: [
              MenuItemImage(
                imageUrl: widget.imageUrl,
                category: widget.category,
                name: widget.itemName,
                size: thumbSize,
                borderRadius: AppDimensions.radiusSm,
              ),
              if (_uploading)
                Container(
                  width: thumbSize,
                  height: thumbSize,
                  decoration: BoxDecoration(
                    color: t.scrim,
                    borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
                  ),
                  alignment: Alignment.center,
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: t.onPrimary,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: AppDimensions.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      HugeIcons.strokeRoundedCloudUpload,
                      size: AppDimensions.iconSm,
                      color: t.muted,
                    ),
                    const SizedBox(width: AppDimensions.space1_5),
                    Text(
                      'รูปภาพเมนู',
                      style: tt.bodyMedium?.copyWith(
                        color: t.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppDimensions.spaceHalf),
                Text(
                  _error ?? '400×400 px · ไม่เกิน 1 MB',
                  style: tt.labelSmall?.copyWith(
                    color: _error != null ? t.danger : t.muted,
                  ),
                ),
              ],
            ),
          ),
          if (hasImage) ...[
            Btn(
              key: const ValueKey('remove-menu-image-btn'),
              size: BtnSize.sm,
              kind: BtnKind.ghost,
              label: 'ลบรูป',
              onPressed: _uploading ? null : _handleRemove,
            ),
            const SizedBox(width: AppDimensions.space1_5),
          ],
          Btn(
            key: const ValueKey('upload-menu-image-btn'),
            size: BtnSize.sm,
            label: _uploading ? 'กำลังอัปโหลด...' : 'อัปโหลดรูป',
            onPressed: _uploading ? null : _handlePick,
          ),
        ],
      ),
    );
  }
}
