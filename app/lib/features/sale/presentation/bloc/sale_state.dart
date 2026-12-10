import 'dart:math' as math;

import 'package:app/domain/domain.dart';
import 'package:equatable/equatable.dart';

export 'package:app/features/sale/presentation/bloc/sale_event.dart';

/// Immutable state for `SaleBloc`.
class SaleState extends Equatable {
  const new({
    required this.posState,
    required this.tableId,
    required this.pkgId,
    required this.timing,
    required this.a,
    required this.c,
    required this.f,
    required this.ad,
    required this.notes,
    required this.selectedCategory,
    this.step = 'order',
    this.payMethodId = 'pm1',
    this.bankAccountId = '',
    this.cashReceived = '',
    this.transferStatus = 'waiting',
    this.roundingOverride,
    this.settledBillId,
    this.toastMessage = '',
    this.now,
  });

  factory blankCart(
    PosState s,
    String tableId, {
    DateTime? now,
    String? settledBillId,
    String toastMessage = '',
  }) {
    final isBuffet = ShopModeProfile.fromShop(s.shop).useBuffetPackages;
    final o = s.openTables[tableId];
    final firstPkg = s.packages.where((p) => p.active).firstOrNull;
    final firstAddon = s.addons.where((x) => x.active).firstOrNull;
    final firstAddonCat = firstAddon != null && firstAddon.category.isNotEmpty
        ? firstAddon.category
        : 'เครื่องดื่ม';
    final firstPayId =
        s.payments.where((p) => p.active).firstOrNull?.id ?? 'pm1';
    final firstBankId = s.shop.activeBankAccounts.firstOrNull?.id ?? '';
    return SaleState(
      posState: s,
      tableId: tableId,
      pkgId: !isBuffet ? '' : (o?.packageId ?? (firstPkg?.id ?? '')),
      timing: o?.timing ?? s.shop.payTiming,
      a: (isBuffet && o == null) ? 2 : 0,
      c: 0,
      f: 0,
      ad: const <String, int>{},
      notes: '',
      selectedCategory: (!isBuffet || o != null) ? firstAddonCat : 'แพ็กเกจ',
      payMethodId: firstPayId,
      bankAccountId: firstBankId,
      settledBillId: settledBillId,
      toastMessage: toastMessage,
      now: now,
    );
  }

  final PosState posState;
  final String tableId;
  final String pkgId;
  final String timing;
  final int a;
  final int c;
  final int f;
  final Map<String, int> ad;
  final String notes;
  final String selectedCategory;
  final String step;
  final String payMethodId;
  final String bankAccountId;
  final String cashReceived;
  final String transferStatus;
  final String? roundingOverride;
  final String? settledBillId;
  final String toastMessage;
  final DateTime? now;

  bool get isBuffet =>
      ShopModeProfile.fromShop(posState.shop).useBuffetPackages;

  DiningTable? get table =>
      posState.tables.where((t) => t.id == tableId).firstOrNull;

  OpenTableState? get openTable => posState.openTables[tableId];

  List<PackageItem> get activePackages =>
      posState.packages.where((p) => p.active).toList();

  List<AddonItem> get activeAddons =>
      posState.addons.where((x) => x.active).toList();

  List<PaymentMethod> get activePayments =>
      posState.payments.where((p) => p.active).toList();

  PaymentMethod? get activePaymentMethod =>
      activePayments.where((p) => p.id == payMethodId).firstOrNull ??
      activePayments.firstOrNull;

  List<BankAccountItem> get activeBankAccounts =>
      posState.shop.activeBankAccounts;

  BankAccountItem? get activeBankAccount =>
      activeBankAccounts.where((b) => b.id == bankAccountId).firstOrNull ??
      activeBankAccounts.firstOrNull;

  BillRecord? get tablePosSlip =>
      buildTablePosSlip(posState, tableId, now: now);

  PackageItem? get activePackage {
    if (!isBuffet) return null;
    final targetId = openTable?.packageId ?? pkgId;
    return posState.packages.where((p) => p.id == targetId).firstOrNull ??
        activePackages.firstOrNull;
  }

  String get effectiveTiming => openTable?.timing ?? timing;
  String get effectiveNotes => openTable?.notes ?? notes;
  String get effectiveRounding => roundingOverride ?? posState.shop.rounding;
  bool get roundsDown => effectiveRounding == 'down';

  List<String> get categories {
    final cats = <String>[if (isBuffet && openTable == null) 'แพ็กเกจ'];
    for (final x in activeAddons) {
      final cat = x.category.isNotEmpty ? x.category : 'เครื่องดื่ม';
      if (!cats.contains(cat)) cats.add(cat);
    }
    return cats;
  }

  String get activeCategory => categories.contains(selectedCategory)
      ? selectedCategory
      : (categories.isNotEmpty ? categories.first : '');

  TableTotals get sentTotals =>
      (openTable != null && effectiveTiming == 'after')
      ? tableTotals(openTable!)
      : TableTotals();

  TableTotals get cartTotals =>
      TableTotals(a: a, c: c, f: f, ad: Map<String, int>.from(ad));

  List<OrderLineItem> get qrExtraLines => openTable != null
      ? qrExtraLinesForOpenTable(posState, openTable!, tableId: tableId)
      : const <OrderLineItem>[];

  CalculatedOrder get cartOrder => orderOf(
    posState,
    activePackage,
    cartTotals,
    roundingOverride: roundingOverride,
  );

  CalculatedOrder get payOrder => effectiveTiming == 'after'
      ? orderOf(
          posState,
          activePackage,
          mergeTotals(sentTotals, cartTotals),
          extraLines: qrExtraLines,
          roundingOverride: roundingOverride,
        )
      : orderOf(
          posState,
          activePackage,
          cartTotals,
          extraLines: qrExtraLines,
          roundingOverride: roundingOverride,
        );

  List<SentLineItem> get sentRows =>
      (openTable != null && effectiveTiming == 'after')
      ? sentLines(posState, activePackage, sentTotals)
      : const <SentLineItem>[];

  int get due =>
      openTable != null ? tableDue(posState, openTable!, tableId: tableId) : 0;

  TableTimerStatus? get timer =>
      openTable != null ? tableTimer(posState, openTable!, now: now) : null;

  bool get hasCart => !totalsEmpty(cartTotals);

  bool get canSend => isBuffet
      ? (activePackage != null &&
            hasCart &&
            (openTable != null || (a + c + f) > 0))
      : hasCart;

  bool get canPay => isBuffet
      ? (activePackage != null &&
            payOrder.total > 0 &&
            (openTable != null || (a + c + f) > 0))
      : payOrder.total > 0;

  int get cashReceivedAmount => parseBaht(cashReceived);

  int get cashChange => math.max(0, cashReceivedAmount - payOrder.total);

  int get cashShortage => math.max(0, payOrder.total - cashReceivedAmount);

  /// QR needs the shop's PromptPay number, or there is nothing to scan.
  bool get hasPromptPay => posState.shop.promptpay.trim().isNotEmpty;

  bool get canConfirmPayment {
    final m = activePaymentMethod;
    if (m == null || !canPay || openShiftOf(posState) == null) return false;
    if (m.type == 'cash') return cashReceivedAmount >= payOrder.total;
    if (m.type == 'qr') return hasPromptPay;
    return true;
  }

  BillRecord? get settledBill => settledBillId == null
      ? null
      : posState.sales.where((b) => b.id == settledBillId).firstOrNull;

  SaleState copyWith({
    PosState? posState,
    String? tableId,
    String? pkgId,
    String? timing,
    int? a,
    int? c,
    int? f,
    Map<String, int>? ad,
    String? notes,
    String? selectedCategory,
    String? step,
    String? payMethodId,
    String? bankAccountId,
    String? cashReceived,
    String? transferStatus,
    String? roundingOverride,
    bool clearRoundingOverride = false,
    String? settledBillId,
    bool clearSettledBill = false,
    String? toastMessage,
    DateTime? now,
  }) => SaleState(
    posState: posState ?? this.posState,
    tableId: tableId ?? this.tableId,
    pkgId: pkgId ?? this.pkgId,
    timing: timing ?? this.timing,
    a: a ?? this.a,
    c: c ?? this.c,
    f: f ?? this.f,
    ad: ad ?? this.ad,
    notes: notes ?? this.notes,
    selectedCategory: selectedCategory ?? this.selectedCategory,
    step: step ?? this.step,
    payMethodId: payMethodId ?? this.payMethodId,
    bankAccountId: bankAccountId ?? this.bankAccountId,
    cashReceived: cashReceived ?? this.cashReceived,
    transferStatus: transferStatus ?? this.transferStatus,
    roundingOverride: clearRoundingOverride
        ? null
        : (roundingOverride ?? this.roundingOverride),
    settledBillId: clearSettledBill
        ? null
        : (settledBillId ?? this.settledBillId),
    toastMessage: toastMessage ?? this.toastMessage,
    now: now ?? this.now,
  );

  @override
  List<Object?> get props => [
    posState,
    tableId,
    pkgId,
    timing,
    a,
    c,
    f,
    ad,
    notes,
    selectedCategory,
    step,
    payMethodId,
    bankAccountId,
    cashReceived,
    transferStatus,
    roundingOverride,
    settledBillId,
    toastMessage,
    now,
  ];
}
