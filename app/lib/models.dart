/// API models. Record payloads stay as JSON maps (the backend contract is
/// field-flexible); helpers below read them safely.
///
/// Phase 2 permission model: every module has action permissions
/// (view / add / edit / delete / approve). The server sends them as an
/// object `{module: [actions...]}`; legacy payloads sent a flat array of
/// module names — both are parsed by [parsePermissions].

/// All permission modules, in shell navigation order.
const moduleNames = <String>[
  "dashboard",
  "accounts",
  "stock",
  "store",
  "work",
  "labour",
  "contractors",
  "bills",
  "payments",
  "attendance",
  "gate",
  "kitchen",
  "misc",
  "dailymazdoori",
  "packing",
  "kachra",
  "maintenance",
  "bori",
  "messages",
  "contacts",
  "gallery",
  "reports",
  "cameras",
  "admin",
];

/// Back-compat alias (older code called modules "permissions").
const permissionNames = moduleNames;

/// Actions that can be ticked per module.
const actionNames = <String>["view", "add", "edit", "delete", "approve"];

/// Work types that carry a per-bag rate on contractors / labour.
const workTypeNames = <String>[
  "unloading",
  "loading",
  "processing",
  "packing",
  "bori",
  "other",
];

/// Preset role keys shipped by the server; custom roles/departments are
/// created by the admin through /api/roles and sit alongside these.
const roleNames = <String>[
  "admin",
  "owner",
  "accounts",
  "storekeeper",
  "guard",
  "gatekeeper",
  "electrician",
  "kitchen",
  "labour_supervisor",
  "contractor",
  "labour",
  "bori",
  "staff",
  "worker",
];

typedef Json = Map<String, dynamic>;

/// module -> ticked actions.
typedef PermMap = Map<String, List<String>>;

const _v = ["view"];
const _va = ["view", "add"];
const _vae = ["view", "add", "edit"];
const _vaed = ["view", "add", "edit", "delete"];
const _all = actionNames;

/// Client mirror of the server role presets. The server stays the source
/// of truth (GET /api/roles); these are the fallback when roles cannot be
/// fetched and the starting ticks when a role is picked in the admin form.
/// Admin can tick/untick any action afterwards, per role or per user.
PermMap rolePresetPermissions(String role) {
  final preset = switch (role) {
    "admin" => {for (final m in moduleNames) m: _all},
    // Owners view everything except the admin panel, and can send
    // instructions through messages. Any module can be unticked per owner.
    "owner" => {
        for (final m in moduleNames)
          if (m != "admin") m: (m == "messages" ? _va : _v),
      },
    "accounts" => {
        "dashboard": _v,
        "accounts": _vaed,
        "bills": _vae,
        "payments": _vae,
        "contractors": _v,
        "work": _v,
        "stock": _v,
        "reports": _v,
        "misc": _vae,
        "dailymazdoori": _v,
        "packing": _v,
        "kachra": _vae,
        "messages": _va,
      },
    "storekeeper" => {
        "dashboard": _v,
        "stock": _vae,
        "store": _vaed,
        "packing": _vaed,
        "misc": _v,
        "gate": _v,
        "reports": _v,
        "messages": _va,
      },
    "guard" => {
        "dashboard": _v,
        "attendance": _va,
        "gate": _va,
        "messages": _va,
      },
    "gatekeeper" => {
        "dashboard": _v,
        "gate": _va,
        "messages": _va,
      },
    "electrician" => {
        "dashboard": _v,
        "maintenance": _vae,
        "store": _v,
        "attendance": _v,
        "messages": _va,
      },
    "kitchen" => {
        "dashboard": _v,
        "kitchen": _vaed,
        "misc": _vae,
        "store": _v,
        "messages": _va,
      },
    "labour_supervisor" => {
        "dashboard": _v,
        "labour": _vaed,
        "dailymazdoori": _vaed,
        "kachra": _vae,
        "work": _va,
        "attendance": _va,
        "contractors": _v,
        "reports": _v,
        "messages": _va,
      },
    "contractor" => {
        "dashboard": _v,
        "work": _v,
        "labour": _v,
        "bills": _v,
        "payments": _v,
        "messages": _va,
      },
    "labour" => {
        "dashboard": _v,
        "work": _v,
        "labour": _v,
        "messages": _va,
      },
    "bori" => {
        "dashboard": _v,
        "bori": _v,
        "bills": _v,
        "payments": _v,
        "messages": _va,
      },
    "staff" => {
        "dashboard": _v,
        "stock": _v,
        "messages": _va,
      },
    // Every worker (e.g. مالی) gets his own dashboard; admin designs it.
    "worker" => {
        "dashboard": _v,
        "messages": _v,
      },
    _ => const <String, List<String>>{},
  };
  return clonePermissions(preset);
}

/// Modules a role can view (legacy flat view of the preset).
List<String> rolePreset(String role) => [
      for (final e in rolePresetPermissions(role).entries)
        if (e.value.contains("view")) e.key,
    ];

/// Deep copy so ticking checkboxes never mutates a shared preset.
PermMap clonePermissions(Map<String, List<String>> src) => {
      for (final e in src.entries) e.key: List.of(e.value),
    };

/// Parse either permission shape:
///  - object: `{"work": ["view", "add"], "stock": true}`
///  - legacy array: `["work", "stock"]` — view, plus add for the modules
///    legacy guard/contractor accounts could create entries in.
PermMap parsePermissions(dynamic raw) {
  final out = <String, List<String>>{};
  if (raw is Map) {
    raw.forEach((key, value) {
      final module = "$key";
      if (value is List) {
        final actions = [
          for (final a in value)
            if (actionNames.contains("$a")) "$a",
        ];
        if (actions.isNotEmpty) out[module] = actions;
      } else if (value == true) {
        out[module] = List.of(actionNames);
      } else if (value is String && actionNames.contains(value)) {
        out[module] = [value];
      }
    });
  } else if (raw is List) {
    const legacyAdd = {"attendance", "gate", "messages"};
    for (final p in raw) {
      final module = "$p";
      out[module] = legacyAdd.contains(module) ? ["view", "add"] : ["view"];
    }
  }
  return out;
}

/// Object form for the API, empty modules dropped.
Json permissionsToJson(PermMap perms) => {
      for (final e in perms.entries)
        if (e.value.isNotEmpty) e.key: List.of(e.value),
    };

/// A role/department: preset (custom=false) or admin-created (custom=true).
class AppRole {
  const AppRole({
    required this.id,
    required this.key,
    this.nameUr = "",
    this.nameEn = "",
    this.permissions = const {},
    this.custom = false,
  });

  final String id;
  final String key;
  final String nameUr;
  final String nameEn;
  final PermMap permissions;
  final bool custom;

  /// Display name; empty for local presets (UI falls back to i18n).
  String name(bool isUrdu) => isUrdu
      ? (nameUr.isNotEmpty ? nameUr : nameEn)
      : (nameEn.isNotEmpty ? nameEn : nameUr);

  factory AppRole.fromJson(Json j) => AppRole(
        id: "${j["id"] ?? j["key"] ?? ""}",
        key: "${j["key"] ?? j["id"] ?? ""}",
        nameUr: "${j["nameUr"] ?? ""}",
        nameEn: "${j["nameEn"] ?? ""}",
        permissions: parsePermissions(j["permissions"]),
        custom: j["custom"] == true,
      );
}

/// Local preset roles, used until /api/roles answers.
List<AppRole> presetRoles() => [
      for (final key in roleNames)
        AppRole(
          id: key,
          key: key,
          permissions: rolePresetPermissions(key),
        ),
    ];

class AppUser {
  const AppUser({
    required this.id,
    required this.username,
    required this.name,
    required this.role,
    required this.permissions,
    this.mustChangePassword = false,
    this.active = true,
    this.linkedName,
    this.linkedType,
    this.linkedId,
    this.theme,
    this.themeLocked = false,
  });

  final String id;
  final String username;
  final String name;
  final String role;

  /// module -> ticked actions (see [parsePermissions]).
  final PermMap permissions;
  final bool mustChangePassword;
  final bool active;

  /// Display name of the linked contractor / labourer / bori worker.
  final String? linkedName;

  /// 'contractor' | 'labour' | 'bori' | null.
  final String? linkedType;
  final String? linkedId;

  /// fix85: admin-assigned theme index (0-14) + lock.
  final int? theme;
  final bool themeLocked;

  bool get isAdmin => role == "admin";

  /// True when [action] (default view) is ticked for [module].
  /// The main admin can do everything.
  bool can(String module, [String action = "view"]) =>
      isAdmin || (permissions[module]?.contains(action) ?? false);

  /// Modules this user may open, in navigation order.
  List<String> get viewModules =>
      [for (final m in moduleNames) if (can(m)) m];

  factory AppUser.fromJson(Json j) => AppUser(
        id: "${j["id"] ?? ""}",
        username: "${j["username"] ?? ""}",
        name: "${j["name"] ?? j["username"] ?? ""}",
        role: "${j["role"] ?? "staff"}",
        permissions: parsePermissions(j["permissions"]),
        mustChangePassword: j["mustChangePassword"] == true,
        active: j["active"] != false && j["disabled"] != true,
        linkedName:
            j["linkedName"]?.toString() ?? j["contractorName"]?.toString(),
        linkedType: j["linkedType"]?.toString(),
        linkedId: j["linkedId"]?.toString(),
        theme: j["theme"] is num ? (j["theme"] as num).toInt() : null,
        themeLocked: j["themeLocked"] == true,
      );

  Json toJson() => {
        "id": id,
        "username": username,
        "name": name,
        "role": role,
        "permissions": permissionsToJson(permissions),
        "mustChangePassword": mustChangePassword,
        "active": active,
        "linkedName": linkedName,
        "linkedType": linkedType,
        "linkedId": linkedId,
        "theme": theme,
        "themeLocked": themeLocked,
      };
}

String strOf(Map<dynamic, dynamic> j, List<String> keys, [String fallback = ""]) {
  for (final k in keys) {
    final v = j[k];
    if (v != null && "$v".trim().isNotEmpty) return "$v";
  }
  return fallback;
}

num numOf(Map<dynamic, dynamic> j, List<String> keys) {
  for (final k in keys) {
    final v = j[k];
    if (v is num) return v;
    final parsed = num.tryParse("${v ?? ""}");
    if (parsed != null) return parsed;
  }
  return 0;
}

/// Nested object section of a summary payload, or empty.
Json sectionOf(Map<dynamic, dynamic> j, List<String> keys) {
  for (final k in keys) {
    if (j[k] is Map) return (j[k] as Map).cast<String, dynamic>();
  }
  return const {};
}

/// List of objects inside a payload (summary sections, shares, ...).
List<Json> jsonListOf(dynamic raw) {
  if (raw is! List) return const [];
  return [
    for (final e in raw)
      if (e is Map) e.cast<String, dynamic>(),
  ];
}

/// Per-work-type rates from a contractor/labourer record.
Map<String, num> ratesOf(Json j) {
  final raw = j["rates"];
  if (raw is Map) {
    return {
      for (final e in raw.entries)
        "${e.key}": e.value is num
            ? e.value as num
            : num.tryParse("${e.value}") ?? 0,
    };
  }
  // Labourers / bori workers carry a single flat rate.
  final flat = numOf(j, ["rate"]);
  return flat == 0 ? const {} : {for (final t in workTypeNames) t: flat};
}

String fmtNum(num v) {
  if (v == v.roundToDouble()) {
    final s = v.toInt().toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0 && s[i - 1] != "-") buf.write(",");
      buf.write(s[i]);
    }
    return buf.toString();
  }
  return v.toStringAsFixed(2);
}

String todayIso() {
  final d = DateTime.now();
  return "${d.year.toString().padLeft(4, "0")}-"
      "${d.month.toString().padLeft(2, "0")}-"
      "${d.day.toString().padLeft(2, "0")}";
}

String isoOf(DateTime d) =>
    "${d.year.toString().padLeft(4, "0")}-${d.month.toString().padLeft(2, "0")}-${d.day.toString().padLeft(2, "0")}";
