import 'package:app/core/printer/printer_status_button.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:app/features/setup/presentation/cubit/setup_cubit.dart';
import 'package:app/features/setup/presentation/widgets/setup_catalog_panels.dart';
import 'package:app/features/setup/presentation/widgets/setup_costing_demo_panels.dart';
import 'package:app/features/setup/presentation/widgets/setup_crud_modals.dart';
import 'package:app/features/setup/presentation/widgets/setup_devices_panel.dart';
import 'package:app/features/setup/presentation/widgets/setup_mode_switcher_card.dart';
import 'package:app/features/setup/presentation/widgets/setup_nav_sidebar.dart';
import 'package:app/features/setup/presentation/widgets/setup_owner_login_banner.dart';
import 'package:app/features/setup/presentation/widgets/setup_shop_costing_panels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

export 'package:app/features/setup/presentation/widgets/setup_nav_sidebar.dart'
    show SetupThemeSection;

/// Full store configuration page (`/setup`, driven by [SetupCubit]).
class SetupPage extends StatefulWidget {
  const new({
    this.repo,
    this.initialTab = 'shop',
    this.staffRole = 'owner',
    this.currentStaffId,
    this.onGoShift,
    this.onGoTables,
    super.key,
  });

  final PosRepository? repo;
  final String initialTab;
  final String staffRole;
  final String? currentStaffId;
  final VoidCallback? onGoShift;
  final VoidCallback? onGoTables;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  (String section, Object? item)? _editing;
  (String section, String id, String name)? _deleting;
  bool? _jsonModalIsImport;
  String? _demoConfirmKind;
  (BusinessType next, bool useTables)? _pendingModeSwitch;
  bool _seedOnModeSwitch = false;
  bool _confirmClearSamples = false;

  SetupCubit? _maybeCubit(BuildContext context) {
    try {
      return context.read<SetupCubit>();
    } on Object {
      return null;
    }
  }

  Widget _overlay(BuildContext context, Widget child) => Positioned.fill(
    child: ColoredBox(
      color: context.tokens.scrim,
      child: Center(child: child),
    ),
  );

  Widget _buildModeSwitchConfirm(BuildContext context, SetupCubit cubit) {
    final (next, useTables) = _pendingModeSwitch!;
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    return Confirm(
      key: const ValueKey('setup-mode-switch-confirm'),
      title: 'เปลี่ยนรูปแบบร้านเป็น "${next.label}"?',
      text:
          'ข้อมูลเมนู โต๊ะ และบิลเดิมทั้งหมดจะไม่ถูกลบ '
          'ระบบจะปรับหน้าขายและเมนูนำทางให้เหมาะกับรูปแบบที่เลือก',
      yesLabel: 'ยืนยันเปลี่ยนโหมด',
      yesKey: const ValueKey('setup-mode-confirm-yes-btn'),
      onNo: () => setState(() => _pendingModeSwitch = null),
      onYes: () async {
        final seed = _seedOnModeSwitch;
        setState(() => _pendingModeSwitch = null);
        await cubit.updateShopBusinessType(
          businessType: next,
          generalPosUseTables: useTables,
          seedTemplate: seed,
        );
      },
      child: InkWell(
        borderRadius: BorderRadius.circular(AppDimensions.radiusSm),
        onTap: () => setState(() => _seedOnModeSwitch = !_seedOnModeSwitch),
        child: Row(
          children: [
            Checkbox(
              key: const ValueKey('setup-mode-seed-checkbox'),
              value: _seedOnModeSwitch,
              onChanged: (v) => setState(() => _seedOnModeSwitch = v ?? false),
            ),
            Expanded(
              child: Text(
                'นำเข้าชุดเมนู Template พร้อมขายของโหมดใหม่ด้วย',
                style: tt.bodySmall?.copyWith(color: t.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClearSamplesConfirm(SetupCubit cubit) {
    final s = cubit.state.posState;
    final pkg = s.packages.where((p) => p.isSample).length;
    final ad = s.addons.where((a) => a.isSample).length;
    final tb = s.tables.where((t) => t.isSample).length;
    final qr = s.qrMenuItems.where((m) => m.isSample).length;
    final parts = <String>[
      if (pkg > 0) 'แพ็กเกจ $pkg รายการ',
      if (ad > 0) 'เมนู/สินค้า $ad รายการ',
      if (tb > 0) 'โต๊ะ $tb โต๊ะ',
      if (qr > 0) '$qr เมนู QR',
    ];
    final summary = parts.isEmpty ? 'ข้อมูลตัวอย่างทั้งหมด' : parts.join(', ');
    return Confirm(
      key: const ValueKey('setup-clear-sample-confirm'),
      title: 'ล้างข้อมูลตัวอย่างทั้งหมด?',
      text:
          'ระบบจะลบเฉพาะรายการตัวอย่าง ($summary) '
          'โดยไม่กระทบรายการที่คุณสร้างเองและประวัติบิลขายทั้งหมด',
      yesLabel: 'ล้างข้อมูลตัวอย่าง',
      yesKey: const ValueKey('setup-clear-sample-confirm-yes-btn'),
      danger: true,
      onNo: () => setState(() => _confirmClearSamples = false),
      onYes: () async {
        setState(() => _confirmClearSamples = false);
        await cubit.clearSampleData();
      },
    );
  }

  Widget _buildDemoConfirm(SetupCubit cubit) {
    final kind = _demoConfirmKind!;
    final openCnt = cubit.state.posState.openTables.length;
    final openWarn = openCnt > 0
        ? ' (รวมถึงโต๊ะที่กำลังเปิดอยู่ $openCnt โต๊ะ)'
        : '';
    final (title, text, yesLabel, danger) = switch (kind) {
      'clear' => (
        'เริ่มข้อมูลรายวันใหม่ (0 บิล)?',
        'บิลขาย กะ และสต็อกรายวันทั้งหมด$openWarnจะถูกล้างเป็นศูนย์ '
            '(เมนูและตั้งค่าร้านยังอยู่ครบ)',
        'เริ่มรายวันใหม่',
        true,
      ),
      'advance' => (
        'จำลองข้ามไปวันถัดไป (+1 วัน)?',
        'ระบบจะเลื่อนประวัติบิล กะ และสต็อกย้อนหลังไป 1 วัน '
            'เพื่อเริ่มจำลองวันถัดไป',
        'ข้ามไปวันถัดไป',
        false,
      ),
      _ => (
        'รีเซ็ตข้อมูลตัวอย่าง 30 วัน?',
        'บิลขาย กะ และสต็อกที่ลองแก้ไขไว้จะถูกล้างและสร้างใหม่',
        'รีเซ็ตข้อมูล',
        true,
      ),
    };
    return Confirm(
      title: title,
      text: text,
      yesLabel: yesLabel,
      danger: danger,
      onNo: () => setState(() => _demoConfirmKind = null),
      onYes: () async {
        setState(() => _demoConfirmKind = null);
        switch (kind) {
          case 'clear':
            await cubit.clearDailyTransactions();
          case 'advance':
            await cubit.advanceSimulationDay();
          default:
            await cubit.resetDemoTransactions();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final existing = _maybeCubit(context);
    if (existing == null && widget.repo != null) {
      return BlocProvider(
        create: (_) => SetupCubit(widget.repo!, initialTab: widget.initialTab),
        child: Builder(builder: _buildConsumer),
      );
    }
    return _buildConsumer(context);
  }

  Widget _buildConsumer(
    BuildContext context,
  ) => BlocConsumer<SetupCubit, SetupState>(
    listenWhen: (prev, curr) =>
        curr.toastMessage.isNotEmpty && prev.toastMessage != curr.toastMessage,
    listener: (context, state) {
      showAppToast(context, state.toastMessage);
      context.read<SetupCubit>().clearToast();
    },
    builder: (context, state) {
      final cubit = context.read<SetupCubit>();
      final s = state.posState;
      final effectiveTab = normalizeSetupTab(state.activeTab, s.shop);

      final detail = switch (effectiveTab) {
        'shop' => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SetupModeSwitcherCard(
              posState: s,
              isSaving: state.isSaving,
              onRequestSwitchMode: (next, {required useTables}) => setState(() {
                _pendingModeSwitch = (next, useTables);
                _seedOnModeSwitch = false;
              }),
              onRequestClearSamples: () =>
                  setState(() => _confirmClearSamples = true),
              onGoShift:
                  widget.onGoShift ??
                  () => GoRouter.maybeOf(context)?.go('/shift'),
              onGoTables:
                  widget.onGoTables ??
                  () => GoRouter.maybeOf(context)?.go('/tables'),
            ),
            const SizedBox(height: AppDimensions.space4),
            SetupTemplateImportCard(
              posState: s,
              isSaving: state.isSaving,
              onImportTemplate: cubit.importBusinessTemplate,
            ),
            const SizedBox(height: AppDimensions.space4),
            SetupShopPanel(
              shop: s.shop,
              isSaving: state.isSaving,
              canEditVat: widget.staffRole == 'owner',
              onSave: cubit.saveShop,
            ),
          ],
        ),
        'printer' => SetupPrinterPanel(shop: s.shop),
        'costing' => SetupCostingPanel(
          shop: s.shop,
          totalMonthlyFixedCost: state.totalMonthlyFixedCost,
          isSaving: state.isSaving,
          onSave: cubit.saveCosting,
        ),
        'theme' => const SetupThemeSection(),
        'devices' => SetupDevicesPanel(staffRole: widget.staffRole),
        'demo' => SetupDemoPanel(
          posState: s,
          onExportJson: () => setState(() => _jsonModalIsImport = false),
          onImportJson: () => setState(() => _jsonModalIsImport = true),
          onRequestReset: () => setState(() => _demoConfirmKind = 'reset'),
          onClearDaily: () => setState(() => _demoConfirmKind = 'clear'),
          onAdvanceDay: () => setState(() => _demoConfirmKind = 'advance'),
        ),
        _ => SetupCatalogPanel(
          state: state,
          cubit: cubit,
          staffRole: widget.staffRole,
          onOpenEditor: (sec, it) => setState(() => _editing = (sec, it)),
          onRequestDelete: (sec, id, name) {
            final canDel = cubit.checkCanDelete(
              section: sec,
              id: id,
              currentStaffId: widget.currentStaffId,
            );
            if (canDel) setState(() => _deleting = (sec, id, name));
          },
        ),
      };

      return Stack(
        children: [
          SingleChildScrollView(
            key: const ValueKey('setup-page'),
            padding: const EdgeInsets.all(AppDimensions.space4),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!cubit.canEditSetup) const SetupOwnerLoginBanner(),
                    SetupNavSidebar(
                      state: state,
                      onSelectTab: cubit.setTab,
                      showDemoTab: cubit.isDemoData,
                    ),
                    const SizedBox(height: AppDimensions.space4),
                    detail,
                  ],
                ),
              ),
            ),
          ),
          if (_editing != null)
            _overlay(
              context,
              SingleChildScrollView(
                child: SetupCrudEditorModal(
                  section: _editing!.$1,
                  initialItem: _editing!.$2,
                  cubit: cubit,
                  staffRole: widget.staffRole,
                  onClose: () => setState(() => _editing = null),
                ),
              ),
            ),
          if (_deleting != null)
            _overlay(
              context,
              Confirm(
                title: 'ลบ "${_deleting!.$3}"?',
                text: 'ลบแล้วกู้คืนไม่ได้ ข้อมูลในบิลเก่ายังอยู่ครบ',
                yesLabel: 'ลบรายการ',
                danger: true,
                onNo: () => setState(() => _deleting = null),
                onYes: () async {
                  final d = _deleting!;
                  setState(() => _deleting = null);
                  await cubit.deleteItem(
                    section: d.$1,
                    id: d.$2,
                    currentStaffId: widget.currentStaffId,
                  );
                },
              ),
            ),
          if (state.guardModalMessage.isNotEmpty)
            _overlay(
              context,
              Modal(
                title: 'ไม่สามารถดำเนินการได้',
                onClose: cubit.clearGuardModal,
                footer: [
                  Btn(
                    kind: BtnKind.primary,
                    label: 'เข้าใจแล้ว',
                    onPressed: cubit.clearGuardModal,
                  ),
                ],
                child: Text(state.guardModalMessage),
              ),
            ),
          if (_jsonModalIsImport != null)
            _overlay(
              context,
              SingleChildScrollView(
                child: SetupJsonSnapshotModal(
                  isImport: _jsonModalIsImport!,
                  initialJson: _jsonModalIsImport! ? '' : cubit.exportJson(),
                  onClose: () => setState(() => _jsonModalIsImport = null),
                  onImport: (raw) {
                    final ok = cubit.importJson(raw);
                    if (ok) setState(() => _jsonModalIsImport = null);
                  },
                ),
              ),
            ),
          if (_demoConfirmKind != null)
            _overlay(context, _buildDemoConfirm(cubit)),
          if (_pendingModeSwitch != null)
            _overlay(context, _buildModeSwitchConfirm(context, cubit)),
          if (_confirmClearSamples)
            _overlay(context, _buildClearSamplesConfirm(cubit)),
        ],
      );
    },
  );
}
