import 'package:app/domain/domain.dart';

/// Discount entry mode for the quick counter POS cart.
enum DiscountMode { baht, percent }

/// Immutable UI state for the Quick Counter POS (`/pos`).
class QuickPosState {
  const new({
    required this.posState,
    required this.draftBillId,
    this.cart = const <CounterCartItem>[],
    this.searchQuery = '',
    this.selectedCategory = 'all',
    this.discount = 0,
    this.discountMode = DiscountMode.baht,
    this.discountPercent = 0,
    this.discountError = '',
    this.isSubmitting = false,
    this.errorMessage = '',
    this.lastCompletedBill,
  });

  final PosState posState;
  final List<CounterCartItem> cart;
  final String searchQuery;
  final String selectedCategory;
  final int discount;
  final DiscountMode discountMode;
  final double discountPercent;
  final String discountError;
  final String draftBillId;
  final bool isSubmitting;
  final String errorMessage;
  final BillRecord? lastCompletedBill;

  bool get hasOpenShift => openShiftOf(posState) != null;

  ShopModeProfile get modeProfile => ShopModeProfile.fromShop(posState.shop);

  List<AddonItem> get activeAddons =>
      posState.addons.where((a) => a.active).toList();

  List<String> get categories {
    final seen = <String>{};
    final result = <String>[];
    for (final a in activeAddons) {
      final cat = a.category.trim();
      if (cat.isNotEmpty && seen.add(cat)) {
        result.add(cat);
      }
    }
    return result;
  }

  List<AddonItem> get filteredAddons {
    final q = searchQuery.trim().toLowerCase();
    return activeAddons.where((a) {
      if (selectedCategory != 'all' && a.category.trim() != selectedCategory) {
        return false;
      }
      if (q.isNotEmpty &&
          !a.name.toLowerCase().contains(q) &&
          !a.category.toLowerCase().contains(q) &&
          !a.barcode.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  int get itemCount => cart.fold<int>(0, (sum, i) => sum + i.qty);

  int get rawSubtotal => cart.fold<int>(0, (sum, i) => sum + i.lineTotal);

  /// Computes integer satang discount from a percentage (`0..100`).
  static int calcPercentDiscountSatang(int subtotalSatang, double percent) {
    if (subtotalSatang <= 0 || percent <= 0) return 0;
    return (subtotalSatang * percent / 100).round().clamp(0, subtotalSatang);
  }

  int get clampedDiscount => discountMode == DiscountMode.percent
      ? calcPercentDiscountSatang(rawSubtotal, discountPercent)
      : discount.clamp(0, rawSubtotal);

  CalculatedCounterOrder get calc => calculateCounterOrder(
    shop: posState.shop,
    items: cart,
    discount: clampedDiscount,
  );

  QuickPosState copyWith({
    PosState? posState,
    List<CounterCartItem>? cart,
    String? searchQuery,
    String? selectedCategory,
    int? discount,
    DiscountMode? discountMode,
    double? discountPercent,
    String? discountError,
    String? draftBillId,
    bool? isSubmitting,
    String? errorMessage,
    BillRecord? lastCompletedBill,
    bool clearCompletedBill = false,
  }) => QuickPosState(
    posState: posState ?? this.posState,
    cart: cart ?? this.cart,
    searchQuery: searchQuery ?? this.searchQuery,
    selectedCategory: selectedCategory ?? this.selectedCategory,
    discount: discount ?? this.discount,
    discountMode: discountMode ?? this.discountMode,
    discountPercent: discountPercent ?? this.discountPercent,
    discountError: discountError ?? this.discountError,
    draftBillId: draftBillId ?? this.draftBillId,
    isSubmitting: isSubmitting ?? this.isSubmitting,
    errorMessage: errorMessage ?? this.errorMessage,
    lastCompletedBill: clearCompletedBill
        ? null
        : (lastCompletedBill ?? this.lastCompletedBill),
  );
}
