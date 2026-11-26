import 'package:app/domain/domain.dart';
import 'package:app/domain/pos_command_exception.dart';
import 'package:app/domain/setup_shop_ops.dart';

/// In-memory implementation of [PosRepository] setup and QR menu commands.
mixin MockPosSetupCommands implements PosRepository {
  /// Applies [mutator] to a copy of the state and broadcasts the result.
  PosState update(void Function(PosState s) mutator);

  Future<SetupCrudResult> _run(
    SetupCrudResult Function(PosState s) mutator,
  ) async {
    late SetupCrudResult result;
    update((s) => result = mutator(s));
    return result;
  }

  @override
  Future<SetupCrudResult> saveShopSettings(ShopConfig next) =>
      _run((s) => saveShopInState(s, next));

  @override
  Future<SetupCrudResult> saveCostingSettings(ShopConfig next) =>
      _run((s) => saveCostingInState(s, next));

  @override
  Future<SetupCrudResult> savePackage(PackageItem item) =>
      _run((s) => upsertPackageInState(s, item));

  @override
  Future<SetupCrudResult> saveAddon(AddonItem item) =>
      _run((s) => upsertAddonInState(s, item));

  @override
  Future<SetupCrudResult> saveIngredient(IngredientItem item) =>
      _run((s) => upsertIngredientInState(s, item));

  @override
  Future<SetupCrudResult> saveSupplier(SupplierItem item) =>
      _run((s) => upsertSupplierInState(s, item));

  @override
  Future<SetupCrudResult> saveDiningTable(DiningTable item) =>
      _run((s) => upsertTableInState(s, item));

  @override
  Future<SetupCrudResult> saveStaffMember(
    StaffMember item, {
    String? actorRole,
  }) => _run((s) => upsertStaffInState(s, item, actorRole: actorRole));

  @override
  Future<SetupCrudResult> savePaymentMethod(PaymentMethod item) =>
      _run((s) => upsertPaymentInState(s, item));

  @override
  Future<SetupCrudResult> saveBankAccount(BankAccountItem item) =>
      _run((s) => upsertBankAccountInState(s, item));

  @override
  Future<SetupCrudResult> saveFixedCost(FixedCostItem item) =>
      _run((s) => upsertFixedCostInState(s, item));

  @override
  Future<SetupCrudResult> saveExpenseType(ExpenseType item) =>
      _run((s) => upsertExpenseTypeInState(s, item));

  @override
  Future<SetupCrudResult> deleteSetupItem({
    required String section,
    required String id,
    String? currentStaffId,
  }) => _run(
    (s) => deleteFromSetupSection(
      s,
      section: section,
      id: id,
      currentStaffId: currentStaffId,
    ),
  );

  @override
  Future<SetupCrudResult> resetDemoData(DateTime now) => _run((s) {
    resetDemoTransactionsInState(s, now: now);
    return const SetupCrudResult.success(
      'รีเซ็ตข้อมูลตัวอย่าง 30 วันเรียบร้อย',
    );
  });

  @override
  Future<SetupCrudResult> clearDailyData(DateTime now) =>
      _run((s) => clearDailyTransactionsInState(s, now: now));

  @override
  Future<SetupCrudResult> advanceSimulationDay() =>
      _run(advanceSimulationDayInState);

  @override
  Future<void> updateShopBusinessType({
    required BusinessType businessType,
    bool generalPosUseTables = false,
  }) async {
    update(
      (s) => updateShopBusinessTypeInState(
        s,
        businessType: businessType,
        generalPosUseTables: generalPosUseTables,
      ),
    );
  }

  @override
  Future<Map<String, int>> seedBusinessTemplate(
    BusinessType businessType, {
    bool asSample = false,
    bool includeTables = true,
    bool includePackages = true,
    bool includeAddons = true,
    bool includeQrMenu = true,
  }) async {
    late Map<String, int> counts;
    update(
      (s) => counts = seedBusinessTemplateInState(
        s,
        businessType,
        asSample: asSample,
        includeTables: includeTables,
        includePackages: includePackages,
        includeAddons: includeAddons,
        includeQrMenu: includeQrMenu,
      ),
    );
    return counts;
  }

  @override
  Future<Map<String, int>> clearSampleData() async {
    late Map<String, int> counts;
    update((s) => counts = clearSampleDataInState(s));
    return counts;
  }

  @override
  Future<void> dismissSetupGuide() async {
    update((s) => s.shop = s.shop.copyWith(setupGuideDismissed: true));
  }

  @override
  Future<void> addQrMenuItem(QrMenuItem item) async {
    final name = item.name.trim();
    if (name.isEmpty) {
      throw const PosCommandException('กรุณากรอกชื่อเมนู');
    }
    update((s) {
      final id = item.id.trim().isNotEmpty
          ? item.id.trim()
          : 'qrm-${DateTime.now().microsecondsSinceEpoch}';
      final normalized = item.copyWith(
        id: id,
        name: name,
        category: item.category.trim().isEmpty
            ? 'ทั่วไป'
            : item.category.trim(),
        description: item.description.trim(),
        priceExtra: item.priceExtra < 0 ? 0 : item.priceExtra,
        imageUrl: item.imageUrl.trim(),
      );
      s.qrMenuItems.add(normalized);
      s.qrMenuItems.sort((a, b) {
        final cmp = a.sortOrder.compareTo(b.sortOrder);
        return cmp != 0 ? cmp : a.name.compareTo(b.name);
      });
    });
  }

  @override
  Future<void> updateQrMenuItem(QrMenuItem item) async {
    final name = item.name.trim();
    if (name.isEmpty) {
      throw const PosCommandException('กรุณากรอกชื่อเมนู');
    }
    update((s) {
      final idx = s.qrMenuItems.indexWhere((q) => q.id == item.id);
      if (idx < 0) {
        throw const PosCommandException('ไม่พบเมนูที่ต้องการแก้ไข');
      }
      s.qrMenuItems[idx] = item.copyWith(
        name: name,
        category: item.category.trim().isEmpty
            ? 'ทั่วไป'
            : item.category.trim(),
        description: item.description.trim(),
        priceExtra: item.priceExtra < 0 ? 0 : item.priceExtra,
        imageUrl: item.imageUrl.trim(),
      );
      s.qrMenuItems.sort((a, b) {
        final cmp = a.sortOrder.compareTo(b.sortOrder);
        return cmp != 0 ? cmp : a.name.compareTo(b.name);
      });
    });
  }

  @override
  Future<void> toggleQrMenuAvailable(
    String id, {
    required bool available,
  }) async {
    update((s) {
      final idx = s.qrMenuItems.indexWhere((q) => q.id == id);
      if (idx < 0) {
        throw const PosCommandException('ไม่พบเมนูที่ระบุ');
      }
      s.qrMenuItems[idx] = s.qrMenuItems[idx].copyWith(available: available);
    });
  }

  @override
  Future<void> deleteQrMenuItem(String id) async {
    update((s) => s.qrMenuItems.removeWhere((q) => q.id == id));
  }
}
