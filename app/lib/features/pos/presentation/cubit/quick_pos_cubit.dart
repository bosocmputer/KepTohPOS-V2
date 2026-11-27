import 'dart:async';

import 'package:app/domain/domain.dart';
import 'package:app/domain/pos_command_exception.dart';
import 'package:app/features/pos/presentation/cubit/quick_pos_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

export 'package:app/features/pos/presentation/cubit/quick_pos_state.dart';

/// State manager for Quick Counter POS (`/pos`).
class QuickPosCubit extends Cubit<QuickPosState> {
  new(this._repo, {DateTime Function()? clock, DateTime? now})
    : _clock = clock ?? (now != null ? () => now : DateTime.now),
      super(
        QuickPosState(
          posState: _repo.state,
          draftBillId: _repo.newBillId(
            (clock ?? (now != null ? () => now : DateTime.now))(),
          ),
        ),
      ) {
    _sub = _repo.stream.listen((nextPos) {
      if (isClosed) return;
      emit(state.copyWith(posState: nextPos));
    });
  }

  static const int maxItemNoteLength = 120;

  final PosRepository _repo;
  final DateTime Function() _clock;
  StreamSubscription<PosState>? _sub;

  static String _modifierSignature(List<SelectedModifier> modifiers) {
    if (modifiers.isEmpty) return '';
    final keys = <String>[
      for (final m in modifiers) '${m.groupId}:${m.optionId}',
    ]..sort();
    return keys.join('|');
  }

  static String _normalizeNote(String raw) {
    final trimmed = raw.trim();
    if (trimmed.length <= maxItemNoteLength) return trimmed;
    return trimmed.substring(0, maxItemNoteLength);
  }

  int _recomputeDiscount(
    int nextSubtotal, {
    DiscountMode? mode,
    int? bahtDiscount,
    double? percent,
  }) {
    final effectiveMode = mode ?? state.discountMode;
    if (effectiveMode == DiscountMode.percent) {
      return QuickPosState.calcPercentDiscountSatang(
        nextSubtotal,
        percent ?? state.discountPercent,
      );
    }
    return (bahtDiscount ?? state.discount).clamp(0, nextSubtotal);
  }

  void setSearchQuery(String q) {
    emit(state.copyWith(searchQuery: q));
  }

  void setCategory(String cat) {
    emit(state.copyWith(selectedCategory: cat));
  }

  void addItem(
    AddonItem addon, {
    List<SelectedModifier> modifiers = const <SelectedModifier>[],
    int qty = 1,
    String note = '',
  }) {
    if (qty <= 0) return;
    final sig = _modifierSignature(modifiers);
    final normalizedNote = _normalizeNote(note);
    final nextCart = List<CounterCartItem>.from(state.cart);
    final existingIdx = nextCart.indexWhere(
      (i) =>
          i.addonId == addon.id &&
          _modifierSignature(i.modifiers) == sig &&
          i.note.trim() == normalizedNote,
    );
    if (existingIdx >= 0) {
      final prev = nextCart[existingIdx];
      nextCart[existingIdx] = prev.copyWith(qty: prev.qty + qty);
    } else {
      nextCart.add(
        CounterCartItem(
          addonId: addon.id,
          addonName: addon.name,
          basePrice: addon.price,
          cost: addon.cost,
          qty: qty,
          modifiers: List<SelectedModifier>.unmodifiable(modifiers),
          note: normalizedNote,
        ),
      );
    }
    final nextSubtotal = nextCart.fold<int>(0, (sum, i) => sum + i.lineTotal);
    emit(
      state.copyWith(
        cart: nextCart,
        discount: _recomputeDiscount(nextSubtotal),
        errorMessage: '',
      ),
    );
  }

  void updateCartNote(int index, String note) {
    if (index < 0 || index >= state.cart.length) return;
    final normalized = _normalizeNote(note);
    final nextCart = List<CounterCartItem>.from(state.cart);
    nextCart[index] = nextCart[index].copyWith(note: normalized);
    emit(state.copyWith(cart: nextCart, errorMessage: ''));
  }

  void updateCartQty(int index, int delta) {
    if (index < 0 || index >= state.cart.length) return;
    final nextCart = List<CounterCartItem>.from(state.cart);
    final nextQty = nextCart[index].qty + delta;
    if (nextQty <= 0) {
      nextCart.removeAt(index);
    } else {
      nextCart[index] = nextCart[index].copyWith(qty: nextQty);
    }
    final nextSubtotal = nextCart.fold<int>(0, (sum, i) => sum + i.lineTotal);
    emit(
      state.copyWith(
        cart: nextCart,
        discount: _recomputeDiscount(nextSubtotal),
        discountError: nextCart.isEmpty ? '' : state.discountError,
        errorMessage: '',
      ),
    );
  }

  void removeCartItem(int index) {
    if (index < 0 || index >= state.cart.length) return;
    final nextCart = List<CounterCartItem>.from(state.cart)..removeAt(index);
    final nextSubtotal = nextCart.fold<int>(0, (sum, i) => sum + i.lineTotal);
    emit(
      state.copyWith(
        cart: nextCart,
        discount: _recomputeDiscount(nextSubtotal),
        discountError: nextCart.isEmpty ? '' : state.discountError,
        errorMessage: '',
      ),
    );
  }

  void clearCart() {
    emit(
      state.copyWith(
        cart: const <CounterCartItem>[],
        discount: 0,
        discountPercent: 0,
        discountError: '',
        errorMessage: '',
      ),
    );
  }

  void setDiscountMode(DiscountMode mode) {
    if (mode == state.discountMode) return;
    emit(
      state.copyWith(
        discountMode: mode,
        discount: 0,
        discountPercent: 0,
        discountError: '',
      ),
    );
  }

  void setDiscountBaht(String rawText) {
    final trimmed = rawText.trim().replaceAll(',', '');
    if (trimmed.isEmpty) {
      emit(
        state.copyWith(
          discountMode: DiscountMode.baht,
          discount: 0,
          discountPercent: 0,
          discountError: '',
        ),
      );
      return;
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) {
      emit(
        state.copyWith(
          discountMode: DiscountMode.baht,
          discount: 0,
          discountPercent: 0,
          discountError: 'กรุณาระบุส่วนลดเป็นตัวเลข',
        ),
      );
      return;
    }
    if (parsed < 0) {
      emit(
        state.copyWith(
          discountMode: DiscountMode.baht,
          discount: 0,
          discountPercent: 0,
          discountError: 'ส่วนลดต้องไม่ติดลบ',
        ),
      );
      return;
    }
    final satang = satangFromBaht(parsed);
    final maxSub = state.rawSubtotal;
    if (satang > maxSub) {
      emit(
        state.copyWith(
          discountMode: DiscountMode.baht,
          discount: maxSub,
          discountPercent: 0,
          discountError: 'ส่วนลดต้องไม่เกินยอดรวมสินค้า',
        ),
      );
      return;
    }
    emit(
      state.copyWith(
        discountMode: DiscountMode.baht,
        discount: satang,
        discountPercent: 0,
        discountError: '',
      ),
    );
  }

  void setDiscountPercent(String rawText) {
    final trimmed = rawText.trim().replaceAll(',', '');
    if (trimmed.isEmpty) {
      emit(
        state.copyWith(
          discountMode: DiscountMode.percent,
          discountPercent: 0,
          discount: 0,
          discountError: '',
        ),
      );
      return;
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) {
      emit(
        state.copyWith(
          discountMode: DiscountMode.percent,
          discountPercent: 0,
          discount: 0,
          discountError: 'กรุณาระบุส่วนลดเป็นตัวเลข',
        ),
      );
      return;
    }
    if (parsed < 0) {
      emit(
        state.copyWith(
          discountMode: DiscountMode.percent,
          discountPercent: 0,
          discount: 0,
          discountError: 'ส่วนลดต้องไม่ติดลบ',
        ),
      );
      return;
    }
    if (parsed > 100) {
      emit(
        state.copyWith(
          discountMode: DiscountMode.percent,
          discountPercent: 0,
          discount: 0,
          discountError: 'ส่วนลดต้องไม่เกิน 100%',
        ),
      );
      return;
    }
    final satang = QuickPosState.calcPercentDiscountSatang(
      state.rawSubtotal,
      parsed,
    );
    emit(
      state.copyWith(
        discountMode: DiscountMode.percent,
        discountPercent: parsed,
        discount: satang,
        discountError: '',
      ),
    );
  }

  void applyPresetPercent(int pct) {
    setDiscountPercent('$pct');
  }

  Future<BillRecord?> submitSale({
    required String methodId,
    required int received,
    String? bankAccountId,
  }) async {
    if (state.isSubmitting) return null;
    if (!state.hasOpenShift) {
      emit(
        state.copyWith(errorMessage: 'ยังไม่เปิดกะ กรุณาเปิดกะก่อนเริ่มขาย'),
      );
      return null;
    }
    emit(state.copyWith(isSubmitting: true, errorMessage: ''));
    try {
      final bill = await _repo.sellCounterBill(
        billId: state.draftBillId,
        items: state.cart,
        methodId: methodId,
        received: received,
        discount: state.clampedDiscount,
        bankAccountId: bankAccountId,
        at: _clock(),
      );
      emit(
        state.copyWith(
          posState: _repo.state,
          cart: const <CounterCartItem>[],
          discount: 0,
          discountPercent: 0,
          discountError: '',
          draftBillId: _repo.newBillId(_clock()),
          isSubmitting: false,
          errorMessage: '',
          lastCompletedBill: bill,
        ),
      );
      return bill;
    } on PosCommandException catch (e) {
      emit(state.copyWith(isSubmitting: false, errorMessage: e.message));
      return null;
    } on Object catch (e) {
      emit(state.copyWith(isSubmitting: false, errorMessage: e.toString()));
      return null;
    }
  }

  void dismissCompletedBill() {
    emit(state.copyWith(clearCompletedBill: true));
  }

  Future<void> dismissSetupGuide() => _repo.dismissSetupGuide();

  @override
  Future<void> close() async {
    await _sub?.cancel();
    await super.close();
  }
}
