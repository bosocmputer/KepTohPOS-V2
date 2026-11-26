import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/pos/presentation/cubit/quick_pos_cubit.dart';
import 'package:app/features/sale/presentation/widgets/sale_payment_methods.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Opens [PosCheckoutModal] in a dialog and returns the settled [BillRecord]
/// when payment succeeds.
Future<BillRecord?> showPosCheckoutModal(
  BuildContext context, {
  required QuickPosCubit cubit,
  VoidCallback? onGoSetup,
}) => showDialog<BillRecord>(
  context: context,
  barrierDismissible: false,
  builder: (dialogCtx) => Dialog(
    backgroundColor: Colors.transparent,
    insetPadding: const EdgeInsets.all(AppDimensions.space4),
    child: PosCheckoutModal(
      cubit: cubit,
      onGoSetup: onGoSetup,
      onClose: () => Navigator.of(dialogCtx).pop(),
      onPaid: (bill) => Navigator.of(dialogCtx).pop(bill),
    ),
  ),
);

/// Checkout dialog supporting Cash (quick tender + change), PromptPay QR
/// (with empty PromptPay guard), and Bank Transfer.
class PosCheckoutModal extends StatefulWidget {
  const new({
    required this.cubit,
    required this.onClose,
    required this.onPaid,
    super.key,
    this.onGoSetup,
  });

  final QuickPosCubit cubit;
  final VoidCallback onClose;
  final ValueChanged<BillRecord> onPaid;
  final VoidCallback? onGoSetup;

  @override
  State<PosCheckoutModal> createState() => _PosCheckoutModalState();
}

class _PosCheckoutModalState extends State<PosCheckoutModal> {
  late String _methodId;
  late String _receivedText;
  String? _bankAccountId;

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
    final received = method.type == 'cash' ? _receivedSatang : total;
    final bill = await widget.cubit.submitSale(
      methodId: method.id,
      received: received,
      bankAccountId: method.type == 'transfer' ? _bankAccountId : null,
    );
    if (bill != null && mounted) {
      widget.onPaid(bill);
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

        final cashShort = isCash && _receivedSatang < calc.total;
        final canConfirm =
            selected != null &&
            !state.isSubmitting &&
            state.hasOpenShift &&
            (!isCash || !cashShort) &&
            (!isQr || hasPromptPay);

        return Modal(
          key: const ValueKey('pos-checkout-modal'),
          title: 'รับชำระเงิน',
          sub: 'ยอดสุทธิที่ต้องชำระ ${bahtSmart(calc.total)}',
          onClose: state.isSubmitting ? null : widget.onClose,
          footer: [
            Btn(
              label: 'ยกเลิก',
              disabled: state.isSubmitting,
              onPressed: widget.onClose,
            ),
            Btn(
              key: const ValueKey('pos-confirm-pay-btn'),
              kind: BtnKind.primary,
              icon: 'check',
              loading: state.isSubmitting,
              disabled: !canConfirm,
              onPressed: canConfirm
                  ? () => _submit(selected, calc.total)
                  : null,
              child: Text(
                'ยืนยันรับเงิน · ${bahtSmart(calc.total)}',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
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
              Wrap(
                spacing: AppDimensions.space2,
                runSpacing: AppDimensions.space2,
                children: [
                  for (final m in methods)
                    Btn(
                      key: ValueKey('pos-pay-method-${m.id}'),
                      size: BtnSize.sm,
                      kind: selected?.id == m.id
                          ? BtnKind.primary
                          : BtnKind.normal,
                      icon: AppIcons.forPaymentType(m.type),
                      label: m.name,
                      onPressed: state.isSubmitting
                          ? null
                          : () => setState(() => _methodId = m.id),
                    ),
                ],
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
                    borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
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

    const presets = <(String, String, int)>[
      ('20', '20', 2000),
      ('50', '50', 5000),
      ('100', '100', 10000),
      ('500', '500', 50000),
      ('1000', '1,000', 100000),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppDimensions.space2,
          runSpacing: AppDimensions.space2,
          children: [
            Btn(
              key: const ValueKey('quick-tender-exact'),
              size: BtnSize.sm,
              kind: received == total ? BtnKind.primary : BtnKind.normal,
              label: 'พอดี',
              onPressed: () =>
                  setState(() => _receivedText = bahtInputText(total)),
            ),
            for (final (id, label, satang) in presets)
              Btn(
                key: ValueKey('quick-tender-$id'),
                size: BtnSize.sm,
                kind: received == satang ? BtnKind.primary : BtnKind.normal,
                label: label,
                onPressed: () =>
                    setState(() => _receivedText = bahtInputText(satang)),
              ),
          ],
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
              color: t.successSoft,
              borderRadius: BorderRadius.circular(AppDimensions.radiusMd),
              border: Border.all(color: t.success),
            ),
            child: Row(
              children: [
                Text(
                  'เงินทอน',
                  style: tt.titleMedium?.copyWith(
                    color: t.successInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                Text(
                  bahtSmart(diff),
                  style: tt.headlineLarge?.copyWith(
                    color: t.successInk,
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
                  size: BtnSize.sm,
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
