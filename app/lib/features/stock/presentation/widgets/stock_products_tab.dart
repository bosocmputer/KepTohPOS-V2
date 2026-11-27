import 'package:app/core/media/menu_item_image.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/stock/presentation/cubit/stock_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

const int _kLowStockThreshold = 10;

enum _ProductStockFilter { all, low, out }

/// Sellable product (`addons`) stock management tab for `/#/stock`.
class StockProductsTab extends StatefulWidget {
  const new({required this.staff, super.key});

  final StaffMember staff;

  @override
  State<StockProductsTab> createState() => _StockProductsTabState();
}

class _StockProductsTabState extends State<StockProductsTab> {
  String _search = '';
  _ProductStockFilter _statusFilter = _ProductStockFilter.all;
  String _categoryFilter = '';
  AddonItem? _editingAddon;
  String _editingMode = 'add';

  void _openAdjustModal(AddonItem addon, String mode) {
    if (widget.staff.role == 'cashier') return;
    setState(() {
      _editingAddon = addon;
      _editingMode = mode;
    });
  }

  void _closeModal() {
    setState(() => _editingAddon = null);
  }

  List<String> _categoriesOf(List<AddonItem> activeAddons) {
    final seen = <String>{};
    final out = <String>[];
    for (final a in activeAddons) {
      final c = a.category.trim();
      if (c.isNotEmpty && seen.add(c)) {
        out.add(c);
      }
    }
    return out;
  }

  List<AddonItem> _applyFilters(
    List<AddonItem> activeAddons,
    String effectiveCategory,
  ) {
    final q = _search.trim().toLowerCase();
    return activeAddons.where((a) {
      switch (_statusFilter) {
        case _ProductStockFilter.all:
          break;
        case _ProductStockFilter.low:
          if (a.stock <= 0 || a.stock > _kLowStockThreshold) return false;
        case _ProductStockFilter.out:
          if (a.stock > 0) return false;
      }
      if (effectiveCategory.isNotEmpty &&
          a.category.trim() != effectiveCategory) {
        return false;
      }
      if (q.isNotEmpty) {
        final match =
            a.name.toLowerCase().contains(q) ||
            a.category.toLowerCase().contains(q) ||
            a.barcode.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final state = context.watch<StockCubit>().state;
    final cubit = context.read<StockCubit>();
    final canManage = widget.staff.role != 'cashier';

    final activeAddons = state.posState.addons
        .where((a) => a.active && a.stockMode == 'tracked')
        .toList();
    final hiddenNonTracked = state.posState.addons
        .where((a) => a.active && a.stockMode != 'tracked')
        .length;
    final lowCount = activeAddons
        .where((a) => a.stock > 0 && a.stock <= _kLowStockThreshold)
        .length;
    final outCount = activeAddons.where((a) => a.stock <= 0).length;

    final categories = _categoriesOf(activeAddons);
    final effectiveCategory = categories.contains(_categoryFilter)
        ? _categoryFilter
        : '';
    final filtered = _applyFilters(activeAddons, effectiveCategory);

    return LayoutBuilder(
      builder: (context, constraints) {
        final contentW = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final isMobile = contentW <= AppDimensions.mobileBp;
        final pad = AppDimensions.pagePadding(contentW);

        return Stack(
          children: [
            SingleChildScrollView(
              padding: EdgeInsets.all(pad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  StatsGroup(
                    children: [
                      Stat(
                        label: 'สินค้าทั้งหมด',
                        value: '${fmt(activeAddons.length)} รายการ',
                        sub: 'สินค้าพร้อมขายที่เปิดใช้งาน',
                      ),
                      Stat(
                        label: 'ใกล้หมด (≤ $_kLowStockThreshold)',
                        value: '${fmt(lowCount)} รายการ',
                        sub: lowCount > 0
                            ? 'ควรเติมสต็อกเพิ่มเติม'
                            : 'ไม่มีสินค้าใกล้หมด',
                        tone: lowCount > 0 ? StatTone.red : StatTone.green,
                      ),
                      Stat(
                        label: 'หมดสต็อก',
                        value: '${fmt(outCount)} รายการ',
                        sub: outCount > 0
                            ? 'พร้อมขายไม่ได้ชั่วคราว'
                            : 'พร้อมขายครบ',
                        tone: outCount > 0 ? StatTone.red : StatTone.green,
                      ),
                    ],
                  ),
                  if (hiddenNonTracked > 0) ...[
                    const SizedBox(height: AppDimensions.space3),
                    Container(
                      key: const ValueKey('stock-products-non-tracked-hint'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppDimensions.space3_5,
                        vertical: AppDimensions.space2_5,
                      ),
                      decoration: BoxDecoration(
                        color: t.surface2,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusMd,
                        ),
                        border: Border.all(color: t.line),
                      ),
                      child: Row(
                        children: [
                          AppIcon(
                            'info',
                            size: AppDimensions.iconSm,
                            color: t.muted,
                          ),
                          const SizedBox(width: AppDimensions.space2),
                          Expanded(
                            child: Text(
                              'เมนูชง/ทำสด $hiddenNonTracked รายการ '
                              'ตัดสต็อกผ่านวัตถุดิบหรือไม่ได้นับชิ้น',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: t.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppDimensions.space4),
                  _ProductsFilterBar(
                    isMobile: isMobile,
                    search: _search,
                    statusFilter: _statusFilter,
                    categoryFilter: effectiveCategory,
                    categories: categories,
                    onSearchChanged: (v) => setState(() => _search = v),
                    onStatusChanged: (f) => setState(() => _statusFilter = f),
                    onCategoryChanged: (c) =>
                        setState(() => _categoryFilter = c),
                  ),
                  const SizedBox(height: AppDimensions.space4),
                  if (activeAddons.isEmpty)
                    const Empty(
                      title: 'ยังไม่มีสินค้าในระบบ',
                      text:
                          'เพิ่มสินค้าในหน้าตั้งค่าก่อน '
                          'แล้วกลับมาจัดการสต็อกที่นี่',
                    )
                  else if (filtered.isEmpty)
                    Empty(
                      title: 'ไม่พบสินค้าที่ตรงกับตัวกรอง',
                      text: 'ลองเปลี่ยนคำค้นหา สถานะ หรือหมวดหมู่ที่เลือก',
                      action: Btn(
                        key: const ValueKey('stock-products-clear-filters-btn'),
                        icon: 'x',
                        label: 'ล้างตัวกรอง',
                        onPressed: () => setState(() {
                          _search = '';
                          _statusFilter = _ProductStockFilter.all;
                          _categoryFilter = '';
                        }),
                      ),
                    )
                  else if (isMobile)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < filtered.length; i++) ...[
                          if (i > 0)
                            const SizedBox(height: AppDimensions.space2_5),
                          _MobileProductCard(
                            addon: filtered[i],
                            canManage: canManage,
                            onAdd: () => _openAdjustModal(filtered[i], 'add'),
                            onSet: () => _openAdjustModal(filtered[i], 'set'),
                          ),
                        ],
                      ],
                    )
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(AppDimensions.r),
                        border: Border.all(color: t.line),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < filtered.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: AppDimensions.borderThin,
                                thickness: AppDimensions.borderThin,
                                color: t.line,
                              ),
                            _DesktopProductRow(
                              addon: filtered[i],
                              canManage: canManage,
                              onAdd: () => _openAdjustModal(filtered[i], 'add'),
                              onSet: () => _openAdjustModal(filtered[i], 'set'),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (_editingAddon != null)
              _AddonStockModal(
                addon: _editingAddon!,
                mode: _editingMode,
                onClose: _closeModal,
                onSave: (qty, note) async {
                  final target = _editingAddon!;
                  final ok = await cubit.adjustAddonStock(
                    addonId: target.id,
                    mode: _editingMode,
                    qty: qty,
                    staff: widget.staff,
                    note: note,
                  );
                  if (ok && mounted) {
                    _closeModal();
                  }
                },
              ),
          ],
        );
      },
    );
  }
}

class _ProductsFilterBar extends StatelessWidget {
  const new({
    required this.isMobile,
    required this.search,
    required this.statusFilter,
    required this.categoryFilter,
    required this.categories,
    required this.onSearchChanged,
    required this.onStatusChanged,
    required this.onCategoryChanged,
  });

  final bool isMobile;
  final String search;
  final _ProductStockFilter statusFilter;
  final String categoryFilter;
  final List<String> categories;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<_ProductStockFilter> onStatusChanged;
  final ValueChanged<String> onCategoryChanged;

  @override
  Widget build(BuildContext context) {
    final searchInput = AppTextInput(
      key: const ValueKey('stock-products-search'),
      value: search,
      placeholder: 'ค้นหาชื่อสินค้า หรือหมวดหมู่',
      onChanged: onSearchChanged,
    );

    final statusChips = Wrap(
      spacing: AppDimensions.space2,
      runSpacing: AppDimensions.space2,
      children: [
        _StatusChip(
          key: const ValueKey('stock-products-filter-all'),
          label: 'ทั้งหมด',
          selected: statusFilter == _ProductStockFilter.all,
          onTap: () => onStatusChanged(_ProductStockFilter.all),
        ),
        _StatusChip(
          key: const ValueKey('stock-products-filter-low'),
          label: 'ใกล้หมด',
          selected: statusFilter == _ProductStockFilter.low,
          onTap: () => onStatusChanged(_ProductStockFilter.low),
        ),
        _StatusChip(
          key: const ValueKey('stock-products-filter-out'),
          label: 'หมด',
          selected: statusFilter == _ProductStockFilter.out,
          onTap: () => onStatusChanged(_ProductStockFilter.out),
        ),
      ],
    );

    final categoryDropdown = categories.isEmpty
        ? null
        : Dropdown<String>(
            key: const ValueKey('stock-products-category-dropdown'),
            value: categoryFilter,
            onChanged: onCategoryChanged,
            options: [
              const DropdownOption<String>(value: '', label: 'ทุกหมวดหมู่'),
              for (final c in categories)
                DropdownOption<String>(value: c, label: c),
            ],
          );

    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          searchInput,
          const SizedBox(height: AppDimensions.space2_5),
          statusChips,
          if (categoryDropdown != null) ...[
            const SizedBox(height: AppDimensions.space2_5),
            categoryDropdown,
          ],
        ],
      );
    }

    return Wrap(
      spacing: AppDimensions.space3,
      runSpacing: AppDimensions.space2_5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(width: 260, child: searchInput),
        statusChips,
        if (categoryDropdown != null)
          SizedBox(width: 200, child: categoryDropdown),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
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
      color: selected ? t.primarySoft : t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(
          color: selected ? t.primary : t.line,
          width: AppDimensions.borderThick,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppDimensions.tap),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space3_5,
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: tt.bodyMedium?.copyWith(
                  color: selected ? t.primaryInk : t.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StockStatusPill extends StatelessWidget {
  const new({required this.stock});

  final int stock;

  @override
  Widget build(BuildContext context) {
    if (stock <= 0) {
      return const Pill(tone: PillTone.red, label: 'หมด');
    }
    if (stock <= _kLowStockThreshold) {
      return Pill(tone: PillTone.orange, label: 'เหลือ ${fmt(stock)}');
    }
    return Pill(tone: PillTone.green, label: 'เหลือ ${fmt(stock)}');
  }
}

class _DesktopProductRow extends StatelessWidget {
  const new({
    required this.addon,
    required this.canManage,
    required this.onAdd,
    required this.onSet,
  });

  final AddonItem addon;
  final bool canManage;
  final VoidCallback onAdd;
  final VoidCallback onSet;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final catText = addon.category.trim().isNotEmpty
        ? addon.category.trim()
        : 'ทั่วไป';

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimensions.space4,
        vertical: AppDimensions.space3,
      ),
      child: Row(
        children: [
          MenuItemImage(
            imageUrl: addon.imageUrl,
            category: addon.category,
            name: addon.name,
            size: 48,
          ),
          const SizedBox(width: AppDimensions.space3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  addon.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyMedium?.copyWith(
                    color: t.ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: AppDimensions.spaceHalf),
                Text(
                  catText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodySmall?.copyWith(color: t.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppDimensions.space3),
          Text(
            bahtSmart(addon.price),
            style: tt.bodyMedium?.copyWith(
              color: t.ink,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: AppDimensions.space4),
          _StockStatusPill(stock: addon.stock),
          if (canManage) ...[
            const SizedBox(width: AppDimensions.space4),
            Btn(
              key: ValueKey('addon-stock-add-${addon.id}'),
              kind: BtnKind.primary,
              label: '+ รับเข้า',
              onPressed: onAdd,
            ),
            const SizedBox(width: AppDimensions.space2),
            Btn(
              key: ValueKey('addon-stock-set-${addon.id}'),
              label: 'ปรับยอด',
              onPressed: onSet,
            ),
          ],
        ],
      ),
    );
  }
}

class _MobileProductCard extends StatelessWidget {
  const new({
    required this.addon,
    required this.canManage,
    required this.onAdd,
    required this.onSet,
  });

  final AddonItem addon;
  final bool canManage;
  final VoidCallback onAdd;
  final VoidCallback onSet;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final catText = addon.category.trim().isNotEmpty
        ? addon.category.trim()
        : 'ทั่วไป';

    return Container(
      padding: const EdgeInsets.all(AppDimensions.space3_5),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        border: Border.all(color: t.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MenuItemImage(
                imageUrl: addon.imageUrl,
                category: addon.category,
                name: addon.name,
                size: 48,
              ),
              const SizedBox(width: AppDimensions.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      addon.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyMedium?.copyWith(
                        color: t.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppDimensions.spaceHalf),
                    Text(
                      '$catText · ${bahtSmart(addon.price)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(
                        color: t.muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppDimensions.space2),
              _StockStatusPill(stock: addon.stock),
            ],
          ),
          if (canManage) ...[
            const SizedBox(height: AppDimensions.space3),
            Row(
              children: [
                Expanded(
                  child: Btn(
                    key: ValueKey('addon-stock-add-${addon.id}'),
                    kind: BtnKind.primary,
                    block: true,
                    label: '+ รับเข้า',
                    onPressed: onAdd,
                  ),
                ),
                const SizedBox(width: AppDimensions.space2),
                Expanded(
                  child: Btn(
                    key: ValueKey('addon-stock-set-${addon.id}'),
                    block: true,
                    label: 'ปรับยอด',
                    onPressed: onSet,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _AddonStockModal extends StatefulWidget {
  const new({
    required this.addon,
    required this.mode,
    required this.onSave,
    required this.onClose,
  });

  final AddonItem addon;
  final String mode;
  final Future<void> Function(int qty, String note) onSave;
  final VoidCallback onClose;

  @override
  State<_AddonStockModal> createState() => _AddonStockModalState();
}

class _AddonStockModalState extends State<_AddonStockModal> {
  static const List<int> _quickAddAmounts = <int>[10, 24, 50];

  late String _qtyText;
  String _note = '';
  String _error = '';
  bool _saving = false;

  bool get _isAdd => widget.mode == 'add';

  @override
  void initState() {
    super.initState();
    _qtyText = _isAdd ? '' : '${widget.addon.stock}';
  }

  int? get _parsedQty => int.tryParse(_qtyText.trim());

  int? get _previewStock {
    final q = _parsedQty;
    if (q == null) return null;
    if (_isAdd) return q > 0 ? widget.addon.stock + q : null;
    return q >= 0 ? q : null;
  }

  Future<void> _submit() async {
    if (_saving) return;
    final q = _parsedQty;
    if (q == null || (_isAdd ? q <= 0 : q < 0)) {
      setState(() {
        _error = _isAdd
            ? 'กรุณากรอกจำนวนรับเข้ามากกว่า 0'
            : 'กรุณากรอกจำนวนคงเหลือตั้งแต่ 0 ขึ้นไป';
      });
      return;
    }
    setState(() {
      _error = '';
      _saving = true;
    });
    await widget.onSave(q, _note.trim());
    if (mounted) {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final preview = _previewStock;

    return RootOverlayBox(
      child: Material(
        key: const ValueKey('addon-stock-modal'),
        color: t.scrim,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppDimensions.space4),
            child: Modal(
              title: _isAdd ? 'รับสินค้าเข้าสต็อก' : 'ปรับยอดสต็อกสินค้า',
              sub:
                  '${widget.addon.name} · '
                  'คงเหลือปัจจุบัน ${fmt(widget.addon.stock)} ชิ้น',
              onClose: _saving ? null : widget.onClose,
              footer: [
                Btn(
                  key: const ValueKey('addon-stock-cancel-btn'),
                  label: 'ยกเลิก',
                  disabled: _saving,
                  onPressed: widget.onClose,
                ),
                Btn(
                  key: const ValueKey('addon-stock-save-btn'),
                  kind: BtnKind.primary,
                  icon: 'check',
                  label: 'บันทึก',
                  loading: _saving,
                  onPressed: _submit,
                ),
              ],
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_isAdd) ...[
                    Text(
                      'เติมด่วน',
                      style: tt.bodySmall?.copyWith(
                        color: t.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: AppDimensions.space1_5),
                    Wrap(
                      spacing: AppDimensions.space2,
                      runSpacing: AppDimensions.space2,
                      children: [
                        for (final amt in _quickAddAmounts)
                          Btn(
                            key: ValueKey('addon-stock-quick-$amt'),
                            kind: _parsedQty == amt
                                ? BtnKind.primary
                                : BtnKind.normal,
                            label: '+$amt',
                            onPressed: () => setState(() {
                              _qtyText = '$amt';
                              _error = '';
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppDimensions.space3_5),
                  ],
                  Field(
                    label: _isAdd ? 'จำนวนที่รับเข้า' : 'จำนวนคงเหลือจริง',
                    child: AppTextInput(
                      key: const ValueKey('addon-stock-qty-input'),
                      value: _qtyText,
                      placeholder: _isAdd ? 'เช่น 24' : '0',
                      suffixText: 'ชิ้น',
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (v) => setState(() {
                        _qtyText = v;
                        _error = '';
                      }),
                    ),
                  ),
                  const SizedBox(height: AppDimensions.space3),
                  Field(
                    label: 'หมายเหตุ (ถ้ามี)',
                    child: AppTextInput(
                      key: const ValueKey('addon-stock-note-input'),
                      value: _note,
                      placeholder: _isAdd
                          ? 'เช่น รับเข้าช่วงเช้า'
                          : 'เช่น ตรวจนับสต็อกจริง',
                      onChanged: (v) => setState(() => _note = v),
                    ),
                  ),
                  if (preview != null) ...[
                    const SizedBox(height: AppDimensions.space3),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppDimensions.space3_5,
                        vertical: AppDimensions.space2_5,
                      ),
                      decoration: BoxDecoration(
                        color: t.surface2,
                        borderRadius: BorderRadius.circular(
                          AppDimensions.radiusMd,
                        ),
                        border: Border.all(color: t.line),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'คงเหลือหลังบันทึก',
                            style: tt.bodySmall?.copyWith(
                              color: t.muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            '${fmt(widget.addon.stock)} ➔ ${fmt(preview)} ชิ้น',
                            key: const ValueKey('addon-stock-preview-text'),
                            style: tt.bodyMedium?.copyWith(
                              color: t.primaryInk,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_error.isNotEmpty) ...[
                    const SizedBox(height: AppDimensions.space2_5),
                    Text(
                      _error,
                      style: tt.bodySmall?.copyWith(
                        color: t.dangerInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
