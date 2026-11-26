import 'package:app/domain/business_type.dart';
import 'package:app/domain/shop_config.dart';
import 'package:flutter/foundation.dart';

/// Single source of truth for feature flags, default routes, and navigation
/// visibility derived from a shop's [BusinessType] and mode configuration.
@immutable
class ShopModeProfile {
  const new _({required this.businessType, required this.generalPosUseTables});

  factory fromShop(ShopConfig shop) => ShopModeProfile.forType(
    shop.businessType,
    generalPosUseTables: shop.generalPosUseTables,
  );

  factory forType(
    BusinessType businessType, {
    bool generalPosUseTables = false,
  }) => ShopModeProfile._(
    businessType: businessType,
    generalPosUseTables:
        businessType == BusinessType.generalPos && generalPosUseTables,
  );

  final BusinessType businessType;
  final bool generalPosUseTables;

  bool get useTables => switch (businessType) {
    BusinessType.buffetClassic || BusinessType.buffetQr => true,
    BusinessType.drinkStall => false,
    BusinessType.generalPos => generalPosUseTables,
  };

  bool get useBuffetPackages => switch (businessType) {
    BusinessType.buffetClassic || BusinessType.buffetQr => true,
    BusinessType.drinkStall || BusinessType.generalPos => false,
  };

  bool get useQuickCounterPos => switch (businessType) {
    BusinessType.drinkStall || BusinessType.generalPos => true,
    BusinessType.buffetClassic || BusinessType.buffetQr => false,
  };

  bool get useModifiers => switch (businessType) {
    BusinessType.drinkStall || BusinessType.generalPos => true,
    BusinessType.buffetClassic || BusinessType.buffetQr => false,
  };

  bool get useQueueNumber => businessType == BusinessType.drinkStall;

  bool get useQrSelfOrder => businessType == BusinessType.buffetQr;

  String get defaultRoute => switch (businessType) {
    BusinessType.drinkStall => '/pos',
    BusinessType.generalPos => generalPosUseTables ? '/tables' : '/pos',
    BusinessType.buffetClassic || BusinessType.buffetQr => '/tables',
  };

  List<String> get visibleNavViews => switch (businessType) {
    BusinessType.buffetClassic => const <String>[
      'tables',
      'bills',
      'stock',
      'shift',
      'dashboard',
      'reports',
      'setup',
    ],
    BusinessType.buffetQr => const <String>[
      'tables',
      'kitchen',
      'bills',
      'stock',
      'shift',
      'dashboard',
      'reports',
      'setup',
    ],
    BusinessType.drinkStall => const <String>[
      'pos',
      'bills',
      'stock',
      'shift',
      'dashboard',
      'reports',
      'setup',
    ],
    BusinessType.generalPos =>
      generalPosUseTables
          ? const <String>[
              'pos',
              'tables',
              'bills',
              'stock',
              'shift',
              'dashboard',
              'reports',
              'setup',
            ]
          : const <String>[
              'pos',
              'bills',
              'stock',
              'shift',
              'dashboard',
              'reports',
              'setup',
            ],
  };

  bool isViewEnabled(String viewId) => visibleNavViews.contains(viewId);

  @override
  bool operator ==(Object other) =>
      other is ShopModeProfile &&
      other.businessType == businessType &&
      other.generalPosUseTables == generalPosUseTables;

  @override
  int get hashCode => Object.hash(businessType, generalPosUseTables);
}
