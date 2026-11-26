import 'dart:async';

import 'package:app/core/di/injection.dart';
import 'package:app/core/sync/sync_center.dart';
import 'package:app/core/sync/sync_widgets.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/onboarding/data/device_session.dart';
import 'package:app/features/onboarding/presentation/onboarding_app.dart';
import 'package:flutter/material.dart';

/// Runs the guarded multi-shop switch flow from `#/login`:
/// 1) blocks while pending outbox items exist,
/// 2) verifies an active owner's 4-digit PIN on the server (or offers owner
///    account sign-out as fallback), and
/// 3) unpairs the device and opens [OnboardingApp].
Future<void> handleSwitchShopFromLogin(
  BuildContext context, {
  required DeviceSession session,
  PosRepository? repository,
  Future<void> Function(Widget app)? runAppFn,
}) async {
  final clear = await confirmWithPendingSync(
    context,
    action: 'เปลี่ยนร้านค้า',
    block: true,
  );
  if (!clear || !context.mounted) return;

  final owners = (repository?.state.staff ?? const <StaffMember>[])
      .where((s) => s.active && s.role == 'owner')
      .toList();

  final launch = runAppFn ?? (Widget app) async => runApp(app);

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => SwitchShopDialog(
      owners: owners,
      onVerifyOwnerPin: session.verifyOwnerPin,
      onSwitchShop: () async {
        SyncCenter.maybe?.dispose();
        await session.switchShop();
        await sl.reset();
        await launch(OnboardingApp(session: session, switchShopFlow: true));
      },
      onLeaveWithOwnerSignOut: () async {
        SyncCenter.maybe?.dispose();
        await session.leaveShop();
        await sl.reset();
        await launch(OnboardingApp(session: session, switchShopFlow: true));
      },
    ),
  );
}

/// Modal dialog requiring owner PIN verification (or full owner sign-out)
/// before leaving the paired shop from `#/login`.
class SwitchShopDialog extends StatefulWidget {
  const new({
    required this.owners,
    required this.onVerifyOwnerPin,
    required this.onSwitchShop,
    required this.onLeaveWithOwnerSignOut,
    super.key,
  });

  final List<StaffMember> owners;
  final Future<PinSignInResult> Function(String staffId, String pin)
  onVerifyOwnerPin;
  final Future<void> Function() onSwitchShop;
  final Future<void> Function() onLeaveWithOwnerSignOut;

  @override
  State<SwitchShopDialog> createState() => _SwitchShopDialogState();
}

class _SwitchShopDialogState extends State<SwitchShopDialog> {
  late String _selectedOwnerId = widget.owners.isNotEmpty
      ? widget.owners.first.id
      : '';
  String _pin = '';
  String _error = '';
  bool _busy = false;
  String _busyLabel = '';

  StaffMember? get _selectedOwner {
    for (final o in widget.owners) {
      if (o.id == _selectedOwnerId) return o;
    }
    return widget.owners.isNotEmpty ? widget.owners.first : null;
  }

  Future<void> _submitPin(String pin) async {
    if (_busy || pin.length != 4 || _selectedOwnerId.isEmpty) return;
    setState(() {
      _busy = true;
      _busyLabel = 'กำลังตรวจสอบ PIN เจ้าของร้าน…';
      _error = '';
    });
    try {
      final result = await widget.onVerifyOwnerPin(_selectedOwnerId, pin);
      if (!mounted) return;
      if (result == PinSignInResult.success) {
        setState(() => _busyLabel = 'กำลังเปลี่ยนร้านค้า…');
        await widget.onSwitchShop();
        if (mounted) Navigator.of(context).pop();
        return;
      }
      setState(() {
        _busy = false;
        _pin = '';
        _error = result == PinSignInResult.locked
            ? 'ใส่ PIN ผิดหลายครั้ง กรุณาลองใหม่ภายหลัง'
            : 'PIN ไม่ถูกต้อง ลองใหม่อีกครั้ง';
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _pin = '';
        _error = 'ตรวจสอบ PIN ไม่สำเร็จ กรุณาตรวจสอบอินเทอร์เน็ตแล้วลองใหม่';
      });
    }
  }

  Future<void> _runLeaveWithOwnerSignOut() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyLabel = 'กำลังออกจากร้าน…';
      _error = '';
    });
    try {
      await widget.onLeaveWithOwnerSignOut();
      if (mounted) Navigator.of(context).pop();
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'ออกจากร้านไม่สำเร็จ กรุณาลองใหม่';
      });
    }
  }

  Future<void> _confirmLeaveWithOwnerSignOut() async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => Confirm(
        title: 'ออกจากร้านด้วยบัญชีเจ้าของ?',
        text:
            'เครื่องนี้จะออกจากร้านและออกจากระบบบัญชีเจ้าของ '
            'ต้องเข้าสู่ระบบ LINE หรือ Google ใหม่ก่อนเลือกร้าน',
        yesLabel: 'ออกจากร้าน',
        danger: true,
        yesKey: const ValueKey('switch-shop-leave-confirm-btn'),
        onYes: () => Navigator.pop(dialog, true),
        onNo: () => Navigator.pop(dialog, false),
      ),
    );
    if (ok == true && mounted) {
      await _runLeaveWithOwnerSignOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final hasOwners = widget.owners.isNotEmpty;

    return Modal(
      key: const ValueKey('switch-shop-dialog'),
      title: 'เปลี่ยนร้านค้า',
      sub: hasOwners
          ? 'ยืนยัน PIN เจ้าของร้าน 4 หลักก่อนเปลี่ยนร้าน'
          : 'ต้องเข้าสู่ระบบด้วยบัญชีเจ้าของร้านใหม่',
      onClose: _busy ? null : () => Navigator.of(context).pop(),
      footerLeading: hasOwners
          ? Align(
              alignment: Alignment.centerLeft,
              child: Btn(
                key: const ValueKey('switch-shop-forgot-pin-btn'),
                label: 'ออกจากร้านด้วยบัญชีเจ้าของ (ลืม PIN)',
                kind: BtnKind.ghost,
                size: BtnSize.sm,
                disabled: _busy,
                onPressed: _confirmLeaveWithOwnerSignOut,
              ),
            )
          : null,
      footer: [
        Btn(
          key: const ValueKey('switch-shop-cancel-btn'),
          label: 'ยกเลิก',
          disabled: _busy,
          onPressed: () => Navigator.of(context).pop(),
        ),
        if (!hasOwners)
          Btn(
            key: const ValueKey('switch-shop-forgot-pin-btn'),
            label: 'ออกจากร้านด้วยบัญชีเจ้าของ (ลืม PIN)',
            kind: BtnKind.dangerSolid,
            loading: _busy,
            onPressed: _runLeaveWithOwnerSignOut,
          ),
      ],
      child: hasOwners ? _pinBody(t, tt) : _noOwnerBody(t, tt),
    );
  }

  Widget _pinBody(AppTokens t, TextTheme tt) {
    final owner = _selectedOwner;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.owners.length > 1)
          IgnorePointer(
            ignoring: _busy,
            child: Opacity(
              opacity: _busy ? 0.6 : 1,
              child: Dropdown<String>(
                key: const ValueKey('switch-shop-owner-dropdown'),
                label: 'เจ้าของร้าน',
                value: _selectedOwnerId,
                options: widget.owners
                    .map(
                      (o) => DropdownOption<String>(
                        value: o.id,
                        label: o.name,
                        sub: kRoles[o.role] ?? o.role,
                      ),
                    )
                    .toList(),
                leadingBuilder: (o) => Avatar(name: o.label),
                onChanged: (id) => setState(() {
                  _selectedOwnerId = id;
                  _pin = '';
                  _error = '';
                }),
              ),
            ),
          )
        else if (owner != null)
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space3,
              vertical: AppDimensions.space2_5,
            ),
            decoration: BoxDecoration(
              color: t.surface2,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              border: Border.all(color: t.line),
            ),
            child: Row(
              children: [
                Avatar(name: owner.name),
                const SizedBox(width: AppDimensions.space3),
                Expanded(
                  child: Text(
                    owner.name,
                    style: tt.titleSmall?.copyWith(
                      color: t.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Pill(label: 'เจ้าของร้าน', tone: PillTone.orange),
              ],
            ),
          ),
        const SizedBox(height: AppDimensions.space3),
        PinDots(value: _pin, hasError: _error.isNotEmpty, boxSize: 48),
        if (_busy) PinCheckingHint(label: _busyLabel),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppDimensions.space3),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimensions.space3,
                  vertical: AppDimensions.space1_5,
                ),
                decoration: BoxDecoration(
                  color: t.dangerSoft,
                  borderRadius: BorderRadius.circular(AppDimensions.radiusPill),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon('alert', size: 18, color: t.dangerInk),
                    const SizedBox(width: AppDimensions.space1_5),
                    Flexible(
                      child: Text(
                        _error,
                        key: const ValueKey('switch-shop-error'),
                        style: tt.bodySmall?.copyWith(
                          color: t.dangerInk,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        IgnorePointer(
          ignoring: _busy,
          child: NumPad(
            key: const ValueKey('switch-shop-pin-pad'),
            value: _pin,
            maxLen: 4,
            maxWidth: double.infinity,
            filledKeys: true,
            keyboard: true,
            showClear: true,
            keyHeight: 50,
            onChanged: (v) {
              setState(() {
                _pin = v;
                _error = '';
              });
              if (v.length == 4) unawaited(_submitPin(v));
            },
            onEnter: _submitPin,
          ),
        ),
      ],
    );
  }

  Widget _noOwnerBody(AppTokens t, TextTheme tt) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        padding: const EdgeInsets.all(AppDimensions.space3),
        decoration: BoxDecoration(
          color: t.surface2,
          borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
          border: Border.all(color: t.line),
        ),
        child: Text(
          'ร้านนี้ยังไม่มีบัญชีพนักงานระดับเจ้าของที่ใช้งานอยู่ '
          'กรุณาออกจากร้านด้วยบัญชีเจ้าของ '
          'แล้วเข้าสู่ระบบใหม่เพื่อเลือกร้านค้า',
          style: tt.bodyMedium?.copyWith(color: t.ink),
        ),
      ),
      if (_error.isNotEmpty) ...[
        const SizedBox(height: AppDimensions.space3),
        Text(
          _error,
          key: const ValueKey('switch-shop-error'),
          style: tt.bodySmall?.copyWith(color: t.dangerInk),
        ),
      ],
    ],
  );
}
