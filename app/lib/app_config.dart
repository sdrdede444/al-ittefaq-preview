import "package:flutter/material.dart";

import "api.dart";
import "models.dart";

/// In-app configurability (Shan: app must not need regenerating again
/// and again). Dashboard boxes (add / delete-hide / rename / reorder),
/// custom khatas and editable lists live on the SERVER
/// (GET/PUT /api/app-config, main admin / ZZ edits), so every phone
/// updates with no new APK. This cache is refreshed whenever the
/// dashboard or a khata loads.
class AppConfigCache {
  static Json config = const {};
  static bool loaded = false;

  static Future<Json> load({bool force = false}) async {
    if (loaded && !force) return config;
    try {
      final data = await Api.instance.appConfig();
      config = sectionOf(data, ["config"]);
      loaded = true;
    } catch (_) {
      // Offline / old server: built-in defaults below still work.
    }
    return config;
  }

  static void set(Json next) {
    config = next;
    loaded = true;
  }

  static Json get dashboard => sectionOf(config, ["dashboard"]);
  static Json get lists => sectionOf(config, ["lists"]);

  static List<String> get hidden => [
        for (final x in (dashboard["hidden"] as List? ?? const [])) "$x"
      ];
  static List<String> get order => [
        for (final x in (dashboard["order"] as List? ?? const [])) "$x"
      ];
  static Json get renamed => sectionOf(dashboard, ["renamed"]);
  static List<Json> get custom => jsonListOf(dashboard["custom"]);

  static Json? customBox(String id) {
    for (final b in custom) {
      if (strOf(b, ["id"]) == id) return b;
    }
    return null;
  }

  /// Goods-only khata: misc, or a custom khata without contractor.
  static bool goodsOnly(String type) {
    if (type == "misc" || type == "kitchen" || type == "kachra" ||
        type == "petrol" || type == "bardanaArrival" ||
        type == "bardanaNikasi") {
      return true;
    }
    final b = customBox(type);
    return b != null && b["withContractor"] == false;
  }

  static String? customTitle(String type, bool isUrdu) {
    final b = customBox(type);
    if (b == null) return null;
    final ur = strOf(b, ["labelUr"]);
    final en = strOf(b, ["labelEn"]);
    if (isUrdu) return ur.isNotEmpty ? ur : en;
    return en.isNotEmpty ? en : ur;
  }

  static String? renamedTitle(String id, bool isUrdu) {
    final r = renamed[id];
    if (r is! Map) return null;
    final ur = "${r["ur"] ?? ""}".trim();
    final en = "${r["en"] ?? ""}".trim();
    if (isUrdu) return ur.isNotEmpty ? ur : (en.isEmpty ? null : en);
    return en.isNotEmpty ? en : (ur.isEmpty ? null : ur);
  }

  static List<(String, num)> rateList(String key,
      List<(String, num)> fallback) {
    final rows = jsonListOf(lists[key]);
    final out = <(String, num)>[
      for (final r in rows)
        if (strOf(r, ["name"]).isNotEmpty)
          (strOf(r, ["name"]), numOf(r, ["rate"])),
    ];
    return out.isEmpty ? fallback : out;
  }

  static List<String> nameList(String key, List<String> fallback) {
    final out = <String>[
      for (final x in (lists[key] as List? ?? const []))
        if ("$x".trim().isNotEmpty) "$x".trim(),
    ];
    return out.isEmpty ? fallback : out;
  }

  static List<num> packSizes(List<num> fallback) {
    final out = <num>[
      for (final x in (lists["packSizes"] as List? ?? const []))
        if (x is num && x > 0) x,
    ];
    return out.isEmpty ? fallback : out;
  }
}

/// Icon choices admin can pick for a new dashboard box.
const boxIconNames = <String>[
  "box", "khata", "labour", "truck", "stock", "money", "people",
  "kitchen", "gate", "report", "chat", "lab", "store", "calculator", "bag", "factory",
  "star",
];

IconData boxIcon(String name) => switch (name) {
      "khata" => Icons.receipt_long_outlined,
      "labour" => Icons.engineering_outlined,
      "truck" => Icons.local_shipping_outlined,
      "stock" => Icons.inventory_2_outlined,
      "money" => Icons.account_balance_wallet_outlined,
      "people" => Icons.groups_outlined,
      "kitchen" => Icons.restaurant_outlined,
      "gate" => Icons.door_front_door_outlined,
      "report" => Icons.summarize_outlined,
      "chat" => Icons.chat_bubble_outline,
      "calculator" => Icons.calculate_outlined,
      "bag" => Icons.shopping_bag_outlined,
      "factory" => Icons.factory_outlined,
      "star" => Icons.star_outline,
      _ => Icons.dashboard_outlined,
    };

/// Built-in dashboard box ids (server BUILTIN_BOXES mirror).
const builtinBoxIds = <String>[
  "dailyReport", "paddyArrival", "riceNikas", "gateSaman", "hazriyan",
  "kitchen", "misc",
  "labourKhata", "messages",
  "crushingPacking", "kachra", "petrol", "bardanaArrival", "bardanaNikasi",
  "accountant", "cameras",
  "calculator",
];

/// Deep copy so editors never mutate the cache before saving.
Json copyConfig([Json? c]) => {
      "dashboard": {
        "hidden": [...AppConfigCache.hidden],
        "order": [...AppConfigCache.order],
        "renamed": {
          for (final e in AppConfigCache.renamed.entries)
            e.key: e.value is Map
                ? Map<String, dynamic>.from(e.value as Map)
                : e.value,
        },
        "custom": [
          for (final b in AppConfigCache.custom)
            Map<String, dynamic>.from(b),
        ],
      },
      "lists": {
        "paddyWork": [
          for (final r in jsonListOf(AppConfigCache.lists["paddyWork"]))
            Map<String, dynamic>.from(r),
        ],
        "riceGrades": [
          for (final r in jsonListOf(AppConfigCache.lists["riceGrades"]))
            Map<String, dynamic>.from(r),
        ],
        "packSizes": [...AppConfigCache.packSizes(const [25, 40, 50])],
        "brands": [...AppConfigCache.nameList("brands", const ["Lazzat", "Mezan"])],
        "bardanaTypes": [
          ...AppConfigCache.nameList(
              "bardanaTypes", const ["plastic", "jute", "pp", "cloth"])
        ],
        "lowStockBags":
            numOf(AppConfigCache.lists, ["lowStockBags"]) == 0
                ? 100
                : numOf(AppConfigCache.lists, ["lowStockBags"]),
      },
    };
