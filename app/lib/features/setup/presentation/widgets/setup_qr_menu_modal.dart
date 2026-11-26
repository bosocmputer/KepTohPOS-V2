import 'dart:async';

import 'package:app/core/media/menu_image_picker.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/setup/presentation/cubit/setup_cubit.dart';
import 'package:flutter/material.dart';

const List<String> _kDefaultQrCategories = <String>[
  'เนื้อสัตว์',
  'ทะเล',
  'ผัก',
  'ของทานเล่น',
  'น้ำซุป/น้ำจิ้ม',
];

/// Modal dialog for adding or editing a buffet QR self-ordering [QrMenuItem].
class SetupQrMenuModal extends StatefulWidget {
  const new({
    required this.cubit,
    required this.onClose,
    this.initialItem,
    super.key,
  });

  final SetupCubit cubit;
  final VoidCallback onClose;
  final QrMenuItem? initialItem;

  @override
  State<SetupQrMenuModal> createState() => _SetupQrMenuModalState();
}

class _SetupQrMenuModalState extends State<SetupQrMenuModal> {
  late String _id;
  late String _name;
  late String _category;
  late String _description;
  late String _imageUrl;
  late Set<String> _selectedPackageIds;
  late String _maxPerRoundText;
  late String _priceExtraText;
  late bool _available;
  late int _sortOrder;
  String _err = '';

  bool get _isEdit => widget.initialItem != null;

  @override
  void initState() {
    super.initState();
    final it = widget.initialItem;
    if (it != null) {
      _id = it.id;
      _name = it.name;
      _category = it.category;
      _description = it.description;
      _imageUrl = it.imageUrl;
      _selectedPackageIds = Set<String>.from(it.packageIds);
      _maxPerRoundText = it.maxPerRound.toString();
      _priceExtraText = it.priceExtra == 0 ? '0' : bahtInputText(it.priceExtra);
      _available = it.available;
      _sortOrder = it.sortOrder;
    } else {
      final existing = widget.cubit.state.posState.qrMenuItems;
      _id = nextSetupUid('qrm');
      _name = '';
      _category = existing.isNotEmpty
          ? existing.first.category
          : _kDefaultQrCategories.first;
      _description = '';
      _imageUrl = '';
      _selectedPackageIds = <String>{};
      _maxPerRoundText = '5';
      _priceExtraText = '0';
      _available = true;
      _sortOrder = existing.length + 1;
    }
  }

  List<String> get _categorySuggestions {
    final seen = <String>{};
    final out = <String>[];
    for (final item in widget.cubit.state.posState.qrMenuItems) {
      final c = item.category.trim();
      if (c.isNotEmpty && seen.add(c)) out.add(c);
    }
    for (final c in _kDefaultQrCategories) {
      if (seen.add(c)) out.add(c);
    }
    return out;
  }

  Future<void> _submit() async {
    final maxParsed = int.tryParse(_maxPerRoundText.trim());
    if (maxParsed == null || maxParsed < 1 || maxParsed > 50) {
      setState(() => _err = 'กรุณากรอกจำนวนสูงสุดต่อรอบระหว่าง 1 ถึง 50');
      return;
    }
    final priceRaw = _priceExtraText.trim();
    final priceBaht = priceRaw.isEmpty ? 0.0 : double.tryParse(priceRaw);
    if (priceBaht == null || priceBaht < 0) {
      setState(() => _err = 'กรุณากรอกราคาเพิ่มพิเศษเป็นตัวเลขที่ไม่ติดลบ');
      return;
    }
    final priceSatang = (priceBaht * 100).round();
    final packages = widget.cubit.state.posState.packages;
    final orderedPkgIds = <String>[
      for (final p in packages)
        if (_selectedPackageIds.contains(p.id)) p.id,
    ];
    final next = QrMenuItem(
      id: _id,
      name: _name.trim(),
      category: _category.trim().isEmpty ? 'ทั่วไป' : _category.trim(),
      description: _description.trim(),
      imageUrl: _imageUrl.trim(),
      priceExtra: priceSatang,
      packageIds: orderedPkgIds,
      maxPerRound: maxParsed,
      available: _available,
      sortOrder: _sortOrder,
    );
    final res = await widget.cubit.upsertQrMenuItem(next, isNew: !_isEdit);
    if (!mounted) return;
    if (res.ok) {
      widget.onClose();
    } else {
      setState(() => _err = res.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final packages = widget.cubit.state.posState.packages;
    final suggestions = _categorySuggestions;

    return Modal(
      key: const ValueKey('setup-qr-menu-modal'),
      title: '${_isEdit ? 'แก้ไข' : 'เพิ่ม'}เมนูสั่งผ่าน QR',
      sub: 'กำหนดหมวดหมู่ แพ็กเกจที่สั่งได้ และจำนวนสูงสุดต่อรอบ',
      onClose: widget.onClose,
      footer: [
        Btn(label: 'ยกเลิก', onPressed: widget.onClose),
        Btn(
          key: const ValueKey('setup-modal-save-btn'),
          kind: BtnKind.primary,
          icon: 'check',
          label: 'บันทึก',
          onPressed: () => unawaited(_submit()),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ResponsiveFormRow(
            left: Field(
              label: 'ชื่อเมนู *',
              child: AppTextInput(
                key: const ValueKey('qr-menu-name-input'),
                value: _name,
                placeholder: 'เช่น หมูสามชั้นสไลซ์',
                onChanged: (v) => setState(() => _name = v),
              ),
            ),
            right: Field(
              label: 'หมวดหมู่',
              child: AppTextInput(
                key: const ValueKey('qr-menu-category-input'),
                value: _category,
                placeholder: 'เช่น เนื้อสัตว์ / ทะเล / ผัก',
                onChanged: (v) => setState(() => _category = v),
              ),
            ),
          ),
          const SizedBox(height: AppDimensions.space2),
          Wrap(
            spacing: AppDimensions.space1_5,
            runSpacing: AppDimensions.space1_5,
            children: [
              for (final cat in suggestions)
                Btn(
                  key: ValueKey('qr-menu-cat-chip-$cat'),
                  size: BtnSize.sm,
                  kind: _category.trim() == cat
                      ? BtnKind.primary
                      : BtnKind.normal,
                  label: cat,
                  onPressed: () => setState(() => _category = cat),
                ),
            ],
          ),
          const SizedBox(height: AppDimensions.space3),
          Field(
            label: 'คำอธิบายสั้น (ไม่บังคับ)',
            child: AppTextInput(
              key: const ValueKey('qr-menu-desc-input'),
              value: _description,
              placeholder: 'เช่น สไลซ์บาง เสิร์ฟจานละ 6 ชิ้น',
              onChanged: (v) => setState(() => _description = v),
            ),
          ),
          const SizedBox(height: AppDimensions.space3),
          Field(
            label: 'รูปเมนู (ไม่บังคับ)',
            child: MenuImagePickerField(
              imageUrl: _imageUrl,
              shopId: widget.cubit.shopId,
              category: _category,
              itemName: _name,
              onChanged: (url) => setState(() => _imageUrl = url),
            ),
          ),
          const SizedBox(height: AppDimensions.space3),
          Field(
            label: 'แพ็กเกจที่สั่งได้',
            hint: 'ไม่เลือก = สั่งได้ทุกแพ็กเกจ',
            child: packages.isEmpty
                ? Text(
                    'ยังไม่มีแพ็กเกจบุฟเฟต์ (เมนูนี้จะสั่งได้ทุกแพ็กเกจ)',
                    style: tt.bodySmall?.copyWith(color: t.muted),
                  )
                : Wrap(
                    spacing: AppDimensions.space1_5,
                    runSpacing: AppDimensions.space1_5,
                    children: [
                      for (final pkg in packages)
                        Btn(
                          key: ValueKey('qr-menu-pkg-${pkg.id}'),
                          size: BtnSize.sm,
                          kind: _selectedPackageIds.contains(pkg.id)
                              ? BtnKind.primary
                              : BtnKind.normal,
                          icon: _selectedPackageIds.contains(pkg.id)
                              ? 'check'
                              : null,
                          label: pkg.name,
                          onPressed: () => setState(() {
                            if (_selectedPackageIds.contains(pkg.id)) {
                              _selectedPackageIds.remove(pkg.id);
                            } else {
                              _selectedPackageIds.add(pkg.id);
                            }
                          }),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: AppDimensions.space3),
          ResponsiveFormRow(
            left: Field(
              label: 'จำนวนสูงสุดต่อรอบ *',
              hint: 'ระบุ 1–50 จาน/รอบ (ค่าเริ่มต้น 5)',
              child: AppTextInput(
                key: const ValueKey('qr-menu-max-input'),
                value: _maxPerRoundText,
                keyboardType: TextInputType.number,
                placeholder: '5',
                onChanged: (v) => setState(() => _maxPerRoundText = v),
              ),
            ),
            right: Field(
              label: 'ราคาเพิ่มพิเศษ (บาท)',
              hint: 'ใส่ 0 = รวมในบุฟเฟต์แล้ว',
              child: AppTextInput(
                key: const ValueKey('qr-menu-price-input'),
                value: _priceExtraText,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                placeholder: '0',
                onChanged: (v) => setState(() => _priceExtraText = v),
              ),
            ),
          ),
          const SizedBox(height: AppDimensions.space3),
          AppSwitch(
            key: const ValueKey('qr-menu-modal-avail-switch'),
            value: _available,
            label: 'เปิดให้ลูกค้าสั่งทันที (มีของ)',
            onChanged: (v) => setState(() => _available = v),
          ),
          if (_err.isNotEmpty) ...[
            const SizedBox(height: AppDimensions.space3),
            Text(
              _err,
              style: tt.bodySmall?.copyWith(
                color: t.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
