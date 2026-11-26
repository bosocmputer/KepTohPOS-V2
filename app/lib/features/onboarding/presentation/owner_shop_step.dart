import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/business_type.dart';
import 'package:app/features/onboarding/data/device_session.dart';
import 'package:app/features/onboarding/presentation/onboarding_shell.dart';
import 'package:app/features/onboarding/presentation/owner_pin_setup.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _BusinessModeOption {
  const new({
    required this.type,
    required this.icon,
    required this.title,
    required this.description,
  });

  final BusinessType type;
  final String icon;
  final String title;
  final String description;
}

const List<_BusinessModeOption> _kOnboardingModes = <_BusinessModeOption>[
  _BusinessModeOption(
    type: BusinessType.drinkStall,
    icon: 'coffee',
    title: 'ร้านน้ำ / คาเฟ่ข้างทาง',
    description: 'ขายด่วน + ความหวาน/ท็อปปิ้ง + คิวชง',
  ),
  _BusinessModeOption(
    type: BusinessType.generalPos,
    icon: 'pos',
    title: 'ร้าน POS ทั่วไป',
    description: 'ตามสั่ง / คาเฟ่ / ค้าปลีกเล็ก',
  ),
  _BusinessModeOption(
    type: BusinessType.buffetClassic,
    icon: 'buffet',
    title: 'บุฟเฟต์ / หมูกระทะคิดเป็นหัว',
    description: 'เปิดโต๊ะ นับหัว เลือกแพ็กเกจ คิดเงินตามโต๊ะ',
  ),
  _BusinessModeOption(
    type: BusinessType.buffetQr,
    icon: 'qr',
    title: 'บุฟเฟต์สั่งผ่าน QR',
    description: 'เปิดโต๊ะพิมพ์ QR ให้ลูกค้าสแกนสั่งอาหาร + จอครัวแบบเรียลไทม์',
  ),
];

/// After the owner signs in: use an existing shop or create the first one.
class OwnerShopStep extends StatefulWidget {
  const new({required this.session, required this.onPaired, super.key});

  final DeviceSession session;
  final ValueChanged<String> onPaired;

  @override
  State<OwnerShopStep> createState() => _OwnerShopStepState();
}

class _OwnerShopStepState extends State<OwnerShopStep> {
  late Future<List<OwnedShop>> _shops = widget.session.ownerShops();
  bool _creatingNew = false;
  String _shopName = '';
  String _ownerName = '';
  BusinessType _businessType = BusinessType.buffetClassic;
  bool _seedTemplate = true;
  bool _settingPin = false;
  String _error = '';
  bool _busy = false;
  String? _createdShopId;

  bool get _canContinue =>
      _shopName.trim().isNotEmpty && _ownerName.trim().isNotEmpty;

  void _enterCreateMode() => setState(() {
    _creatingNew = true;
    _shopName = '';
    _ownerName = '';
    _businessType = BusinessType.buffetClassic;
    _seedTemplate = true;
    _createdShopId = null;
    _settingPin = false;
    _error = '';
  });

  void _exitCreateMode() => setState(() {
    _creatingNew = false;
    _shopName = '';
    _ownerName = '';
    _createdShopId = null;
    _settingPin = false;
    _error = '';
  });

  String _iconForBusinessType(BusinessType type) => switch (type) {
    BusinessType.drinkStall => 'coffee',
    BusinessType.generalPos => 'pos',
    BusinessType.buffetClassic => 'buffet',
    BusinessType.buffetQr => 'qr',
  };

  Future<void> _pair(Future<String> Function() shopId) async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final id = await shopId();
      await widget.session.pairThisDevice(id, 'เครื่องแคชเชียร์');
      widget.onPaired(id);
    } on Object {
      if (mounted) setState(() => _error = 'ทำรายการไม่สำเร็จ กรุณาลองใหม่');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _modeCard(BuildContext context, _BusinessModeOption opt) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final selected = _businessType == opt.type;
    final radius = BorderRadius.circular(AppDimensions.radiusMd);

    return Material(
      color: selected ? t.primarySoft : t.surface,
      borderRadius: radius,
      child: InkWell(
        key: ValueKey('onboarding-mode-${opt.type.code}'),
        onTap: _busy ? null : () => setState(() => _businessType = opt.type),
        borderRadius: radius,
        child: Container(
          padding: const EdgeInsets.all(AppDimensions.space3),
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(
              color: selected ? t.primary : t.line,
              width: selected
                  ? AppDimensions.borderThick
                  : AppDimensions.borderThin,
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: AppDimensions.avatarSm / 2 + 4,
                backgroundColor: selected ? t.primary : t.surface2,
                child: AppIcon(
                  opt.icon,
                  size: AppDimensions.iconSm,
                  color: selected ? t.onPrimary : t.muted,
                ),
              ),
              const SizedBox(width: AppDimensions.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      opt.title,
                      style: tt.titleSmall?.copyWith(
                        color: selected ? t.primaryInk : t.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppDimensions.spaceHalf),
                    Text(
                      opt.description,
                      style: tt.bodySmall?.copyWith(color: t.muted),
                    ),
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: AppDimensions.space2),
                const Pill(tone: PillTone.orange, child: Text('เลือกอยู่')),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _createForm(BuildContext context, {required bool showBackToList}) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Field(
          label: 'ชื่อร้าน',
          child: AppTextInput(
            key: const ValueKey('shop-name-input'),
            value: _shopName,
            onChanged: (v) => setState(() => _shopName = v),
          ),
        ),
        const SizedBox(height: AppDimensions.space3),
        Field(
          label: 'ชื่อเจ้าของร้าน',
          child: AppTextInput(
            key: const ValueKey('owner-name-input'),
            value: _ownerName,
            onChanged: (v) => setState(() => _ownerName = v),
          ),
        ),
        const SizedBox(height: AppDimensions.space4),
        Text(
          'รูปแบบร้านค้า',
          style: tt.labelLarge?.copyWith(
            color: t.ink,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppDimensions.space2),
        for (var i = 0; i < _kOnboardingModes.length; i++) ...[
          if (i > 0) const SizedBox(height: AppDimensions.space2),
          _modeCard(context, _kOnboardingModes[i]),
        ],
        const SizedBox(height: AppDimensions.space3),
        InkWell(
          borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
          onTap: _busy
              ? null
              : () => setState(() => _seedTemplate = !_seedTemplate),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppDimensions.space1),
            child: Row(
              children: [
                Checkbox(
                  key: const ValueKey('onboarding-seed-template-checkbox'),
                  value: _seedTemplate,
                  onChanged: _busy
                      ? null
                      : (v) => setState(() => _seedTemplate = v ?? true),
                ),
                Expanded(
                  child: Text(
                    'นำเข้าชุดเมนู Template พร้อมขายทันที '
                    '(ตั้งต้นทุนสินค้าเพิ่มทีหลังได้)',
                    style: tt.bodySmall?.copyWith(color: t.ink),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppDimensions.space4),
        Btn(
          key: const ValueKey('shop-next-btn'),
          label: 'ถัดไป: ตั้ง PIN',
          kind: BtnKind.primary,
          block: true,
          disabled: _busy || !_canContinue,
          onPressed: () => setState(() {
            _settingPin = true;
            _error = '';
          }),
        ),
        if (showBackToList) ...[
          const SizedBox(height: AppDimensions.space2),
          Btn(
            key: const ValueKey('back-to-shop-list-btn'),
            label: '← ย้อนกลับไปเลือกร้านค้า',
            kind: BtnKind.ghost,
            block: true,
            disabled: _busy,
            onPressed: _exitCreateMode,
          ),
        ],
      ],
    );
  }

  void _reloadShops() {
    setState(() {
      _shops = widget.session.ownerShops();
      _creatingNew = false;
      _error = '';
    });
  }

  Future<void> _openArchiveDialog(OwnedShop shop) async {
    final archived = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _ArchiveShopDialog(shop: shop, onArchive: widget.session.archiveShop),
    );
    if (archived == true && mounted) {
      _reloadShops();
    }
  }

  Widget _shopCard(BuildContext context, OwnedShop shop) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppDimensions.radiusMd);

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: radius,
        border: Border.all(color: t.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: ValueKey('use-shop-${shop.id}'),
                onTap: _busy ? null : () => _pair(() async => shop.id),
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(AppDimensions.radiusMd),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppDimensions.space3_5),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: AppDimensions.avatarSm / 2 + 4,
                        backgroundColor: t.primarySoft,
                        child: AppIcon(
                          _iconForBusinessType(shop.businessType),
                          size: AppDimensions.iconSm,
                          color: t.primary,
                        ),
                      ),
                      const SizedBox(width: AppDimensions.space3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              shop.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.titleSmall?.copyWith(
                                color: t.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: AppDimensions.space1),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Pill(
                                key: ValueKey('shop-type-badge-${shop.id}'),
                                label: shop.businessType.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppDimensions.space2),
                      AppIcon(
                        'forward',
                        size: AppDimensions.iconSm,
                        color: t.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppDimensions.space2_5),
            child: Btn(
              key: ValueKey('archive-shop-btn-${shop.id}'),
              kind: BtnKind.danger,
              icon: 'trash',
              semanticLabel: 'ลบร้าน ${shop.name}',
              disabled: _busy,
              onPressed: () => _openArchiveDialog(shop),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pinStep() => OwnerPinSetup(
    busy: _busy,
    onBack: () => setState(() => _settingPin = false),
    onConfirmed: (pin) => _pair(
      // Reuse the shop if pairing failed last time; retrying must not
      // create a second organization.
      () async => _createdShopId ??= await widget.session.createShop(
        shopName: _shopName.trim(),
        ownerName: _ownerName.trim(),
        pin: pin,
        businessType: _businessType,
        seedTemplate: _seedTemplate,
      ),
    ),
  );

  /// An owner who signed up with LINE and now signs in with Google gets a
  /// second, empty account; say so before they build a duplicate shop.
  Widget _noShopHint(BuildContext context) {
    final t = context.tokens;
    return Container(
      key: const ValueKey('no-shop-hint'),
      margin: const EdgeInsets.only(bottom: AppDimensions.space4),
      padding: const EdgeInsets.all(AppDimensions.space3),
      decoration: BoxDecoration(
        color: t.surface2,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
      ),
      child: Text(
        'บัญชีนี้ยังไม่มีร้าน ถ้าเคยสร้างร้านด้วย LINE หรือ Google '
        'กด "ออกจากระบบ / เปลี่ยนบัญชี" ด้านล่าง แล้วเข้าด้วยวิธีเดิม',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: t.ink),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return FutureBuilder<List<OwnedShop>>(
      future: _shops,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: WalkingOrangeLoader(label: 'กำลังโหลดข้อมูล…'),
          );
        }
        if (snapshot.hasError) {
          return Text(
            'โหลดข้อมูลร้านไม่ได้ กรุณาลองใหม่',
            style: TextStyle(color: t.dangerInk),
          );
        }
        final shops = snapshot.data ?? const <OwnedShop>[];
        final showCreateFlow = shops.isEmpty || _creatingNew;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showCreateFlow && _settingPin) ...[
              const OnboardingHeader(
                title: 'ขั้นสุดท้าย: ตั้ง PIN',
                subtitle: 'PIN นี้ใช้เข้าหน้าขายทุกครั้ง',
              ),
              _pinStep(),
            ] else if (showCreateFlow) ...[
              OnboardingHeader(
                title: shops.isEmpty ? 'สร้างร้านของคุณ' : 'เพิ่มร้านค้าใหม่',
                subtitle:
                    'ใช้เวลาไม่ถึง 1 นาที เมนูและโต๊ะตั้งค่าต่อได้ภายหลัง',
              ),
              if (shops.isEmpty) _noShopHint(context),
              _createForm(context, showBackToList: shops.isNotEmpty),
            ] else ...[
              const OnboardingHeader(
                title: 'เลือกร้านสำหรับเครื่องนี้',
                subtitle: 'เครื่องนี้จะเปิดร้านที่เลือกทุกครั้ง',
              ),
              for (final shop in shops)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppDimensions.space2),
                  child: _shopCard(context, shop),
                ),
              const SizedBox(height: AppDimensions.space2),
              Btn(
                key: const ValueKey('add-new-shop-btn'),
                label: '+ เพิ่มร้านค้าใหม่',
                block: true,
                disabled: _busy,
                onPressed: _enterCreateMode,
              ),
            ],
            if (_error.isNotEmpty) ...[
              const SizedBox(height: AppDimensions.space3),
              Text(_error, style: TextStyle(color: t.dangerInk)),
            ],
          ],
        );
      },
    );
  }
}

class _ArchiveShopDialog extends StatefulWidget {
  const new({required this.shop, required this.onArchive});

  final OwnedShop shop;
  final Future<void> Function(String shopId) onArchive;

  @override
  State<_ArchiveShopDialog> createState() => _ArchiveShopDialogState();
}

class _ArchiveShopDialogState extends State<_ArchiveShopDialog> {
  String _typedName = '';
  bool _submitting = false;
  String _error = '';

  bool get _matchesName => _typedName.trim() == widget.shop.name.trim();

  Future<void> _confirmArchive() async {
    if (_submitting || !_matchesName) return;
    setState(() {
      _submitting = true;
      _error = '';
    });
    try {
      await widget.onArchive(widget.shop.id);
      if (mounted) Navigator.of(context).pop(true);
    } on PostgrestException catch (e) {
      if (!mounted) return;
      final msg = e.message.trim();
      setState(() {
        _submitting = false;
        _error = msg.isNotEmpty ? msg : 'ลบร้านไม่สำเร็จ กรุณาลองใหม่';
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'ลบร้านไม่สำเร็จ กรุณาลองใหม่';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.all(AppDimensions.space4),
      child: Modal(
        key: const ValueKey('archive-shop-dialog'),
        title: 'ลบร้านค้า',
        sub: widget.shop.name,
        onClose: _submitting ? null : () => Navigator.of(context).pop(false),
        footer: [
          Btn(
            key: const ValueKey('archive-shop-cancel-btn'),
            label: 'ยกเลิก',
            disabled: _submitting,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          Btn(
            key: const ValueKey('archive-shop-confirm-btn'),
            label: 'ลบร้าน',
            kind: BtnKind.dangerSolid,
            loading: _submitting,
            disabled: _submitting || !_matchesName,
            onPressed: _confirmArchive,
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'ร้านจะถูกซ่อนและยกเลิกการเชื่อมต่อเครื่อง POS ทั้งหมด '
              '(ประวัติบิลเดิมยังคงถูกเก็บไว้ตามกฎหมาย)',
              style: tt.bodyMedium?.copyWith(color: t.ink),
            ),
            const SizedBox(height: AppDimensions.space4),
            Field(
              label: 'พิมพ์ชื่อร้าน "${widget.shop.name}" เพื่อยืนยัน',
              child: AppTextInput(
                key: const ValueKey('archive-shop-name-input'),
                value: _typedName,
                placeholder: widget.shop.name,
                readOnly: _submitting,
                onChanged: (v) => setState(() {
                  _typedName = v;
                  _error = '';
                }),
              ),
            ),
            if (_error.isNotEmpty) ...[
              const SizedBox(height: AppDimensions.space3),
              Text(
                _error,
                key: const ValueKey('archive-shop-error'),
                style: tt.bodySmall?.copyWith(color: t.dangerInk),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
