---
description: Project-specific self-learning memory (ความจำระยะยาวเฉพาะโปรเจกต์)
---
# Project-Specific Pitfall Memory (`Stage 3`)

> Append 1 line per rule (`- **[Category]:** ...`) after `[BLOCKER]` fixes, `/learn`, or `/handoff`. Cap: 30 rules, `<= 4,500 bytes`. Auto-imported by `.agents/rules/project-pitfalls.md`; preserved by `rsync --exclude='project-pitfalls.md'`.

## Active Project Pitfalls & Conventions
- **[DB / Money & VAT Units]:** Store money in `BIGINT` satang (`100 = 1.00 THB`) and `vat_rate` in basis points (`700 = 7.00%`); never use `FLOAT`, always use integer half-up rounding in SQL RPCs.
- **[DB / Merged Table Alias (M3 BLK-01)]:** Every table-lifecycle RPC (`open_table`, `cancel_table`, `move_table`, `merge_tables`) must check and update secondary tables linked via `alias_id` alongside primary.
- **[DB / Full Tax Invoice Guard (M5 BLK-01)]:** In `reissue_bill`/`cancel_and_reissue_bill`, preserve `is_full_invoice = true` and require `customer_tax_profile` so a Full Tax Invoice never downgrades to ABB.
- **[Security / SECURITY DEFINER & Realtime]:** Every `SECURITY DEFINER` RPC must set `SET search_path = public, pg_temp` and verify `shop_id` ownership; every `supabase_realtime` table needs an active `SELECT` RLS policy.
- **[Flutter / POS Multi-Column Widget Tests]:** Set desktop viewport (`tester.binding.setSurfaceSize(const Size(1280, 800))`) before pumping multi-column POS screens in `flutter test` to avoid `RenderFlex overflow` on `800x600`.
- **[Flutter / Shared UI & iPad Reuse (M5d)]:** Reuse `/dev/components` (`ResponsiveFormRow`, `Confirm`, `FormModal`, `Empty`, `PendingBadge`, `bahtSmart`, `FontFeature.tabularFigures()`); in `TaxIdBranchInput.didUpdateWidget`, sync `_hq` only when `branchCode.isNotEmpty`.
- **[E2E / Turnstile & Device Pairing (M6)]:** Staging Turnstile (`CAPTCHA_SITE_KEY`) blocks `navigator.webdriver` on `DeviceSession.claim` (`signInAnonymously`); run Playwright/Flutter Drive against Local Supabase (`keptoh-pos`) with `CAPTCHA_SITE_KEY` unset.
- **[Auth / Device Re-Pairing & Rounding]:** Clear `auth_user_id = null` on revoked `devices` in `leave_device`/`claim_device`, sign out `_deviceAuth` when `pairedShopId()` is `null`, and forward `roundingOverride` (`p_rounding`) to `settle_bill`.
- **[Communication / Next Steps]:** Always include a concise `### ⏭️ ขั้นตอนถัดไป (Next Steps)` section at task end stating exact remaining actions (e.g., DB migration push, staging deploy, next feature).
- **[Flutter / Single Loading (`BusyOverlay` & `WalkingOrangeLoader`)]:** Wrap sequential Supabase calls in `NetworkActivity.instance.hold(...)`, avoid duplicate `WalkingOrangeLoader` under `BusyOverlay`, and pass `isOverlay: true` on `OnboardingLoadingCard`.
- **[Shift / Open Tables Guard]:** Block closing a shift (`ShiftBloc._onClosed`, `ShiftPage`, `closeCashShift`) whenever `openTables.isNotEmpty`—including `จ่ายก่อนกิน` tables with `due == 0` not yet cleared (`เก็บโต๊ะ`).
- **[Demo Shop & Marketing Site]:** Before `demo_shop.sql` captures, run `ALTER ROLE authenticated SET statement_timeout = '60s'; ANALYZE;` on `supabase_db_keptoh-pos`, inject `flutter.keptoh-device-session` + `flutter.keptoh-staff-session-<shopId>` into `localStorage`, and pass `--yes` (`npx --yes wrangler pages deploy`).
- **[Video / AI Studio One-Shot TTS]:** Synthesize Thai voiceovers as one continuous script in Google AI Studio (`gemini-3.8-flash-tts`, `Speaker 1 - Fola`, `Temperature = 0.7`, unified `Style`, `<short pause>`/`<long pause>` only) and align subtitles via waveform pauses without splicing.
- **[Printer / Thermal BLE & ESC/POS Raster (`MP80C1`)]:** Render Thai receipts as 1-bit monochrome raster (`GS v 0`, 576px/80mm, 384px/58mm) to bypass CP437 limits and pair `MP80C1` via in-app Web Bluetooth (`PrinterHub`), not iOS/iPadOS Settings.
