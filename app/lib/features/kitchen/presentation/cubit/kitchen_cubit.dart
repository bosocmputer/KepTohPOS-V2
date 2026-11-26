import 'dart:async';

import 'package:app/domain/domain.dart';
import 'package:app/domain/pos_command_exception.dart';
import 'package:app/features/kitchen/presentation/cubit/kitchen_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

export 'package:app/features/kitchen/presentation/cubit/kitchen_state.dart';

/// Cubit driving the Buffet QR Kitchen Display (`/kitchen`).
class KitchenCubit extends Cubit<KitchenState> {
  new({required PosRepository repo, DateTime? now})
    : _repo = repo,
      _knownOrderIds = repo.state.qrOrders.map((o) => o.id).toSet(),
      super(KitchenState(posState: repo.state, now: now)) {
    _sub = _repo.stream.listen(_onPosState);
  }

  final PosRepository _repo;
  final Set<String> _knownOrderIds;
  StreamSubscription<PosState>? _sub;

  void _onPosState(PosState next) {
    if (isClosed) return;
    var newlyArrived = 0;
    for (final order in next.qrOrders) {
      if (_knownOrderIds.add(order.id) && order.status == 'pending') {
        newlyArrived++;
      }
    }
    emit(
      state.copyWith(
        posState: next,
        newOrderAlertCount: state.newOrderAlertCount + newlyArrived,
      ),
    );
  }

  void selectTab(String tab) {
    if (tab == state.selectedTab) return;
    emit(state.copyWith(selectedTab: tab, clearError: true));
  }

  void dismissNewOrderAlert() {
    if (state.newOrderAlertCount == 0) return;
    emit(state.copyWith(newOrderAlertCount: 0));
  }

  void clearError() {
    if (state.error == null) return;
    emit(state.copyWith(clearError: true));
  }

  /// Updates [orderId] to [status] (`'preparing' | 'served' | 'cancelled'`).
  Future<bool> updateOrderStatus(String orderId, String status) async {
    if (state.busyOrderIds.contains(orderId)) return false;
    final nextBusy = <String>{...state.busyOrderIds, orderId};
    emit(state.copyWith(busyOrderIds: nextBusy, clearError: true));
    try {
      await _repo.updateQrOrderStatus(orderId, status);
      return true;
    } on PosCommandException catch (e) {
      if (!isClosed) emit(state.copyWith(error: e.message));
      return false;
    } on Object {
      if (!isClosed) {
        emit(
          state.copyWith(
            error: 'ไม่สามารถอัปเดตสถานะออเดอร์ได้ กรุณาลองใหม่อีกครั้ง',
          ),
        );
      }
      return false;
    } finally {
      if (!isClosed) {
        final cleared = Set<String>.from(state.busyOrderIds)..remove(orderId);
        emit(state.copyWith(posState: _repo.state, busyOrderIds: cleared));
      }
    }
  }

  /// Resolves an open guest service request [requestId].
  Future<bool> resolveServiceRequest(String requestId) async {
    if (state.busyRequestIds.contains(requestId)) return false;
    final nextBusy = <String>{...state.busyRequestIds, requestId};
    emit(state.copyWith(busyRequestIds: nextBusy, clearError: true));
    try {
      await _repo.resolveQrServiceRequest(requestId);
      return true;
    } on PosCommandException catch (e) {
      if (!isClosed) emit(state.copyWith(error: e.message));
      return false;
    } on Object {
      if (!isClosed) {
        emit(
          state.copyWith(
            error: 'ไม่สามารถปิดคำขอบริการได้ กรุณาลองใหม่อีกครั้ง',
          ),
        );
      }
      return false;
    } finally {
      if (!isClosed) {
        final cleared = Set<String>.from(state.busyRequestIds)
          ..remove(requestId);
        emit(state.copyWith(posState: _repo.state, busyRequestIds: cleared));
      }
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    await super.close();
  }
}
