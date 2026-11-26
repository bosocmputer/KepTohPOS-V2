import 'dart:async';

import 'package:app/core/printer/printer_hub_modal.dart';
import 'package:app/core/theme/tokens.dart';
import 'package:app/core/utils/formatters.dart';
import 'package:app/core/widgets/widgets.dart';
import 'package:app/domain/domain.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Resolves the origin used to construct guest self-order QR links.
String resolveTableQrBaseOrigin([String? override]) {
  final candidate = override?.trim();
  if (candidate != null && candidate.isNotEmpty) {
    return candidate.endsWith('/')
        ? candidate.substring(0, candidate.length - 1)
        : candidate;
  }
  final base = Uri.base;
  if ((base.scheme == 'http' || base.scheme == 'https') &&
      base.host.isNotEmpty) {
    return base.origin;
  }
  return 'https://keptoh.app';
}

/// Builds the full guest QR self-order URL for a table session token.
String buildTableQrUrl(String token, {String? baseOrigin}) =>
    '${resolveTableQrBaseOrigin(baseOrigin)}/qr/?t=$token';

/// Computes the dining deadline (`eatUntil`) for an open table if the shop has
/// buffet timers enabled and the package has a positive `timeLimit`.
DateTime? computeTableEatUntil(PosState posState, OpenTableState openTable) {
  if (!posState.shop.useTimer) return null;
  final pkg = posState.packages
      .where((p) => p.id == openTable.packageId)
      .firstOrNull;
  if (pkg == null || pkg.timeLimit <= 0) return null;
  final opened = DateTime.tryParse(openTable.openedAt);
  if (opened == null) return null;
  return opened.add(Duration(minutes: pkg.timeLimit));
}

/// Modal dialog displaying the dynamic guest self-ordering QR code for an open
/// buffet table, with Copy Link, Thermal Print, and Confirmed Regenerate tools.
class TableQrModal extends StatefulWidget {
  const new({
    required this.shop,
    required this.tableName,
    required this.packageName,
    required this.openedAt,
    required this.sessionId,
    required this.onIssueToken,
    required this.onClose,
    super.key,
    this.eatUntil,
    this.onPrintTicket,
    this.baseOrigin,
    this.fixedNow,
  });

  final ShopConfig shop;
  final String tableName;
  final String packageName;
  final DateTime openedAt;
  final DateTime? eatUntil;
  final String sessionId;
  final Future<String> Function({bool regenerate}) onIssueToken;
  final VoidCallback onClose;
  final Future<void> Function(String qrUrl)? onPrintTicket;
  final String? baseOrigin;
  final DateTime? fixedNow;

  @override
  State<TableQrModal> createState() => _TableQrModalState();
}

class _TableQrModalState extends State<TableQrModal> {
  String? _token;
  String? _error;
  bool _loading = true;
  bool _printing = false;
  bool _confirmRegenerate = false;
  bool _copiedFeedback = false;
  Timer? _clockTimer;
  Timer? _copyTimer;

  String? get _qrUrl => _token == null || _token!.isEmpty
      ? null
      : buildTableQrUrl(_token!, baseOrigin: widget.baseOrigin);

  @override
  void initState() {
    super.initState();
    unawaited(_issueToken(regenerate: false));
    if (widget.eatUntil != null && widget.fixedNow == null) {
      _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _copyTimer?.cancel();
    super.dispose();
  }

  Future<void> _issueToken({required bool regenerate}) async {
    setState(() {
      _loading = true;
      _error = null;
      if (regenerate) _copiedFeedback = false;
    });
    try {
      final token = await widget.onIssueToken(regenerate: regenerate);
      if (!mounted) return;
      setState(() {
        _token = token;
        _loading = false;
      });
      if (regenerate) {
        showAppToast(context, 'สร้าง QR โต๊ะ ${widget.tableName} ใหม่แล้ว');
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString().isNotEmpty
            ? e.toString()
            : 'ไม่สามารถสร้าง QR โต๊ะได้ กรุณาลองใหม่';
      });
    }
  }

  Future<void> _copyLink() async {
    final url = _qrUrl;
    if (url == null) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    _copyTimer?.cancel();
    setState(() => _copiedFeedback = true);
    showAppToast(context, 'คัดลอกลิงก์ QR แล้ว');
    _copyTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _copiedFeedback = false);
    });
  }

  Future<void> _printTicket() async {
    final url = _qrUrl;
    if (url == null || _printing) return;
    setState(() => _printing = true);
    try {
      if (widget.onPrintTicket != null) {
        await widget.onPrintTicket!(url);
      } else {
        await printTableQrTicketWithHub(
          context,
          shop: widget.shop,
          tableName: widget.tableName,
          packageName: widget.packageName,
          openedAt: widget.openedAt,
          eatUntil: widget.eatUntil,
          qrUrl: url,
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  (String label, PillTone tone) _remainingTimeStatus() {
    final eatUntil = widget.eatUntil;
    if (eatUntil == null) return ('ไม่จำกัดเวลา', PillTone.neutral);
    final now = widget.fixedNow ?? DateTime.now();
    final diffMin = eatUntil.difference(now).inMinutes;
    final deadline = thTime(eatUntil.toUtc().toIso8601String());
    if (diffMin <= 0) {
      return ('เกินเวลา ${diffMin.abs()} นาที · ครบ $deadline', PillTone.red);
    }
    final hrs = diffMin ~/ 60;
    final mins = diffMin % 60;
    final remText = hrs > 0
        ? (mins > 0 ? 'เหลือ $hrs ชม. $mins น.' : 'เหลือ $hrs ชม.')
        : 'เหลือ $mins นาที';
    return (
      '$remText · ถึง $deadline',
      diffMin <= 15 ? PillTone.orange : PillTone.green,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tt = Theme.of(context).textTheme;
    final qrUrl = _qrUrl;
    final (timeLabel, timeTone) = _remainingTimeStatus();

    return RootOverlayBox(
      child: Material(
        key: const ValueKey('table-qr-modal'),
        color: t.scrim,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppDimensions.space4),
            child: _confirmRegenerate
                ? Confirm(
                    key: const ValueKey('table-qr-regenerate-confirm'),
                    title: 'สร้าง QR โต๊ะ ${widget.tableName} ใหม่?',
                    text:
                        'QR เดิมจะใช้งานไม่ได้ทันที '
                        'ต้องการสร้าง QR ใหม่หรือไม่?',
                    yesLabel: 'สร้าง QR ใหม่',
                    danger: true,
                    yesKey: const ValueKey('table-qr-regenerate-confirm-btn'),
                    noKey: const ValueKey('table-qr-regenerate-cancel-btn'),
                    onNo: () => setState(() => _confirmRegenerate = false),
                    onYes: () {
                      setState(() => _confirmRegenerate = false);
                      unawaited(_issueToken(regenerate: true));
                    },
                  )
                : Modal(
                    title: 'QR สั่งอาหาร · โต๊ะ ${widget.tableName}',
                    sub: 'ให้ลูกค้าสแกน QR เพื่อสั่งอาหารเข้าครัวจากมือถือ',
                    onClose: widget.onClose,
                    footer: [
                      Btn(
                        key: const ValueKey('table-qr-regenerate-btn'),
                        kind: BtnKind.danger,
                        icon: 'qr',
                        label: 'สร้าง QR ใหม่',
                        disabled: _loading,
                        onPressed: () =>
                            setState(() => _confirmRegenerate = true),
                      ),
                      Btn(
                        key: const ValueKey('table-qr-copy-btn'),
                        icon: 'copy',
                        label: 'คัดลอกลิงก์',
                        disabled: _loading || qrUrl == null,
                        onPressed: () => unawaited(_copyLink()),
                      ),
                      Btn(
                        key: const ValueKey('table-qr-print-btn'),
                        kind: BtnKind.primary,
                        icon: 'printer',
                        label: 'พิมพ์ใบ QR โต๊ะ',
                        loading: _printing,
                        disabled: _loading || qrUrl == null,
                        onPressed: () => unawaited(_printTicket()),
                      ),
                    ],
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: AppDimensions.space2,
                          runSpacing: AppDimensions.space1_5,
                          children: [
                            Pill(
                              tone: PillTone.orange,
                              child: Text(
                                'โต๊ะ ${widget.tableName}',
                                style: tt.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (widget.packageName.isNotEmpty)
                              Pill(label: widget.packageName),
                            Pill(
                              tone: timeTone,
                              child: Text(
                                timeLabel,
                                style: tt.labelSmall?.copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppDimensions.space4),
                        if (_loading)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppDimensions.space6,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 32,
                                  height: 32,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: t.primary,
                                  ),
                                ),
                                const SizedBox(height: AppDimensions.space3),
                                Text(
                                  'กำลังสร้าง QR โต๊ะ...',
                                  style: tt.bodySmall?.copyWith(color: t.muted),
                                ),
                              ],
                            ),
                          )
                        else if (_error != null)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(AppDimensions.space4),
                            decoration: BoxDecoration(
                              color: t.dangerSoft,
                              borderRadius: BorderRadius.circular(
                                AppDimensions.radiusMd,
                              ),
                              border: Border.all(color: t.danger),
                            ),
                            child: Column(
                              children: [
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: tt.bodySmall?.copyWith(
                                    color: t.dangerInk,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: AppDimensions.space3),
                                Btn(
                                  size: BtnSize.sm,
                                  label: 'ลองใหม่อีกครั้ง',
                                  onPressed: () =>
                                      unawaited(_issueToken(regenerate: false)),
                                ),
                              ],
                            ),
                          )
                        else if (qrUrl != null) ...[
                          Container(
                            padding: const EdgeInsets.all(AppDimensions.space4),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(
                                AppDimensions.radiusMd,
                              ),
                              border: Border.all(color: t.line),
                            ),
                            child: QrImageView(
                              data: qrUrl,
                              size: 220,
                              backgroundColor: Colors.white,
                            ),
                          ),
                          const SizedBox(height: AppDimensions.space3),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppDimensions.space3,
                              vertical: AppDimensions.space2,
                            ),
                            decoration: BoxDecoration(
                              color: t.surface2,
                              borderRadius: BorderRadius.circular(
                                AppDimensions.radiusSm,
                              ),
                              border: Border.all(color: t.line),
                            ),
                            child: SelectableText(
                              qrUrl,
                              key: const ValueKey('table-qr-url-text'),
                              textAlign: TextAlign.center,
                              style: tt.labelSmall?.copyWith(
                                color: t.muted,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          if (_copiedFeedback) ...[
                            const SizedBox(height: AppDimensions.space2),
                            Container(
                              key: const ValueKey('table-qr-copy-feedback'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppDimensions.space3,
                                vertical: AppDimensions.space1_5,
                              ),
                              decoration: BoxDecoration(
                                color: t.successSoft,
                                borderRadius: BorderRadius.circular(
                                  AppDimensions.radiusPill,
                                ),
                                border: Border.all(color: t.success),
                              ),
                              child: Text(
                                'คัดลอกลิงก์ QR แล้ว',
                                style: tt.labelSmall?.copyWith(
                                  color: t.successInk,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
