import 'dart:async';

import 'package:app/domain/models.dart';
import 'package:app/domain/pos_setup_commands.dart';
import 'package:app/domain/sales_tax_report.dart';
import 'package:app/domain/stock_balance_ops.dart';

export 'package:app/domain/sales_tax_report.dart';

int _shiftCounter = 0;

String _nextShiftUid(DateTime now) {
  _shiftCounter = (_shiftCounter + 1) & 0xFFFFF;
  final ts = now.millisecondsSinceEpoch.toRadixString(36);
  final tail = ts.length > 4 ? ts.substring(ts.length - 4) : ts;
  return 'sh$tail${_shiftCounter.toRadixString(36).padLeft(4, '0')}';
}

/// Finds the currently open shift (`openShiftOf` in `prototype/index.html`).
ShiftRecord? openShiftOf(PosState s) {
  for (final sh in s.shifts) {
    if (sh.closedAt == null) return sh;
  }
  return null;
}

/// Aggregated shift sales and cash drawer stats (`stats(sh)` in `ShiftView`).
class ShiftStats {
  const new({
    required this.bills,
    required this.cash,
    required this.qr,
    required this.transfer,
    required this.expected,
  });

  final int bills;
  final int cash;
  final int qr;
  final int transfer;
  final int expected;
}

/// Computes [ShiftStats] for [sh] (`stats` in `ShiftView` of `index.html`).
ShiftStats calcShiftStats(PosState s, ShiftRecord sh) {
  var bills = 0;
  var cash = 0;
  var qr = 0;
  var transfer = 0;
  for (final b in s.sales) {
    if (b.shiftId != sh.id || b.voided) continue;
    bills++;
    switch (b.methodType) {
      case 'cash':
        cash += b.total;
      case 'qr':
        qr += b.total;
      case 'transfer' || 'card':
        transfer += b.total;
    }
  }
  return ShiftStats(
    bills: bills,
    cash: cash,
    qr: qr,
    transfer: transfer,
    expected: sh.floatAmount + cash,
  );
}

/// Opens a new shift (`OpenShiftForm` in `prototype/index.html`).
ShiftRecord openShift(
  PosState s, {
  required String staffId,
  required int floatAmount,
  DateTime? now,
  String? id,
}) {
  final current = now ?? DateTime.now();
  final sh = ShiftRecord(
    id: id ?? _nextShiftUid(current),
    staffId: staffId,
    openedAt: current.toUtc().toIso8601String(),
    floatAmount: floatAmount,
  );
  s.shifts.add(sh);
  return sh;
}

/// Closes the currently open shift (`ShiftView` in `prototype/index.html`).
ShiftRecord? closeShift(
  PosState s, {
  required String staffId,
  required int counted,
  DateTime? now,
}) {
  final sh = openShiftOf(s);
  if (sh == null) return null;
  final current = now ?? DateTime.now();
  sh
    ..closedAt = current.toUtc().toIso8601String()
    ..counted = counted
    ..closedBy = staffId;
  return sh;
}

/// Outcome of checking a staff PIN.
enum PinSignInResult {
  /// The PIN was correct and the staff member is now signed in.
  success,

  /// The PIN was wrong.
  invalid,

  /// Too many wrong attempts; the staff member is temporarily locked.
  locked,
}

/// Abstract repository contract for reading [PosState] and running commands.
///
/// Commands return a [Future] because real implementations write to a local
/// database or the network; each one broadcasts on [stream] when it finishes.
abstract class PosRepository implements PosSetupCommands {
  /// Current snapshot of [PosState].
  PosState get state;

  /// Stream of [PosState] updates emitted after every command.
  Stream<PosState> get stream;

  /// Currently logged-in staff member (`null` when signed out).
  StaffMember? get currentStaff;

  /// Whether this is local demo data, where export, import and the simulation
  /// tools are safe. They would overwrite or shift real records otherwise.
  bool get isDemoData;

  /// Whether setup data can be changed now. Real shops need the owner's login.
  bool get canEditSetup;

  /// Whether cost and expense data is loaded. It is withheld from cashiers on
  /// the server, so figures derived from it would be wrong when this is false.
  bool get canReadCosts;

  /// Bills of business day [date], including days before `PosState.rawFrom`
  /// whose raw bills are not in [state]. Throws when it cannot be fetched.
  Future<List<BillRecord>> billsForDay(String date);

  /// Saves kitchen notes on an open table.
  Future<PosState> setTableNotes(String tableId, String notes);

  /// Sends an order round and deducts addon stock.
  Future<PosState> sendOrderRound({
    required DiningTable table,
    required TableTotals cart,
    required StaffMember staff,
    required String timing,
    required String packageId,
    required String notes,
    DateTime? now,
  });

  /// Reduces an already-sent item and restores addon stock.
  Future<PosState> adjustSentItem({
    required String tableId,
    required String kind,
    required String key,
    required int qty,
    required String reason,
    required StaffMember staff,
    DateTime? now,
  });

  /// Settles an order into a bill. [received] is in satang.
  Future<PosState> settleOrder({
    required DiningTable table,
    required TableTotals cart,
    required StaffMember staff,
    required String timing,
    required String packageId,
    required PaymentMethod method,
    required int received,
    required String billId,
    required String notes,
    BankAccountItem? bankAccount,
    String? rounding,
    DateTime? now,
  });

  /// Sells items directly at the counter (without opening a table) and
  /// returns the created [BillRecord].
  Future<BillRecord> sellCounterBill({
    required String billId,
    required List<CounterCartItem> items,
    required String methodId,
    required int received,
    int discount = 0,
    String? bankAccountId,
    String? roundingOverride,
    DateTime? at,
  });

  /// Voids a bill; returns `false` if not permitted, unknown or already voided.
  Future<bool> voidSale({
    required String billId,
    required StaffMember staff,
    required String reason,
    bool allowCashier = false,
    DateTime? now,
  });

  /// Voids [billId] and issues a new bill in its place (new payment method or
  /// tax invoice), owner/manager only. The server must be reachable.
  Future<BillRecord> reissueBill({
    required String billId,
    required String reason,
    String? methodId,
    String? bankAccountId,
  });

  /// Voids [billId] and issues a full tax invoice (ม.86/4) in its place,
  /// owner/manager only. [buyerTaxId] needs [buyerBranch]. Server required.
  Future<BillRecord> issueFullInvoice({
    required String billId,
    required String buyerName,
    required String buyerAddress,
    String? buyerTaxId,
    String? buyerBranch,
  });

  /// Sales-tax rows for `month` (`YYYY-MM`) and the daily per-device summary
  /// for `from`..`to` (`YYYY-MM-DD`); owner/manager, server required.
  Future<List<SalesTaxRow>> getSalesTaxReport(String month);
  Future<List<DeviceDaySummary>> getDailyDeviceSummary(String from, String to);

  /// Cancels an unpaid open table and restores its addon stock.
  Future<PosState> cancelTable(String tableId);

  /// Clears a table whose balance is settled.
  Future<PosState> closeTable(String tableId);

  /// Opens a cash shift unless one is already open. Amounts are in satang.
  Future<PosState> openCashShift({
    required String staffId,
    required int floatAmount,
    DateTime? now,
  });

  /// Closes the open cash shift with the counted cash in satang.
  Future<PosState> closeCashShift({
    required String staffId,
    required int counted,
    DateTime? now,
  });

  /// Saves a new or edited purchase bill; returns `false` if not permitted.
  Future<bool> recordPurchase({
    required String date,
    required String supplierId,
    required List<PurchaseLine> lines,
    required StaffMember staff,
    required String note,
    required DateTime now,
    String? editId,
  });

  /// Deletes a purchase bill; returns `false` if not permitted.
  Future<bool> removePurchase({
    required String purchaseId,
    required StaffMember staff,
  });

  /// Saves new or edited daily expenses; returns `false` if not permitted.
  Future<bool> recordExpenses({
    required String date,
    required List<ExpenseDraftLine> lines,
    required StaffMember staff,
    required DateTime now,
    String? editId,
  });

  /// Deletes a daily expense; returns `false` if not permitted.
  Future<bool> removeExpense({
    required String expenseId,
    required StaffMember staff,
  });

  /// Saves the daily stock count and closes the business day.
  Future<void> saveStockCount({
    required String date,
    required Map<String, String> draftValues,
  });

  /// Reopens a closed day; returns `false` if not permitted.
  Future<bool> reopenDay({required String date, required StaffMember staff});

  /// Adjusts an addon product's sellable stock (`mode`: `'add'` or `'set'`),
  /// restricted to `owner` / `manager`, and returns the updated stock count.
  Future<int> adjustAddonStock({
    required String addonId,
    required String mode,
    required int qty,
    String note = '',
    DateTime? now,
  });

  /// Replaces the Bill-of-Materials recipe lines for [addonId], restricted to
  /// `owner` / `manager`, and returns the number of saved recipe lines.
  Future<int> saveAddonRecipe({
    required String addonId,
    required List<AddonRecipeItem> items,
  });

  /// Saves the theme mode and/or palette to the shop settings.
  Future<void> saveThemePreference({String? mode, String? palette});

  /// Returns the open server session id for [tableId], or `null` if closed.
  String? sessionIdForTable(String tableId);

  /// Returns an active guest QR token for [sessionId], or revokes & reissues
  /// a fresh token when [regenerate] is `true`.
  Future<String> issueTableQrToken(String sessionId, {bool regenerate = false});

  /// Updates a QR kitchen order's status
  /// (`pending | preparing | served | cancelled`).
  Future<void> updateQrOrderStatus(String orderId, String status);

  /// Marks an open QR service request as resolved (`done`).
  Future<void> resolveQrServiceRequest(String requestId);

  /// Adds a new buffet QR menu item.
  Future<void> addQrMenuItem(QrMenuItem item);

  /// Updates an existing buffet QR menu item.
  Future<void> updateQrMenuItem(QrMenuItem item);

  /// Toggles availability of a buffet QR menu item.
  Future<void> toggleQrMenuAvailable(String id, {required bool available});

  /// Deletes a buffet QR menu item.
  Future<void> deleteQrMenuItem(String id);

  /// Checks [pin] for [staffId] and signs that staff member in when correct.
  Future<PinSignInResult> signInWithPin(String staffId, String pin);

  /// Signs out the current staff member.
  Future<void> signOutStaff();

  /// Creates the id for a new bill.
  String newBillId(DateTime now);

  /// Exports the entire current [PosState] snapshot as formatted JSON.
  String exportStateJson();

  /// Replaces the repository's [PosState] from a JSON string snapshot and
  /// broadcasts the imported state to all listeners.
  PosState importStateJson(String rawJson);
}
