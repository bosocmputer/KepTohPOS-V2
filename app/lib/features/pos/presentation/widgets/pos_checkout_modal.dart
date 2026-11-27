import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/pos/presentation/cubit/quick_pos_cubit.dart';
import 'package:app/features/sale/presentation/widgets/sale_payment_methods.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Computes smart Thai cash tender quick amounts (in satang) strictly greater
/// than [totalSatang], eliminating useless buttons smaller than the bill total.
List<int> computeSmartTenderAmounts(int totalSatang) {
  if (totalSatang <= 0) return const <int>[10000, 50000, 100000];
  final candidates = <int>{};
  int roundUpTo(int step) => ((totalSatang + step - 1) ~/ step) * step;

  for (final step in const <int>[1000, 2000, 5000, 10000, 50000, 100000]) {
    final rounded = roundUpTo(step);
    if (rounded > totalSatang) candidates.add(rounded);
  }
  for (final note in const <int>[2000, 5000, 10000, 20000, 50000, 100000]) {
    if (note > totalSatang) candidates.add(note);
  }
  final sorted = candidates.toList()..sort();
  return sorted.take(5).toList();
}

/// Opens [PosCheckoutModal] as a bottom sheet on mobile (`< 640px`) or a
/// centered dialog on tablet/desktop, returning the settled [BillRecord] when
/// payment succeeds.
Future<BillRecord?> showPosCheckoutModal(
  BuildContext context, {
  required QuickPosCubit cubit,
  VoidCallback? onGoSetup,
}) {
  final isMobile = MediaQuery.sizeOf(context).width < 640;
  if (isMobile) {
    return showModalBottomSheet<BillRecord>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetCtx).bottom,
        ),
        child: PosCheckoutModal(
          cubit: cubit,
          isBottomSheet: true,
          onGoSetup: onGoSetup,
          onClose: () => Navigator.of(sheetCtx).pop(),
          onPaid: (bill) => Navigator.of(sheetCtx).pop(bill),
        ),
      ),
    );
  }
  return showDialog<BillRecord>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(AppDimensions.space4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: PosCheckoutModal(
          cubit: cubit,
          onGoSetup: onGoSetup,
          onClose: () => Navigator.of(dialogCtx).pop(),
          onPaid: (bill) => Navigator.of(dialogCtx).pop(bill),
        ),
      ),
    ),
  );
}

/// Checkout modal supporting Cash (smart quick tender + change + high-change
/// safety warning), PromptPay QR, and Bank Transfer with synchronous double-tap
/// submission guard.
class PosCheckoutModal extends StatefulWidget {
  const new({
    required this.cubit,
    required this.onClose,
    required this.onPaid,
    super.key,
    this.isBottomSheet = false,
    this.onGoSetup,
  });

  final QuickPosCubit cubit;
  final VoidCallback onClose;
  final ValueChanged<BillRecord> onPaid;
  final bool isBottomSheet;
  final VoidCallback? onGoSetup;

  @override
  State<PosCheckoutModal> createState() => _PosCheckoutModalState();
}

class _PosCheckoutModalState extends State<PosCheckoutModal> {
  static const int _highChangeThresholdSatang = 100000; // ฿1,000

  late String _methodId;
  late String _receivedText;
  String? _bankAccountId;
  bool _localSubmitting = false;

  List<PaymentMethod> _activeMethods(PosState pos) {
    final active = pos.payments.where((p) => p.active).toList();
    return active.isNotEmpty ? active : pos.payments;
  }

  @override
  void initState() {
    super.initState();
    final st = widget.cubit.state;
    final methods = _activeMethods(st.posState);
    final cash = methods.where((m) => m.type == 'cash').firstOrNull;
    _methodId = (cash ?? methods.firstOrNull)?.id ?? '';
    _receivedText = bahtInputText(st.calc.total);
    _bankAccountId = st.posState.shop.activeBankAccounts.firstOrNull?.id;
  }

  int get _receivedSatang {
    final cleaned = _receivedText.trim().replaceAll(',', '');
    if (cleaned.isEmpty) return 0;
    final parsed = double.tryParse(cleaned);
    if (parsed == null || parsed.isNaN || parsed < 0) return 0;
    return satangFromBaht(parsed);
  }

  Future<void> _submit(PaymentMethod method, int total) async {
    if (_localSubmitting) return;
    setState(() => _localSubmitting = true);
    try {
      final received = method.type == 'cash' ? _receivedSatang : total;
      final bill = await widget.cubit.submitSale(
        methodId: method.id,
        received: received,
        bankAccountId: method.type == 'transfer' ? _bankAccountId : null,
      );
      if (bill != null && mounted) {
        widget.onPaid(bill);
      }
    } finally {
      if (mounted) {
        setState(() => _localSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<QuickPosCubit, QuickPosState>(
      bloc: widget.cubit,
      builder: (context, state) {
        final t = context.tokens;
        final tt = Theme.of(context).textTheme;
        final shop = state.posState.shop;
        final calc = state.calc;
        final methods = _activeMethods(state.posState);
        final selected =
            methods.where((m) => m.id == _methodId).firstOrNull ??
            methods.firstOrNull;
        final isCash = selected?.type == 'cash';
        final isQr = selected?.type == 'qr';
        final isTransfer = selected?.type == 'transfer';
        final hasPromptPay = shop.promptpay.trim().isNotEmpty;
        final busy = _localSubmitting || state.isSubmitting;

        final cashShort = isCash && _receivedSatang < calc.total;
        final canConfirm =
            selected != null &&
            !busy &&
            state.hasOpenShift &&
            (!isCash || !cashShort) &&
            (!isQr || hasPromptPay);

        final maxH =
            MediaQuery.sizeOf(context).height *
            (widget.isBottomSheet ? 0.90 : 0.88);

        return SafeArea(
          top: false,
          bottom: widget.isBottomSheet,
          child: Container(
            key: const ValueKey('pos-checkout-modal'),
            constraints: BoxConstraints(maxHeight: maxH),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: widget.isBottomSheet
                  ? const BorderRadius.vertical(
                      top: Radius.circular(AppDimensions.radiusLg),
                    )
                  : BorderRadius.circular(AppDimensions.radiusLg),
              border: Border.all(color: t.line),
              boxShadow: t.shadows,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.isBottomSheet)
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(top: AppDimensions.space2),
                      decoration: BoxDecoration(
                        color: t.line,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppDimensions.space4,
                    AppDimensions.space3_5,
                    AppDimensions.space3,
                    AppDimensions.space3,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'รับชำระเงิน',
                              style: tt.titleLarge?.copyWith(
                                color: t.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'ยอดสุทธิที่ต้องชำระ ${bahtSmart(calc.total)}',
                              style: tt.bodySmall?.copyWith(
                                color: t.muted,
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Btn(
                        kind: BtnKind.ghost,
                        icon: 'x',
                        disabled: busy,
                        semanticLabel: 'ปิด',
                        onPressed: busy ? null : widget.onClose,
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: t.line),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppDimensions.space4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'ช่องทางชำระเงิน',
                          style: tt.labelMedium?.copyWith(
                            color: t.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: AppDimensions.space2),
                        _buildMethodGrid(
                          context,
                          methods: methods,
                          selectedId: selected?.id,
                          busy: busy,
                        ),
                        const SizedBox(height: AppDimensions.space4),
                        if (isCash) _buildCashSection(context, calc.total),
                        if (isQr) _buildQrSection(context, shop, calc.total),
                        if (isTransfer)
                          _buildTransferSection(context, shop, selected!.name),
                        if (state.errorMessage.isNotEmpty) ...[
                          const SizedBox(height: AppDimensions.space3),
                          Container(
                            key: const ValueKey('pos-checkout-error'),
                            padding: const EdgeInsets.all(AppDimensions.space3),
                            decoration: BoxDecoration(
                              color: t.dangerSoft,
                              borderRadius: BorderRadius.circular(
                                AppDimensions.radiusMd,
                              ),
                              border: Border.all(color: t.danger),
                            ),
                            child: Text(
                              state.errorMessage,
                              style: tt.bodySmall?.copyWith(
                                color: t.dangerInk,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(
                    AppDimensions.space4,
                    AppDimensions.space3,
                    AppDimensions.space4,
                    AppDimensions.space4,
                  ),
                  decoration: BoxDecoration(
                    color: t.surface2,
                    border: Border(top: BorderSide(color: t.line)),
                  ),
                  child: Row(
                    children: [
                      if (!widget.isBottomSheet) ...[
                        Btn(
                          label: 'ยกเลิก',
                          size: BtnSize.lg,
                          disabled: busy,
                          onPressed: busy ? null : widget.onClose,
                        ),
                        const SizedBox(width: AppDimensions.space2_5),
                      ],
                      Expanded(
                        child: Btn(
                          key: const ValueKey('pos-confirm-pay-btn'),
                          kind: BtnKind.primary,
                          size: BtnSize.lg,
                          block: true,
                          icon: 'check',
                          loading: busy,
                          disabled: !canConfirm,
                          onPressed: canConfirm
                              ? () => _submit(selected, calc.total)
                              : null,
                          child: Text(
                            'ยืนยันรับเงิน · ${bahtSmart(calc.total)}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFeatures: <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMethodGrid(
    BuildContext context, {
    required List<PaymentMethod> methods,
    required String? selectedId,
    required bool busy,
  }) {
    if (methods.isEmpty) return const SizedBox.shrink();
    if (methods.length <= 3) {
      return Row(
        children: [
          for (var i = 0; i < methods.length; i++) ...[
            if (i > 0) const SizedBox(width: AppDimensions.space2),
            Expanded(
              child: _PaymentMethodTile(
                key: ValueKey('pos-pay-method-${methods[i].id}'),
                icon: AppIcons.forPaymentType(methods[i].type),
                label: methods[i].name,
                selected: selectedId == methods[i].id,
                onTap: busy
                    ? null
                    : () => setState(() => _methodId = methods[i].id),
              ),
            ),
          ],
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = AppDimensions.space2;
        final tileW = (constraints.maxWidth - spacing) / 2;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final m in methods)
              SizedBox(
                width: tileW,
                child: _PaymentMethodTile(
                  key: ValueKey('pos-pay-method-${m.id}'),
                  icon: AppIcons.forPaymentType(m.type),
                  label: m.name,
                  selected: selectedId == m.id,
                  onTap: busy ? null : () => setState(() => _methodId = m.id),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildCashSection(BuildContext context, int total) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final received = _receivedSatang;
    final insufficient = received < total;
    final diff = insufficient ? total - received : received - total;
    final highChange = !insufficient && diff >= _highChangeThresholdSatang;
    final smartAmounts = computeSmartTenderAmounts(total);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            const cols = 3;
            const spacing = AppDimensions.space2;
            final tileW = (constraints.maxWidth - (cols - 1) * spacing) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                SizedBox(
                  width: tileW,
                  child: _QuickTenderTile(
                    key: const ValueKey('quick-tender-exact'),
                    label: 'พอดี',
                    selected: received == total,
                    onTap: () =>
                        setState(() => _receivedText = bahtInputText(total)),
                  ),
                ),
                for (final satang in smartAmounts)
                  SizedBox(
                    width: tileW,
                    child: _QuickTenderTile(
                      key: ValueKey('quick-tender-${satang ~/ 100}'),
                      label: fmt(satang ~/ 100),
                      selected: received == satang,
                      onTap: () =>
                          setState(() => _receivedText = bahtInputText(satang)),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: AppDimensions.space3),
        Field(
          label: 'รับเงินมา (บาท)',
          child: AppTextInput(
            key: const ValueKey('pos-cash-received-input'),
            value: _receivedText,
            placeholder: '0',
            suffixText: 'บาท',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (v) => setState(() => _receivedText = v),
          ),
        ),
        const SizedBox(height: AppDimensions.space3),
        if (insufficient)
          Container(
            key: const ValueKey('pos-cash-insufficient'),
            padding: const EdgeInsets.all(AppDimensions.space3_5),
            decoration: BoxDecoration(
              color: t.dangerSoft,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              border: Border.all(color: t.danger),
            ),
            child: Row(
              children: [
                AppIcon('alert', color: t.danger),
                const SizedBox(width: AppDimensions.space2),
                Expanded(
                  child: Text(
                    'ยอดรับเงินยังไม่ครบ ขาดอีก ${bahtSmart(diff)}',
                    style: tt.titleSmall?.copyWith(
                      color: t.dangerInk,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Container(
            key: const ValueKey('pos-cash-change'),
            padding: const EdgeInsets.all(AppDimensions.space4),
            decoration: BoxDecoration(
              color: highChange ? t.primarySoft : t.successSoft,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              border: Border.all(color: highChange ? t.primary : t.success),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'เงินทอน',
                      style: tt.titleMedium?.copyWith(
                        color: highChange ? t.primaryInk : t.successInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      bahtSmart(diff),
                      style: tt.headlineLarge?.copyWith(
                        color: highChange ? t.primaryInk : t.successInk,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
                  ],
                ),
                if (highChange) ...[
                  const SizedBox(height: AppDimensions.space1_5),
                  Row(
                    key: const ValueKey('pos-cash-high-change-warning'),
                    children: [
                      AppIcon(
                        'alert',
                        size: AppDimensions.iconSm,
                        color: t.primaryInk,
                      ),
                      const SizedBox(width: AppDimensions.space1_5),
                      Expanded(
                        child: Text(
                          'เงินทอนสูงผิดปกติ กรุณาตรวจสอบยอดรับเงินก่อนยืนยัน',
                          style: tt.labelSmall?.copyWith(
                            color: t.primaryInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildQrSection(BuildContext context, ShopConfig shop, int total) {
    final pp = shop.promptpay.trim();
    if (pp.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PromptPayMissing(),
          const SizedBox(height: AppDimensions.space3),
          Btn(
            key: const ValueKey('pos-go-setup-promptpay-btn'),
            kind: BtnKind.primary,
            icon: 'setup',
            label: 'ตั้งค่าเบอร์พร้อมเพย์',
            onPressed: () {
              widget.onClose();
              widget.onGoSetup?.call();
            },
          ),
        ],
      );
    }
    return PromptPayQR(promptpayId: pp, amount: total);
  }

  Widget _buildTransferSection(
    BuildContext context,
    ShopConfig shop,
    String methodName,
  ) {
    final accounts = shop.activeBankAccounts;
    final selected =
        accounts.where((a) => a.id == _bankAccountId).firstOrNull ??
        accounts.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (accounts.isNotEmpty) ...[
          Wrap(
            spacing: AppDimensions.space2,
            runSpacing: AppDimensions.space2,
            children: [
              for (final a in accounts)
                Btn(
                  key: ValueKey('pos-bank-acct-${a.id}'),
                  kind: selected?.id == a.id ? BtnKind.primary : BtnKind.normal,
                  label: a.shortLabel,
                  onPressed: () => setState(() => _bankAccountId = a.id),
                ),
            ],
          ),
          const SizedBox(height: AppDimensions.space3),
        ],
        TransferStatusSection(methodName: methodName, bankAccount: selected),
      ],
    );
  }
}

class _PaymentMethodTile extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: selected ? t.primary : t.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        side: BorderSide(
          color: selected ? t.primary : t.line,
          width: selected ? AppDimensions.borderBold : AppDimensions.borderThin,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimensions.space2_5,
              vertical: AppDimensions.space2,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppIcon(
                  icon,
                  size: AppDimensions.iconSm,
                  color: selected ? t.onPrimary : t.ink,
                ),
                const SizedBox(width: AppDimensions.space1_5),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodyMedium?.copyWith(
                      color: selected ? t.onPrimary : t.ink,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickTenderTile extends StatelessWidget {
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
          width: selected ? AppDimensions.borderBold : AppDimensions.borderThin,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimensions.space2,
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.titleSmall?.copyWith(
                  color: selected ? t.primaryInk : t.ink,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
