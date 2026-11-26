import 'dart:typed_data';

/// Normalized 400×400 menu image ready for upload to Supabase Storage
/// (`menu-images` bucket) or local mock preview.
class PickedMenuImage {
  const new({
    required this.bytes,
    required this.mimeType,
    required this.ext,
    required this.previewDataUrl,
  });

  final Uint8List bytes;
  final String mimeType;
  final String ext;
  final String previewDataUrl;
}
