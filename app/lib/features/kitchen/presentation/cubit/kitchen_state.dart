import 'package:app/domain/domain.dart';
import 'package:flutter/foundation.dart';

/// State for `KitchenCubit` managing live QR kitchen orders and service calls.
@immutable
class KitchenState {
  const new({
    required this.posState,
    this.selectedTab = 'pending',
    this.busyOrderIds = const <String>{},
    this.busyRequestIds = const <String>{},
    this.newOrderAlertCount = 0,
    this.error,
    this.now,
  });

  final PosState posState;

  /// Active order filter tab: `'pending' | 'preparing' | 'served' | 'all'`.
  final String selectedTab;

  /// Order IDs currently undergoing a status update.
  final Set<String> busyOrderIds;

  /// Service request IDs currently being resolved.
  final Set<String> busyRequestIds;

  /// Count of newly arrived `pending` QR orders since last dismiss.
  final int newOrderAlertCount;

  /// Latest user-facing error message, if any.
  final String? error;

  /// Optional deterministic reference time for tests.
  final DateTime? now;

  /// Open guest service requests sorted oldest-first (FIFO).
  List<QrServiceRequestRecord> get openServiceRequests {
    final open =
        posState.qrServiceRequests.where((r) => r.status == 'open').toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return open;
  }

  int get pendingCount =>
      posState.qrOrders.where((o) => o.status == 'pending').length;

  int get preparingCount =>
      posState.qrOrders.where((o) => o.status == 'preparing').length;

  int get servedCount =>
      posState.qrOrders.where((o) => o.status == 'served').length;

  int get totalCount => posState.qrOrders.length;

  /// Orders matching [selectedTab].
  ///
  /// Active kitchen queues (`pending`, `preparing`) are sorted oldest-first
  /// (FIFO) for kitchen fairness; `served` and `all` are sorted newest-first.
  List<QrOrderRecord> get filteredOrders {
    final list = selectedTab == 'all'
        ? List<QrOrderRecord>.from(posState.qrOrders)
        : posState.qrOrders.where((o) => o.status == selectedTab).toList();
    if (selectedTab == 'pending' || selectedTab == 'preparing') {
      list.sort((a, b) {
        final cmp = a.createdAt.compareTo(b.createdAt);
        return cmp != 0 ? cmp : a.orderNo.compareTo(b.orderNo);
      });
    } else {
      list.sort((a, b) {
        final cmp = b.createdAt.compareTo(a.createdAt);
        return cmp != 0 ? cmp : b.orderNo.compareTo(a.orderNo);
      });
    }
    return list;
  }

  KitchenState copyWith({
    PosState? posState,
    String? selectedTab,
    Set<String>? busyOrderIds,
    Set<String>? busyRequestIds,
    int? newOrderAlertCount,
    String? error,
    bool clearError = false,
    DateTime? now,
  }) => KitchenState(
    posState: posState ?? this.posState,
    selectedTab: selectedTab ?? this.selectedTab,
    busyOrderIds: busyOrderIds ?? this.busyOrderIds,
    busyRequestIds: busyRequestIds ?? this.busyRequestIds,
    newOrderAlertCount: newOrderAlertCount ?? this.newOrderAlertCount,
    error: clearError ? null : (error ?? this.error),
    now: now ?? this.now,
  );
}
