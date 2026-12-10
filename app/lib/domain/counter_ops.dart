import 'dart:math' as math;

import 'package:app/domain/models.dart';
import 'package:app/domain/order_calc.dart';
import 'package:app/domain/pos_command_exception.dart';
import 'package:app/domain/roles.dart';
import 'package:app/domain/settle.dart';

/// Executes a quick counter POS sale directly on [s], enforcing shift, stock,
/// modifier, discount, payment, and daily queue number rules.
BillRecord sellCounterInState(
  PosState s, {
  required String billId,
  required List<CounterCartItem> items,
  required String methodId,
  required int received,
  int discount = 0,
  String? bankAccountId,
  String? roundingOverride,
  DateTime? at,
  StaffMember? staff,
}) {
  final activeShift = openShiftOf(s);
  if (activeShift == null) {
    throw const PosCommandException('กรุณาเปิดกะก่อนทำรายการขาย');
  }
  final activeItems = items.where((i) => i.qty > 0).toList();
  if (activeItems.isEmpty) {
    throw const PosCommandException('กรุณาเลือกสินค้าอย่างน้อย 1 รายการ');
  }
  final method = s.payments.where((p) => p.id == methodId).firstOrNull;
  if (method == null) {
    throw const PosCommandException('ไม่พบช่องทางชำระเงินที่เลือก');
  }

  for (final item in activeItems) {
    final addon = s.addons.where((a) => a.id == item.addonId).firstOrNull;
    if (addon != null) {
      final missing = validateModifierSelection(addon, item.modifiers);
      if (missing.isNotEmpty) {
        throw PosCommandException(
          'กรุณาเลือกตัวเลือกที่จำเป็นสำหรับ ${addon.name}: '
          '${missing.join(', ')}',
        );
      }
    }
  }

  final rawSubtotal = activeItems.fold<int>(0, (sum, i) => sum + i.lineTotal);
  if (discount < 0 || discount > rawSubtotal) {
    throw const PosCommandException('ส่วนลดต้องอยู่ระหว่าง 0 ถึงยอดรวมสินค้า');
  }

  final calc = calculateCounterOrder(
    shop: s.shop,
    items: activeItems,
    discount: discount,
    roundingOverride: roundingOverride,
  );
  if (received < calc.total) {
    throw const PosCommandException('ยอดรับเงินน้อยกว่ายอดที่ต้องชำระ');
  }

  final addonById = <String, AddonItem>{for (final a in s.addons) a.id: a};
  final ingById = <String, IngredientItem>{
    for (final i in s.ingredients) i.id: i,
  };
  final unitCosts = latestIngredientUnitCostMap(s);
  final recipesByAddon = <String, List<AddonRecipeItem>>{};
  for (final r in s.addonRecipes) {
    (recipesByAddon[r.addonId] ??= <AddonRecipeItem>[]).add(r);
  }
  final resolvedLines = <OrderLineItem>[
    for (var i = 0; i < activeItems.length; i++)
      (() {
        final item = activeItems[i];
        final baseLine = calc.lines[i];
        final addon = addonById[item.addonId];
        if (addon == null) return baseLine;
        var lineCost = addon.cost != 0 ? addon.cost : item.cost;
        var costSource = 'addon';
        if (addon.stockMode == 'recipe') {
          final optionIds = item.modifiers.map((m) => m.optionId).toSet();
          final recipeCost = calcAddonRecipeCostSatang(
            addon,
            recipesByAddon[addon.id] ?? const <AddonRecipeItem>[],
            ingById,
            optionIds: optionIds,
            unitCostByIngId: unitCosts,
          );
          if (recipeCost != null) {
            lineCost = recipeCost;
            costSource = 'recipe';
          }
        }
        return OrderLineItem(
          type: baseLine.type,
          id: baseLine.id,
          name: baseLine.name,
          qty: baseLine.qty,
          price: baseLine.price,
          cost: lineCost,
          costSource: costSource,
          modifiers: baseLine.modifiers,
          note: baseLine.note,
        );
      })(),
  ];

  final current = at ?? DateTime.now();
  final atIso = current.toUtc().toIso8601String();
  final date = businessDayKey(current.toLocal(), s.shop.dayCutoffMinutes);
  final nextSeq = (s.seq[date] ?? 0) + 1;
  s.seq[date] = nextSeq;

  final profile = ShopModeProfile.fromShop(s.shop);
  int? queueNo;
  if (profile.useQueueNumber) {
    var maxQueue = 0;
    for (final b in s.sales) {
      if (b.date == date && b.queueNo != null) {
        maxQueue = math.max(maxQueue, b.queueNo!);
      }
    }
    queueNo = maxQueue + 1;
  }

  final deduct = <String, int>{};
  for (final item in activeItems) {
    deduct[item.addonId] = (deduct[item.addonId] ?? 0) + item.qty;
  }
  takeStock(s, deduct);

  final staffObj =
      staff ?? s.staff.where((x) => x.id == s.currentStaffId).firstOrNull;
  final isCash = method.type == 'cash';
  final acct = method.type == 'transfer'
      ? (s.shop.bankAccounts.where((b) => b.id == bankAccountId).firstOrNull ??
            s.shop.activeBankAccounts.firstOrNull)
      : null;
  final shortDate = date.substring(2).replaceAll('-', '');

  final bill = BillRecord(
    id: billId,
    no: '$shortDate-${padInt(nextSeq, 3)}',
    date: date,
    at: atIso,
    tableId: '-',
    tableName: 'ขายหน้าร้าน',
    staffId: staffObj?.id ?? s.currentStaffId,
    staffName: staffObj?.name ?? '-',
    shiftId: activeShift.id,
    packageId: '',
    lines: resolvedLines,
    subtotal: calc.subtotal,
    discount: calc.discount,
    service: calc.service,
    vat: calc.vat,
    rounding: calc.rounding,
    total: calc.total,
    heads: HeadsCount(),
    methodId: method.id,
    methodName: method.name,
    methodType: method.type,
    received: isCash ? received : calc.total,
    change: isCash ? received - calc.total : 0,
    vatMode: s.shop.vatMode,
    vatRate: s.shop.vatRate,
    bankAccountId: acct?.id,
    bankAccountInfo: acct?.shortLabel,
    queueNo: queueNo,
  );
  s.sales.add(bill);
  return bill;
}

/// Switches the shop's business mode after verifying no shift or table is open.
void updateShopBusinessTypeInState(
  PosState s, {
  required BusinessType businessType,
  bool generalPosUseTables = false,
}) {
  if (openShiftOf(s) != null) {
    throw const PosCommandException('กรุณาปิดกะก่อนเปลี่ยนรูปแบบร้าน');
  }
  if (s.openTables.isNotEmpty) {
    throw const PosCommandException(
      'ยังมีโต๊ะเปิดอยู่ กรุณาปิดโต๊ะทั้งหมดก่อนเปลี่ยนรูปแบบร้าน',
    );
  }
  s.shop = s.shop.copyWith(
    businessType: businessType,
    generalPosUseTables:
        businessType == BusinessType.generalPos && generalPosUseTables,
  );
}

/// Seeds catalog template items matching [businessType].
///
/// Defaults to ready-to-sell items (`asSample = false`, `addons.cost = 0`).
Map<String, int> seedBusinessTemplateInState(
  PosState s,
  BusinessType businessType, {
  bool asSample = false,
  bool includeTables = true,
  bool includePackages = true,
  bool includeAddons = true,
  bool includeQrMenu = true,
}) {
  var addedPackages = 0;
  var addedAddons = 0;
  var addedTables = 0;
  var addedQrMenuItems = 0;
  var skipped = 0;

  int effectiveCost(int sampleCost) => asSample ? sampleCost : 0;

  void addPkg(PackageItem pkg) {
    final norm = pkg.name.trim().toLowerCase();
    if (s.packages.any(
      (p) => p.id == pkg.id || p.name.trim().toLowerCase() == norm,
    )) {
      skipped++;
      return;
    }
    s.packages.add(pkg);
    addedPackages++;
  }

  void addAddon(AddonItem addon) {
    final norm = addon.name.trim().toLowerCase();
    if (s.addons.any(
      (a) => a.id == addon.id || a.name.trim().toLowerCase() == norm,
    )) {
      skipped++;
      return;
    }
    s.addons.add(addon);
    addedAddons++;
  }

  void addTable(DiningTable table) {
    final norm = table.name.trim().toLowerCase();
    if (s.tables.any(
      (t) => t.id == table.id || t.name.trim().toLowerCase() == norm,
    )) {
      skipped++;
      return;
    }
    s.tables.add(table);
    addedTables++;
  }

  void addQrMenu(QrMenuItem item) {
    final norm = item.name.trim().toLowerCase();
    if (s.qrMenuItems.any(
      (q) => q.id == item.id || q.name.trim().toLowerCase() == norm,
    )) {
      skipped++;
      return;
    }
    s.qrMenuItems.add(item);
    addedQrMenuItems++;
  }

  const sweetnessGroup = ModifierGroup(
    id: 'mg-sweet',
    name: 'ระดับความหวาน',
    required: true,
    options: <ModifierOption>[
      ModifierOption(id: 'sw-100', name: 'หวานปกติ 100%'),
      ModifierOption(id: 'sw-50', name: 'หวานน้อย 50%'),
      ModifierOption(id: 'sw-0', name: 'ไม่หวาน 0%'),
    ],
  );
  const toppingGroup = ModifierGroup(
    id: 'mg-top',
    name: 'ท็อปปิ้ง',
    multi: true,
    options: <ModifierOption>[
      ModifierOption(id: 'tp-pearl', name: 'ไข่มุก', priceDelta: 1000),
      ModifierOption(id: 'tp-jelly', name: 'บุกบราวน์ชูการ์', priceDelta: 1500),
    ],
  );
  const spiceGroup = ModifierGroup(
    id: 'mg-spice',
    name: 'ระดับความเผ็ด',
    required: true,
    options: <ModifierOption>[
      ModifierOption(id: 'sp-normal', name: 'เผ็ดปกติ'),
      ModifierOption(id: 'sp-less', name: 'เผ็ดน้อย'),
      ModifierOption(id: 'sp-extra', name: 'เผ็ดมาก'),
    ],
  );
  const eggGroup = ModifierGroup(
    id: 'mg-egg',
    name: 'เพิ่มไข่',
    options: <ModifierOption>[
      ModifierOption(id: 'eg-fried', name: 'ไข่ดาว', priceDelta: 1000),
      ModifierOption(id: 'eg-omelet', name: 'ไข่เจียว', priceDelta: 1500),
    ],
  );

  switch (businessType) {
    case BusinessType.buffetClassic:
    case BusinessType.buffetQr:
      if (includePackages) {
        addPkg(
          PackageItem(
            id: 'tpl-pkg-std',
            name: 'บุฟเฟต์ 199฿',
            adultPrice: 19900,
            childPrice: 9900,
            timeLimit: 90,
            isSample: asSample,
          ),
        );
        addPkg(
          PackageItem(
            id: 'tpl-pkg-vip',
            name: 'บุฟเฟต์พรีเมียม 299฿',
            adultPrice: 29900,
            childPrice: 14900,
            timeLimit: 120,
            isSample: asSample,
          ),
        );
      }
      if (includeAddons) {
        addAddon(
          AddonItem(
            id: 'sample-ad-ice',
            name: 'น้ำแข็ง',
            category: 'เครื่องดื่ม',
            price: 2000,
            cost: effectiveCost(500),
            stock: 50,
            isSample: asSample,
            imageUrl: '/images/templates/ice-bucket.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-ad-water',
            name: 'น้ำเปล่า',
            category: 'เครื่องดื่ม',
            price: 1500,
            cost: effectiveCost(500),
            stock: 48,
            isSample: asSample,
            imageUrl: '/images/templates/drinking-water.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-ad-soft-drink',
            name: 'น้ำอัดลม',
            category: 'เครื่องดื่ม',
            price: 2500,
            cost: effectiveCost(1200),
            stock: 48,
            isSample: asSample,
            imageUrl: '/images/templates/soft-drink.webp',
          ),
        );
      }
      if (includeTables) {
        for (var i = 1; i <= 8; i++) {
          final code = i.toString().padLeft(2, '0');
          addTable(
            DiningTable(
              id: 'tpl-t$code',
              name: 'T$code',
              seats: 4,
              zone: 'โซนหลัก',
              isSample: asSample,
            ),
          );
        }
      }
      if (businessType == BusinessType.buffetQr && includeQrMenu) {
        const qrSamples = <(String, String, String, int, int, String)>[
          (
            'sample-qr-1',
            'เนื้อหมู',
            'สามชั้นสไลด์',
            0,
            1,
            '/images/templates/pork-belly-slice.webp',
          ),
          (
            'sample-qr-2',
            'เนื้อหมู',
            'สันคอหมูสไลด์',
            0,
            2,
            '/images/templates/pork-neck-slice.webp',
          ),
          (
            'sample-qr-3',
            'เนื้อหมู',
            'เบคอนรมควัน',
            5900,
            3,
            '/images/templates/smoked-bacon.webp',
          ),
          (
            'sample-qr-4',
            'เนื้อวัว',
            'เนื้อริบอายสไลด์',
            7900,
            4,
            '/images/templates/ribeye-beef-slice.webp',
          ),
          (
            'sample-qr-5',
            'ซีฟู้ด',
            'กุ้งสด',
            0,
            5,
            '/images/templates/fresh-shrimp.webp',
          ),
          (
            'sample-qr-6',
            'ซีฟู้ด',
            'ปลาหมึกสด',
            0,
            6,
            '/images/templates/fresh-squid.webp',
          ),
          (
            'sample-qr-7',
            'ลูกชิ้น',
            'ลูกชิ้นรวมมิตร',
            0,
            7,
            '/images/templates/mixed-meatballs.webp',
          ),
          (
            'sample-qr-8',
            'ลูกชิ้น',
            'เต้าหู้ชีส',
            0,
            8,
            '/images/templates/cheese-tofu.webp',
          ),
          (
            'sample-qr-9',
            'ผักและเส้น',
            'ผักรวม',
            0,
            9,
            '/images/templates/mixed-veggies.webp',
          ),
          (
            'sample-qr-10',
            'ผักและเส้น',
            'วุ้นเส้น',
            0,
            10,
            '/images/templates/glass-noodles.webp',
          ),
          (
            'sample-qr-11',
            'ผักและเส้น',
            'เห็ดเข็มทอง',
            0,
            11,
            '/images/templates/enoki-mushroom.webp',
          ),
          (
            'sample-qr-12',
            'น้ำจิ้ม',
            'น้ำจิ้มสุกี้/ซีฟู้ด',
            0,
            12,
            '/images/templates/suki-seafood-sauce.webp',
          ),
        ];
        for (final (id, category, name, priceExtra, order, imageUrl)
            in qrSamples) {
          addQrMenu(
            QrMenuItem(
              id: id,
              category: category,
              name: name,
              priceExtra: priceExtra,
              isSample: asSample,
              sortOrder: order,
              imageUrl: imageUrl,
            ),
          );
        }
      }
    case BusinessType.drinkStall:
      if (includeAddons) {
        addAddon(
          AddonItem(
            id: 'sample-dr-thai-tea',
            name: 'ชาไทย',
            category: 'ชา',
            price: 4500,
            cost: effectiveCost(1500),
            stock: 50,
            stockMode: 'recipe',
            isSample: asSample,
            modifierGroups: const <ModifierGroup>[sweetnessGroup, toppingGroup],
            imageUrl: '/images/templates/thai-tea.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-dr-green-tea',
            name: 'ชาเขียว',
            category: 'ชา',
            price: 4500,
            cost: effectiveCost(1500),
            stock: 50,
            stockMode: 'recipe',
            isSample: asSample,
            modifierGroups: const <ModifierGroup>[sweetnessGroup, toppingGroup],
            imageUrl: '/images/templates/green-tea.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-dr-latte',
            name: 'อเมริกาโน่',
            category: 'กาแฟ',
            price: 5000,
            cost: effectiveCost(1600),
            stock: 50,
            stockMode: 'recipe',
            isSample: asSample,
            modifierGroups: const <ModifierGroup>[sweetnessGroup, toppingGroup],
            imageUrl: '/images/templates/americano.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-dr-cocoa',
            name: 'โกโก้',
            category: 'นม/โกโก้',
            price: 4500,
            cost: effectiveCost(1600),
            stock: 50,
            stockMode: 'recipe',
            isSample: asSample,
            modifierGroups: const <ModifierGroup>[sweetnessGroup, toppingGroup],
            imageUrl: '/images/templates/cocoa.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-dr-fresh-milk',
            name: 'นมสด',
            category: 'นม/โกโก้',
            price: 4000,
            cost: effectiveCost(1400),
            stock: 50,
            stockMode: 'recipe',
            isSample: asSample,
            modifierGroups: const <ModifierGroup>[sweetnessGroup, toppingGroup],
            imageUrl: '/images/templates/fresh-milk.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-dr-pink-milk',
            name: 'นมชมพู',
            category: 'นม/โกโก้',
            price: 4000,
            cost: effectiveCost(1300),
            stock: 50,
            stockMode: 'recipe',
            isSample: asSample,
            modifierGroups: const <ModifierGroup>[sweetnessGroup, toppingGroup],
            imageUrl: '/images/templates/pink-milk.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-dr-lemon-tea',
            name: 'ชามะนาว',
            category: 'ชา',
            price: 4500,
            cost: effectiveCost(1400),
            stock: 50,
            stockMode: 'recipe',
            isSample: asSample,
            modifierGroups: const <ModifierGroup>[sweetnessGroup, toppingGroup],
            imageUrl: '/images/templates/lemon-tea.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-dr-red-soda',
            name: 'น้ำแดงโซดา',
            category: 'โซดา',
            price: 4000,
            cost: effectiveCost(1200),
            stock: 50,
            stockMode: 'recipe',
            isSample: asSample,
            modifierGroups: const <ModifierGroup>[sweetnessGroup, toppingGroup],
            imageUrl: '/images/templates/red-soda.webp',
          ),
        );
      }
    case BusinessType.generalPos:
      if (includeTables && s.shop.generalPosUseTables) {
        for (var i = 1; i <= 8; i++) {
          final numStr = i.toString().padLeft(2, '0');
          addTable(
            DiningTable(
              id: 'tpl-t$i',
              name: 'T$numStr',
              seats: 4,
              zone: 'โซนหลัก',
              isSample: asSample,
            ),
          );
        }
      }
      if (includeAddons) {
        addAddon(
          AddonItem(
            id: 'sample-gp-kaprao',
            name: 'ข้าวกะเพราหมูสับ',
            category: 'อาหารจานเดียว',
            price: 6000,
            cost: effectiveCost(2500),
            stock: 30,
            stockMode: 'none',
            isSample: asSample,
            modifierGroups: const <ModifierGroup>[spiceGroup, eggGroup],
            imageUrl: '/images/templates/kaprao-pork.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-gp-fried-rice',
            name: 'ข้าวผัดหมู',
            category: 'อาหารจานเดียว',
            price: 6000,
            cost: effectiveCost(2400),
            stock: 30,
            stockMode: 'none',
            isSample: asSample,
            modifierGroups: const <ModifierGroup>[eggGroup],
            imageUrl: '/images/templates/fried-rice-pork.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-gp-omelette',
            name: 'ข้าวไข่เจียวหมูสับ',
            category: 'อาหารจานเดียว',
            price: 5000,
            cost: effectiveCost(1800),
            stock: 30,
            stockMode: 'none',
            isSample: asSample,
            imageUrl: '/images/templates/omelette-rice.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-gp-water',
            name: 'น้ำเปล่า',
            category: 'เครื่องดื่ม',
            price: 1500,
            cost: effectiveCost(500),
            stock: 48,
            isSample: asSample,
            imageUrl: '/images/templates/drinking-water.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-gp-thai-tea',
            name: 'ชาเย็น',
            category: 'เครื่องดื่ม',
            price: 3500,
            cost: effectiveCost(1200),
            stock: 30,
            isSample: asSample,
            imageUrl: '/images/templates/thai-tea.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-gp-iced-coffee',
            name: 'กาแฟเย็น',
            category: 'เครื่องดื่ม',
            price: 4500,
            cost: effectiveCost(1500),
            stock: 30,
            isSample: asSample,
            imageUrl: '/images/templates/iced-coffee.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-gp-toast',
            name: 'ขนมปังปิ้งเนยนม',
            category: 'ขนม',
            price: 3500,
            cost: effectiveCost(1200),
            stock: 25,
            isSample: asSample,
            imageUrl: '/images/templates/butter-milk-toast.webp',
          ),
        );
        addAddon(
          AddonItem(
            id: 'sample-gp-brownie',
            name: 'บราวนี่',
            category: 'ขนม',
            price: 4500,
            cost: effectiveCost(1800),
            stock: 20,
            isSample: asSample,
            imageUrl: '/images/templates/brownie.webp',
          ),
        );
      }
  }

  return <String, int>{
    'packages': addedPackages,
    'addons': addedAddons,
    'tables': addedTables,
    'qr_menu_items': addedQrMenuItems,
    'skipped': skipped,
  };
}

/// Formats a concise Thai summary for template import results returned by
/// `seedBusinessTemplate` / `seedBusinessTemplateInState`.
String formatTemplateImportSummary(Map<String, int> counts) {
  final pkg = counts['packages'] ?? 0;
  final ad = counts['addons'] ?? 0;
  final tb = counts['tables'] ?? 0;
  final qr = counts['qr_menu_items'] ?? 0;
  final skipped = counts['skipped'] ?? 0;
  final addedTotal = pkg + ad + tb + qr;
  if (addedTotal == 0 && skipped > 0) {
    return 'มีรายการในชุด Template นี้อยู่ครบแล้ว '
        '(ข้ามชื่อซ้ำ $skipped รายการ)';
  }
  if (addedTotal == 0) {
    return 'ไม่มีรายการใหม่ที่นำเข้า';
  }
  final parts = <String>[
    if (ad > 0) 'เมนู/สินค้า $ad รายการ',
    if (pkg > 0) 'แพ็กเกจ $pkg รายการ',
    if (qr > 0) 'เมนู QR $qr รายการ',
    if (tb > 0) 'โต๊ะ $tb โต๊ะ',
  ];
  final skipSuffix = skipped > 0 ? ' · ข้ามชื่อซ้ำ $skipped รายการ' : '';
  return 'นำเข้าเพิ่ม $addedTotal รายการ (${parts.join(' · ')})$skipSuffix';
}

/// Removes only catalog records flagged with `isSample == true`, without
/// touching any bills (`sales`), shifts, expenses, or purchases.
Map<String, int> clearSampleDataInState(PosState s) {
  final sampleTableIds = s.tables
      .where((t) => t.isSample)
      .map((t) => t.id)
      .toSet();
  if (s.openTables.keys.any(sampleTableIds.contains)) {
    throw const PosCommandException(
      'ยังมีโต๊ะตัวอย่างเปิดใช้งานอยู่ กรุณาปิดโต๊ะก่อนล้างข้อมูลตัวอย่าง',
    );
  }
  final samplePkgIds = s.packages
      .where((p) => p.isSample)
      .map((p) => p.id)
      .toSet();
  if (s.openTables.values.any((o) => samplePkgIds.contains(o.packageId))) {
    throw const PosCommandException(
      'ยังมีโต๊ะที่เปิดใช้แพ็กเกจตัวอย่างอยู่ '
      'กรุณาปิดโต๊ะก่อนล้างข้อมูลตัวอย่าง',
    );
  }

  final pkgBefore = s.packages.length;
  final addonBefore = s.addons.length;
  final tableBefore = s.tables.length;
  final qrBefore = s.qrMenuItems.length;

  s.packages.removeWhere((p) => p.isSample);
  s.addons.removeWhere((a) => a.isSample);
  s.tables.removeWhere((t) => t.isSample);
  s.qrMenuItems.removeWhere((q) => q.isSample);

  return <String, int>{
    'packages': pkgBefore - s.packages.length,
    'addons': addonBefore - s.addons.length,
    'tables': tableBefore - s.tables.length,
    'qr_menu_items': qrBefore - s.qrMenuItems.length,
  };
}
