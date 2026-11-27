import 'dart:async';

import 'package:app/core/data/supabase/supabase_pos_repository.dart';
import 'package:app/domain/domain.dart';
import 'package:app/domain/pos_command_exception.dart';
import 'package:app/features/setup/presentation/cubit/setup_state.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

export 'package:app/features/setup/presentation/cubit/setup_state.dart';

/// Cubit managing store configuration, catalog CRUD, relational delete guards,
/// and JSON export/import/reset (`SetupView` in `prototype/index.html`).
class SetupCubit extends Cubit<SetupState> {
  new(
    PosRepository repository, {
    String initialTab = 'shop',
    DateTime? now,
    DateTime Function()? clock,
  }) : _repository = repository,
       _clock = clock ?? (() => now ?? DateTime.now()),
       super(
         SetupState(
           posState: repository.state,
           activeTab: normalizeSetupTab(initialTab, repository.state.shop),
         ),
       ) {
    _sub = _repository.stream.listen((s) {
      if (!isClosed) {
        final nextTab = normalizeSetupTab(state.activeTab, s.shop);
        emit(state.copyWith(posState: s, activeTab: nextTab));
      }
    });
  }

  final PosRepository _repository;
  final DateTime Function() _clock;
  StreamSubscription<PosState>? _sub;

  /// Active Supabase shop ID for media uploads, or empty string in mock mode.
  String get shopId => switch (_repository) {
    final SupabasePosRepository r => r.shopId,
    _ => '',
  };

  /// Switches the active setup navigation section.
  void setTab(String tab) {
    final nextTab = normalizeSetupTab(tab, state.posState.shop);
    if (nextTab.isEmpty || nextTab == state.activeTab) return;
    emit(
      state.copyWith(
        activeTab: nextTab,
        searchQuery: '',
        errorMessage: '',
        guardModalMessage: '',
      ),
    );
  }

  /// Updates the search filter query in the current catalog panel.
  void setSearchQuery(String query) {
    if (query != state.searchQuery) emit(state.copyWith(searchQuery: query));
  }

  /// Clears the transient toast notification message.
  void clearToast() {
    if (state.toastMessage.isNotEmpty) emit(state.copyWith(toastMessage: ''));
  }

  /// Clears the active guard warning modal message.
  void clearGuardModal() {
    if (state.guardModalMessage.isNotEmpty) {
      emit(state.copyWith(guardModalMessage: ''));
    }
  }

  /// Clears the active validation error message.
  void clearError() {
    if (state.errorMessage.isNotEmpty) emit(state.copyWith(errorMessage: ''));
  }

  Future<SetupCrudResult> _run(Future<SetupCrudResult> command) async {
    emit(
      state.copyWith(
        status: SetupStatus.saving,
        errorMessage: '',
        guardModalMessage: '',
      ),
    );
    final res = await command;
    emit(
      state.copyWith(
        posState: _repository.state,
        status: res.ok ? SetupStatus.ready : SetupStatus.error,
        toastMessage: res.ok ? res.message : state.toastMessage,
        errorMessage: !res.ok && !res.isGuardBlock ? res.message : '',
        guardModalMessage: !res.ok && res.isGuardBlock ? res.message : '',
      ),
    );
    return res;
  }

  /// Saves general store profile and VAT settings (`ShopForm`).
  Future<SetupCrudResult> saveShop(ShopConfig next) =>
      _run(_repository.saveShopSettings(next));

  /// Saves profit & costing calculation formulas (`CostingForm`).
  Future<SetupCrudResult> saveCosting(ShopConfig next) =>
      _run(_repository.saveCostingSettings(next));

  /// Switches the shop's POS business mode and optionally seeds template items.
  Future<bool> updateShopBusinessType({
    required BusinessType businessType,
    bool generalPosUseTables = false,
    bool seedTemplate = false,
  }) async {
    emit(
      state.copyWith(
        status: SetupStatus.saving,
        errorMessage: '',
        guardModalMessage: '',
      ),
    );
    try {
      await _repository.updateShopBusinessType(
        businessType: businessType,
        generalPosUseTables: generalPosUseTables,
      );
      if (seedTemplate) {
        await _repository.seedBusinessTemplate(businessType);
      }
      if (!isClosed) {
        final nextPos = _repository.state;
        final nextTab = normalizeSetupTab(state.activeTab, nextPos.shop);
        emit(
          state.copyWith(
            posState: nextPos,
            activeTab: nextTab,
            status: SetupStatus.ready,
            toastMessage: 'เปลี่ยนรูปแบบร้านเรียบร้อย',
          ),
        );
      }
      return true;
    } on PosCommandException catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            guardModalMessage: e.message,
          ),
        );
      }
      return false;
    } on Object {
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            guardModalMessage: 'ไม่สามารถเปลี่ยนรูปแบบร้านได้ กรุณาลองใหม่',
          ),
        );
      }
      return false;
    }
  }

  /// Imports a ready-to-sell template catalog (`isSample == false`, `cost = 0`)
  /// with selective section toggles.
  Future<Map<String, int>?> importBusinessTemplate({
    required BusinessType businessType,
    required bool includeAddons,
    required bool includePackages,
    required bool includeTables,
    required bool includeQrMenu,
  }) async {
    emit(
      state.copyWith(
        status: SetupStatus.saving,
        errorMessage: '',
        guardModalMessage: '',
      ),
    );
    try {
      final counts = await _repository.seedBusinessTemplate(
        businessType,
        includeTables: includeTables,
        includePackages: includePackages,
        includeAddons: includeAddons,
        includeQrMenu: includeQrMenu,
      );
      final msg = formatTemplateImportSummary(counts);
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.ready,
            toastMessage: msg,
          ),
        );
      }
      return counts;
    } on PosCommandException catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            guardModalMessage: e.message,
          ),
        );
      }
      return null;
    } on Object {
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            guardModalMessage:
                'ไม่สามารถนำเข้าชุดเมนู Template ได้ กรุณาลองใหม่',
          ),
        );
      }
      return null;
    }
  }

  /// Removes sample catalog items (`isSample == true`) without touching bills.
  Future<bool> clearSampleData() async {
    emit(
      state.copyWith(
        status: SetupStatus.saving,
        errorMessage: '',
        guardModalMessage: '',
      ),
    );
    try {
      final counts = await _repository.clearSampleData();
      final pkg = counts['packages'] ?? 0;
      final ad = counts['addons'] ?? 0;
      final tb = counts['tables'] ?? 0;
      final qr = counts['qr_menu_items'] ?? 0;
      final parts = <String>[
        if (pkg > 0) 'แพ็กเกจ $pkg รายการ',
        if (ad > 0) 'เมนู/สินค้า $ad รายการ',
        if (tb > 0) 'โต๊ะ $tb โต๊ะ',
        if (qr > 0) 'เมนู QR $qr รายการ',
      ];
      final msg = parts.isEmpty
          ? 'ล้างข้อมูลตัวอย่างเรียบร้อย'
          : 'ล้างข้อมูลตัวอย่างเรียบร้อย (${parts.join(', ')})';
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.ready,
            toastMessage: msg,
          ),
        );
      }
      return true;
    } on PosCommandException catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            guardModalMessage: e.message,
          ),
        );
      }
      return false;
    } on Object {
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            guardModalMessage: 'ไม่สามารถล้างข้อมูลตัวอย่างได้ กรุณาลองใหม่',
          ),
        );
      }
      return false;
    }
  }

  /// Validates and saves a [PackageItem].
  Future<SetupCrudResult> upsertPackage(PackageItem item) =>
      _run(_repository.savePackage(item));

  /// Toggles active status on a [PackageItem].
  Future<SetupCrudResult> togglePackageActive(
    PackageItem x, {
    required bool active,
  }) => upsertPackage(x.copyWith(active: active));

  /// Validates and saves an [AddonItem].
  Future<SetupCrudResult> upsertAddon(AddonItem item) =>
      _run(_repository.saveAddon(item));

  /// Replaces the Bill-of-Materials recipe items for [addonId].
  Future<SetupCrudResult> saveAddonRecipe({
    required String addonId,
    required List<AddonRecipeItem> items,
  }) async {
    emit(
      state.copyWith(
        status: SetupStatus.saving,
        errorMessage: '',
        guardModalMessage: '',
      ),
    );
    try {
      await _repository.saveAddonRecipe(addonId: addonId, items: items);
      const res = SetupCrudResult.success('บันทึกสูตรวัตถุดิบเรียบร้อย');
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.ready,
            toastMessage: res.message,
          ),
        );
      }
      return res;
    } on PosCommandException catch (e) {
      final res = SetupCrudResult.failure(e.message);
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            errorMessage: e.message,
          ),
        );
      }
      return res;
    } on Object {
      const res = SetupCrudResult.failure(
        'ไม่สามารถบันทึกสูตรวัตถุดิบได้ กรุณาลองใหม่',
      );
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            errorMessage: res.message,
          ),
        );
      }
      return res;
    }
  }

  /// Toggles active status on an [AddonItem].
  Future<SetupCrudResult> toggleAddonActive(
    AddonItem item, {
    required bool active,
  }) => upsertAddon(item.copyWith(active: active));

  /// Validates and saves an [IngredientItem].
  Future<SetupCrudResult> upsertIngredient(IngredientItem item) =>
      _run(_repository.saveIngredient(item));

  /// Validates and saves a [SupplierItem].
  Future<SetupCrudResult> upsertSupplier(SupplierItem item) =>
      _run(_repository.saveSupplier(item));

  /// Validates and saves a [DiningTable].
  Future<SetupCrudResult> upsertTable(DiningTable item) =>
      _run(_repository.saveDiningTable(item));

  /// Validates and saves a [StaffMember] with active-owner protection.
  Future<SetupCrudResult> upsertStaff(StaffMember item, {String? actorRole}) =>
      _run(_repository.saveStaffMember(item, actorRole: actorRole));

  /// Toggles active status on a [StaffMember] with active-owner protection.
  Future<SetupCrudResult> toggleStaffActive(
    StaffMember item, {
    required bool active,
    String? actorRole,
  }) => upsertStaff(item.copyWith(active: active), actorRole: actorRole);

  /// Validates and saves a [PaymentMethod].
  Future<SetupCrudResult> upsertPayment(PaymentMethod item) =>
      _run(_repository.savePaymentMethod(item));

  /// Toggles active status on a [PaymentMethod].
  Future<SetupCrudResult> togglePaymentActive(
    PaymentMethod item, {
    required bool active,
  }) => upsertPayment(item.copyWith(active: active));

  /// Validates and saves a [BankAccountItem].
  Future<SetupCrudResult> upsertBankAccount(BankAccountItem item) =>
      _run(_repository.saveBankAccount(item));

  /// Toggles active status on a [BankAccountItem].
  Future<SetupCrudResult> toggleBankAccountActive(
    BankAccountItem x, {
    required bool active,
  }) => upsertBankAccount(x.copyWith(active: active));

  /// Validates and saves a [FixedCostItem].
  Future<SetupCrudResult> upsertFixedCost(FixedCostItem item) =>
      _run(_repository.saveFixedCost(item));

  /// Toggles active status on a [FixedCostItem].
  Future<SetupCrudResult> toggleFixedCostActive(
    FixedCostItem item, {
    required bool active,
  }) => upsertFixedCost(item.copyWith(active: active));

  /// Validates and saves an [ExpenseType].
  Future<SetupCrudResult> upsertExpenseType(ExpenseType item) =>
      _run(_repository.saveExpenseType(item));

  /// Validates and saves a [QrMenuItem] (`addQrMenuItem` /
  /// `updateQrMenuItem`).
  Future<SetupCrudResult> upsertQrMenuItem(
    QrMenuItem item, {
    required bool isNew,
  }) async {
    final name = item.name.trim();
    if (name.isEmpty) {
      const res = SetupCrudResult.failure('กรุณากรอกชื่อเมนู');
      emit(
        state.copyWith(status: SetupStatus.error, errorMessage: res.message),
      );
      return res;
    }
    if (item.priceExtra < 0) {
      const res = SetupCrudResult.failure('ราคาเพิ่มพิเศษต้องไม่ติดลบ');
      emit(
        state.copyWith(status: SetupStatus.error, errorMessage: res.message),
      );
      return res;
    }
    if (item.maxPerRound < 1 || item.maxPerRound > 50) {
      const res = SetupCrudResult.failure(
        'จำนวนสูงสุดต่อรอบต้องอยู่ระหว่าง 1–50',
      );
      emit(
        state.copyWith(status: SetupStatus.error, errorMessage: res.message),
      );
      return res;
    }
    final normalized = item.copyWith(
      name: name,
      category: item.category.trim().isEmpty ? 'ทั่วไป' : item.category.trim(),
      description: item.description.trim(),
      isSample: false,
    );
    emit(
      state.copyWith(
        status: SetupStatus.saving,
        errorMessage: '',
        guardModalMessage: '',
      ),
    );
    try {
      if (isNew) {
        await _repository.addQrMenuItem(normalized);
      } else {
        await _repository.updateQrMenuItem(normalized);
      }
      const res = SetupCrudResult.success('บันทึกเมนูสั่งผ่าน QR เรียบร้อย');
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.ready,
            toastMessage: res.message,
          ),
        );
      }
      return res;
    } on PosCommandException catch (e) {
      final res = SetupCrudResult.failure(e.message);
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            errorMessage: e.message,
          ),
        );
      }
      return res;
    } on Object {
      const res = SetupCrudResult.failure(
        'ไม่สามารถบันทึกเมนูสั่งผ่าน QR ได้ กรุณาลองใหม่',
      );
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            errorMessage: res.message,
          ),
        );
      }
      return res;
    }
  }

  /// Toggles availability (`มีของ` / `หมด`) of a [QrMenuItem] in one click.
  Future<SetupCrudResult> toggleQrMenuAvailable(
    String id, {
    required bool available,
  }) async {
    emit(
      state.copyWith(
        status: SetupStatus.saving,
        errorMessage: '',
        guardModalMessage: '',
      ),
    );
    try {
      await _repository.toggleQrMenuAvailable(id, available: available);
      final msg = available ? 'เปิดเมนู (มีของ) แล้ว' : 'ปิดเมนู (หมด) แล้ว';
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.ready,
            toastMessage: msg,
          ),
        );
      }
      return SetupCrudResult.success(msg);
    } on PosCommandException catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            guardModalMessage: e.message,
          ),
        );
      }
      return SetupCrudResult.failure(e.message, guard: true);
    } on Object {
      const msg = 'ไม่สามารถอัปเดตสถานะเมนูได้ กรุณาลองใหม่';
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            guardModalMessage: msg,
          ),
        );
      }
      return const SetupCrudResult.failure(msg, guard: true);
    }
  }

  /// Deletes a [QrMenuItem] by [id].
  Future<SetupCrudResult> deleteQrMenuItem(String id) async {
    emit(
      state.copyWith(
        status: SetupStatus.saving,
        errorMessage: '',
        guardModalMessage: '',
      ),
    );
    try {
      await _repository.deleteQrMenuItem(id);
      const res = SetupCrudResult.success('ลบเมนูสั่งผ่าน QR เรียบร้อย');
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.ready,
            toastMessage: res.message,
          ),
        );
      }
      return res;
    } on PosCommandException catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            guardModalMessage: e.message,
          ),
        );
      }
      return SetupCrudResult.failure(e.message, guard: true);
    } on Object {
      const msg = 'ไม่สามารถลบเมนูสั่งผ่าน QR ได้ กรุณาลองใหม่';
      if (!isClosed) {
        emit(
          state.copyWith(
            posState: _repository.state,
            status: SetupStatus.error,
            guardModalMessage: msg,
          ),
        );
      }
      return const SetupCrudResult.failure(msg, guard: true);
    }
  }

  /// Checks whether deleting [id] in [section] is blocked before showing
  /// confirmation. If blocked, emits `guardModalMessage` and returns `false`.
  bool checkCanDelete({
    required String section,
    required String id,
    String? currentStaffId,
  }) {
    final guard = checkSetupDeleteGuard(
      state.posState,
      section: section,
      id: id,
      currentStaffId: currentStaffId,
    );
    if (guard != null) {
      emit(state.copyWith(guardModalMessage: guard));
      return false;
    }
    return true;
  }

  /// Deletes an item by [id] from [section] after confirmation.
  Future<SetupCrudResult> deleteItem({
    required String section,
    required String id,
    String? currentStaffId,
  }) async {
    if (section == 'qrMenu') return await deleteQrMenuItem(id);
    if (section == 'ingredients') {
      final usedNames = ingredientUsedMenuNames(state.posState, id);
      if (usedNames.isNotEmpty) {
        final msg =
            'ลบไม่ได้: วัตถุดิบนี้ยังถูกใช้ในสูตรของเมนู '
            '${usedNames.join(', ')}';
        emit(state.copyWith(guardModalMessage: msg));
        return SetupCrudResult.failure(msg, guard: true);
      }
    }
    final res = await _run(
      _repository.deleteSetupItem(
        section: section,
        id: id,
        currentStaffId: currentStaffId,
      ),
    );
    if (section == 'ingredients' &&
        !res.ok &&
        !res.isGuardBlock &&
        (res.message.contains('23503') ||
            res.message.contains('ใช้ข้อมูลนี้อยู่'))) {
      final usedNames = ingredientUsedMenuNames(state.posState, id);
      final msg = usedNames.isNotEmpty
          ? 'ลบไม่ได้: วัตถุดิบนี้ยังถูกใช้ในสูตรของเมนู '
                '${usedNames.join(', ')}'
          : 'ลบไม่ได้: วัตถุดิบนี้ยังถูกใช้ในสูตรของเมนูอยู่ '
                'กรุณาลบออกจากสูตรก่อน';
      emit(state.copyWith(errorMessage: '', guardModalMessage: msg));
      return SetupCrudResult.failure(msg, guard: true);
    }
    return res;
  }

  /// Resets 30-day demo transactions while preserving catalog setup.
  Future<SetupCrudResult> resetDemoTransactions() =>
      _run(_repository.resetDemoData(_clock()));

  /// Clears all daily transactions to zero while keeping master catalogs.
  Future<SetupCrudResult> clearDailyTransactions() =>
      _run(_repository.clearDailyData(_clock()));

  /// Advances the simulated calendar by 1 day (shifts recorded history -1 day).
  Future<SetupCrudResult> advanceSimulationDay() =>
      _run(_repository.advanceSimulationDay());

  /// Whether setup changes can be saved right now.
  bool get canEditSetup => _repository.canEditSetup;

  /// Whether export, import and the simulation tools are available.
  bool get isDemoData => _repository.isDemoData;

  /// Exports the entire [PosState] as formatted JSON.
  String exportJson() => _repository.exportStateJson();

  /// Imports a full [PosState] JSON snapshot into the repository.
  bool importJson(String rawJson) {
    try {
      emit(state.copyWith(status: SetupStatus.saving, errorMessage: ''));
      final next = _repository.importStateJson(rawJson);
      emit(
        state.copyWith(
          posState: next,
          status: SetupStatus.ready,
          toastMessage: 'นำเข้าข้อมูล JSON เรียบร้อย',
        ),
      );
      return true;
    } on Object {
      emit(
        state.copyWith(
          status: SetupStatus.error,
          guardModalMessage: 'รูปแบบไฟล์ JSON ไม่ถูกต้อง กรุณาตรวจสอบอีกครั้ง',
        ),
      );
      return false;
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    await super.close();
  }
}
