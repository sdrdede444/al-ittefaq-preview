import "dart:convert";

import "package:flutter/material.dart";
import "package:shared_preferences/shared_preferences.dart";

import "../api.dart";
import "../app_config.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "admin_config.dart";
import "calculator.dart";
import "daily_report.dart";
import "demo_common.dart";
import "gate.dart";
import "gallery.dart";
import "contacts.dart";
import "khata.dart";
import "lab.dart";
import "trainer.dart";
import "qabli_wapsi.dart";
import "store.dart";
import "labour_khata.dart";
import "my_dashboard.dart";
import "messages.dart";
import "accounts.dart";
import "staff.dart";
import "stock.dart";

/// Owner dashboard (demo settings): date, search bar on top, stock
/// hisaab with big totals + small breakdown, 3-button weight selector,
/// admin add-variety, and closed boxes that each open a new page.
/// Data: GET /api/dashboard-owner, POST /api/dashboard-weight.
/// Boxes are permission-gated; colours/fonts/design unchanged.
class OwnerDashboard extends StatefulWidget {
  const OwnerDashboard({super.key, required this.onOpenTab, this.onSearch});
  final void Function(String tabId) onOpenTab;
  final VoidCallback? onSearch;
  @override
  State<OwnerDashboard> createState() => _OwnerDashboardState();
}

class _OwnerDashboardState extends State<OwnerDashboard> {
  late Future<Json> _load;
  bool _failed = false;
  bool _savingWeight = false;
  bool _editMode = false;
  // fix59: finger-slide reorder — optimistic local order while the
  // server save is in flight; dragging/hover ids drive the blink.
  List<String>? _localOrder;
  String? _draggingId;
  String? _hoverId;
  List<String>? _layoutBoxes;
  Json _my = const {};
  bool _udhaarOwnerVisible = false;
  // Last time THIS user opened each dashboard box (per username, on
  // this phone). Entries newer than that make the box glow.
  Map<String, String> _boxSeen = {};
  bool _boxSeenLoaded = false;

  Future<void> _loadBoxSeen(String username) async {
    if (_boxSeenLoaded) return;
    _boxSeenLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString("boxSeen_$username");
      if (raw != null && raw.isNotEmpty) {
        _boxSeen = (jsonDecode(raw) as Map)
            .map((k, v) => MapEntry("$k", "$v"));
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _markBoxSeen(String username, String boxId) async {
    _boxSeen = {..._boxSeen, boxId: DateTime.now().toUtc().toIso8601String()};
    if (mounted) setState(() {});
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString("boxSeen_$username", jsonEncode(_boxSeen));
    } catch (_) {}
  }

  /// How many entries in [boxId] are newer than this user's last
  /// opening of it. First ever opening: today's entries count as new.
  int _newCountFor(Json data, String boxId) {
    final upd = sectionOf(sectionOf(data, ["boxUpdates"]), [boxId]);
    final stamps = upd["stamps"];
    if (stamps is! List || stamps.isEmpty) return 0;
    final seen = _boxSeen[boxId];
    final cutoff = seen ??
        DateTime(DateTime.now().year, DateTime.now().month,
                DateTime.now().day)
            .toUtc()
            .toIso8601String();
    return stamps.where((t) => "$t".compareTo(cutoff) > 0).length;
  }

  @override
  void initState() {
    super.initState();
    _load = _fetch();
  }

  Future<Json> _fetch() async {
    try {
      final data = await Api.instance.dashboardOwner();
      _udhaarOwnerVisible = data["udhaarOwnerVisible"] == true;
      final layout = sectionOf(data, ["layout"]);
      _layoutBoxes = layout["boxes"] is List
          ? [for (final b in layout["boxes"] as List) "$b"]
          : null;
      try {
        _my = await Api.instance.myDashboard();
        data["my"] = _my;
        final myLayout = sectionOf(_my, ["layout"]);
        if (myLayout["boxes"] is List) {
          _layoutBoxes = [for (final b in myLayout["boxes"] as List) "$b"];
        }
      } catch (_) {
        // Own-info card is best-effort on old servers.
      }
      final cfg = sectionOf(data, ["config"]);
      if (cfg.isNotEmpty) {
        AppConfigCache.set(cfg);
      } else {
        await AppConfigCache.load();
      }
      _failed = false;
      return data;
    } catch (_) {
      // Backend not ready / not permitted: boxes still work.
      _failed = true;
      return const {};
    }
  }

  void _reload() => setState(() => _load = _fetch());

  Future<void> _setWeight(Object value) async {
    final s = AppScope.of(context).s;
    setState(() => _savingWeight = true);
    try {
      await Api.instance.setDashboardWeight(value);
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _savingWeight = false);
    }
  }

  Future<void> _addVariety() async {
    final s = AppScope.of(context).s;
    final name = TextEditingController();
    final nameEn = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s.t("addVariety")),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: name,
            decoration: InputDecoration(labelText: s.t("newVariety")),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: nameEn,
            decoration:
                const InputDecoration(labelText: "Name (English)"),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(s.t("cancel"))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(s.t("save"))),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty || !mounted) return;
    try {
      await Api.instance.createVariety({
        "name": name.text.trim(),
        if (nameEn.text.trim().isNotEmpty) "nameEn": nameEn.text.trim(),
      });
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  String _breakdownLabel(Json row) {
    final s = AppScope.of(context).s;
    final parts = <String>[
      strOf(row, ["variety", "name", "label", "title"]),
      if (strOf(row, ["riceType", "type"]).isNotEmpty)
        s.t(strOf(row, ["riceType", "type"])),
      if (strOf(row, ["grade"]).isNotEmpty)
        strOf(row, ["grade"]),
    ].where((e) => e.trim().isNotEmpty).toList();
    return parts.isEmpty ? "—" : parts.join(" — ");
  }

  Widget _stockCard(String title, Json section, IconData icon, {Color? color, Color? bg}) {
    final s = AppScope.of(context).s;
    final breakdown = jsonListOf(section["breakdown"]);
    // fix85: paddy card golden-brown, rice card light white-green —
    // the difference must be visible at a glance (Shan).
    final card = Card(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: color ?? AppColors.green, width: 2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (color == AppColors.paddy || color == AppColors.rice)
              ClipOval(
                  child: Image.asset(
                      color == AppColors.paddy
                          ? "assets/paddy.png"
                          : "assets/rice.png",
                      width: 40,
                      height: 40,
                      fit: BoxFit.cover))
            else
              CircleAvatar(radius: 24, backgroundColor: bg ?? AppColors.mint, child: Icon(icon, color: color ?? AppColors.green, size: 25)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: color ?? AppColors.green)),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(fmtNum(numOf(section, ["totalMaund", "maund"])),
                  style: TextStyle(
                      fontSize: 36,
                      height: 1.1,
                      fontWeight: FontWeight.w900,
                      color: color ?? AppColors.green)),
              Text(s.t("maund"),
                  style: const TextStyle(color: AppColors.muted)),
            ]),
          ]),
          Text(
              "${fmtNum(numOf(section, ["totalBags", "bags"]))} ${s.t("bagsPlural")}  •  ${fmtNum(numOf(section, ["totalKg", "kg"]))} kg",
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w700)),
          if (breakdown.isNotEmpty) ...[
            const Divider(height: 22),
            Text(s.t("breakdown"),
                style: const TextStyle(
                    color: AppColors.muted, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            for (final row in breakdown)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(children: [
                  Expanded(
                    child: Text(_breakdownLabel(row),
                        style: const TextStyle(fontSize: 14.5)),
                  ),
                  Text(
                    "${fmtNum(numOf(row, ["totalBags", "bags"]))} ${s.t("bags")}  •  ${fmtNum(numOf(row, ["totalMaund", "maund"]))} ${s.t("maund")}",
                    style: const TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w800),
                  ),
                ]),
              ),
          ],
        ]),
      ),
    );
    // fix85 (Shan): small 3D element sitting on top of the card,
    // cut-out style — like a bori placed on the card, not big.
    if (color != AppColors.paddy && color != AppColors.rice) return card;
    return Stack(clipBehavior: Clip.none, children: [
      card,
      PositionedDirectional(
        top: -14,
        end: 14,
        child: Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withValues(alpha: .22),
                  blurRadius: 8,
                  offset: const Offset(0, 4)),
            ],
          ),
          child: ClipOval(
              child: Image.asset(
                  color == AppColors.paddy
                      ? "assets/paddy.png"
                      : "assets/rice.png",
                  width: 42,
                  height: 42,
                  fit: BoxFit.cover)),
        ),
      ),
    ]);
  }

  Widget _miniBtn(IconData icon, String tip, VoidCallback? onTap,
      {bool red = false}) {
    return IconButton(
      tooltip: tip,
      visualDensity: VisualDensity.compact,
      iconSize: 17,
      icon: Icon(icon, color: red ? AppColors.red : AppColors.green),
      onPressed: onTap,
    );
  }

  Future<void> _saveDash(void Function(Json dash) change) async {
    final s = AppScope.of(context).s;
    final config = copyConfig();
    change(sectionOf(config, ["dashboard"]));
    try {
      final saved = await Api.instance.saveAppConfig(config);
      AppConfigCache.set(sectionOf(saved, ["config"]));
      if (mounted) {
        showSnack(context, s.t("configSavedAll"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _hideBox(String id, String label) async {
    final s = AppScope.of(context).s;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text("${s.t("hideBox")} — $label"),
        content: Text(s.t("hideBoxConfirm")),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(s.t("cancel"))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(s.t("hideBox"))),
        ],
      ),
    );
    if (ok != true) return;
    await _saveDash((dash) {
      dash["hidden"] = [...AppConfigCache.hidden, id];
    });
  }

  Future<void> _restoreBox(String id) => _saveDash((dash) {
        dash["hidden"] =
            AppConfigCache.hidden.where((x) => x != id).toList();
      });

  /// fix59: drop a finger-dragged box onto [targetId]; new order is
  /// saved server-side (dashboard order setting) so every phone sees
  /// it. No arrow buttons.
  Future<void> _dropBox(
      List<(String, String, IconData, bool, Widget Function())> boxes,
      String draggedId,
      String targetId) async {
    final ids = [for (final b in boxes) b.$1];
    final from = ids.indexOf(draggedId);
    final to = ids.indexOf(targetId);
    if (from < 0 || to < 0 || from == to) return;
    ids.removeAt(from);
    ids.insert(to, draggedId);
    setState(() {
      _localOrder = ids;
      _draggingId = null;
      _hoverId = null;
    });
    await _saveDash((dash) {
      dash["order"] = [...ids, ...AppConfigCache.hidden];
    });
  }

  Future<void> _renameBox(String id, String current) async {
    final s = AppScope.of(context).s;
    final ur = TextEditingController(text: current);
    final en = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s.t("renameBox")),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: ur,
              decoration: InputDecoration(labelText: s.t("boxNameUr"))),
          const SizedBox(height: 10),
          TextField(
              controller: en,
              decoration: InputDecoration(labelText: s.t("boxNameEn"))),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(s.t("cancel"))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(s.t("save"))),
        ],
      ),
    );
    if (ok != true) return;
    await _saveDash((dash) {
      final renamed =
          Map<String, dynamic>.from(sectionOf(dash, ["renamed"]));
      renamed[id] = {"ur": ur.text.trim(), "en": en.text.trim()};
      dash["renamed"] = renamed;
    });
  }

  /// Stock hero: paddy آیا/کرش/نکاس/باقی + rice بنا/نکاس/باقی with
  /// mini-bars, today vs total, locations and variety remaining.
  Widget _stockFlowCard(Json data) {
    final s = AppScope.of(context).s;
    final flow = sectionOf(data, ["stockFlow"]);
    if (flow.isEmpty) return const SizedBox.shrink();
    final paddy = sectionOf(flow, ["paddy"]);
    final rice = sectionOf(flow, ["rice"]);
    final pToday = sectionOf(paddy, ["today"]);
    final rToday = sectionOf(rice, ["today"]);
    final loc = sectionOf(paddy, ["locations"]);
    Widget bar(String label, num value, num max, Color color) {
      final frac = max <= 0 ? 0.0 : (value / max).clamp(0.0, 1.0);
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          SizedBox(
              width: 86,
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: frac.toDouble(),
                minHeight: 10,
                backgroundColor: AppColors.mint,
                color: color,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text("${fmtNum(value)} ${s.t("bags")}",
              style: const TextStyle(fontWeight: FontWeight.w900)),
        ]),
      );
    }

    final pArrived = numOf(paddy, ["arrivedBags"]);
    final rMade = numOf(rice, ["madeBags"]);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.inventory_2_outlined, color: AppColors.green),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    s.isUrdu ? "اسٹاک حساب — آیا، کرش، نکاس، باقی" : "Stock — In, Crushed, Out, Remaining",
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w900)),
              ),
            ]),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.paddyBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.paddy, width: 1.5),
              ),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
            Row(children: [
              const Icon(Icons.grass, color: AppColors.paddy, size: 22),
              const SizedBox(width: 6),
              Text(s.t("paddyStock"),
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: AppColors.paddy)),
            ]),
            const SizedBox(height: 6),
            bar(s.isUrdu ? "آیا" : "Arrived", pArrived, pArrived, AppColors.paddy),
            bar(s.isUrdu ? "کرش ہوا" : "Crushed",
                numOf(paddy, ["crushedBags"]), pArrived, AppColors.gold),
            bar(s.isUrdu ? "نکاس ہوا" : "Dispatched",
                numOf(paddy, ["nikasiBags"]), pArrived, AppColors.red),
            bar(s.isUrdu ? "باقی پڑا" : "Remaining",
                numOf(paddy, ["remainingBags"]), pArrived,
                AppColors.paddy),
            Text(
              "${s.t("today")}: ${s.isUrdu ? "آیا" : "in"} ${fmtNum(numOf(pToday, ["arrivedBags"]))} • "
              "${s.t("crushing")} ${fmtNum(numOf(pToday, ["crushedBags"]))} • "
              "${s.t("nikasi")} ${fmtNum(numOf(pToday, ["nikasiBags"]))} ${s.t("bags")}   |   "
              "${s.isUrdu ? "ہودی پر" : "Hodi"} ${fmtNum(numOf(loc, ["hodi"]))} • "
              "${s.isUrdu ? "شیڈ کے نیچے" : "Under shed"} ${fmtNum(numOf(loc, ["shed"]))}",
              style: const TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            if (jsonListOf(paddy["byVariety"]).isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final v in jsonListOf(paddy["byVariety"]))
                  Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                        v["negative"] == true || v["low"] == true
                            ? Icons.warning_amber_outlined
                            : Icons.grass,
                        size: 16,
                        color: v["negative"] == true
                            ? AppColors.red
                            : AppColors.paddy),
                    backgroundColor: Colors.white70,
                    label: Text(
                        "${strOf(v, ["variety"])}: ${fmtNum(numOf(v, ["remainingBags"]))} ${s.t("bags")}"),
                  ),
              ]),
            ],
                  ]),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.riceBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.rice, width: 1.5),
              ),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
            Row(children: [
              const Icon(Icons.rice_bowl, color: AppColors.rice, size: 22),
              const SizedBox(width: 6),
              Text(s.t("riceStock"),
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: AppColors.rice)),
            ]),
            const SizedBox(height: 6),
            bar(s.isUrdu ? "بنا تھا" : "Made", rMade, rMade, AppColors.rice),
            bar(s.isUrdu ? "نکاس ہو گیا" : "Dispatched",
                numOf(rice, ["nikasiBags"]), rMade, AppColors.red),
            bar(s.isUrdu ? "باقی بچا" : "Remaining",
                numOf(rice, ["remainingBags"]), rMade,
                AppColors.rice),
            Text(
              "${s.t("today")}: ${s.t("made")} ${fmtNum(numOf(rToday, ["madeBags"]))} • "
              "${s.t("nikasi")} ${fmtNum(numOf(rToday, ["nikasiBags"]))} ${s.t("bags")}",
              style: const TextStyle(color: AppColors.muted, fontSize: 13),
            ),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _warningsCard(Json data) {
    final s = AppScope.of(context).s;
    final warnings =
        jsonListOf(sectionOf(data, ["stockFlow"])["warnings"]);
    return BlinkRed(
      child: Card(
      color: const Color(0xFFFFE3E3),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.warning_amber_outlined, color: Color(0xFFB00020)),
            const SizedBox(width: 8),
            Text(s.isUrdu ? "اسٹاک انتباہ" : "Stock Warning",
                style: const TextStyle(fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 6),
          for (final w in warnings)
            Text(
              "🔴 ${strOf(w, ["category"]) == "bardana" ? s.t("bardanaLow") : strOf(w, ["kind"]) == "negative" ? (s.isUrdu ? "منفی اسٹاک" : "Negative stock") : (s.isUrdu ? "کم اسٹاک" : "Low stock")}: "
              "${strOf(w, ["variety"])} ${strOf(w, ["grade"])} — "
              "${fmtNum(numOf(w, ["remainingBags"]))} ${s.t("bags")}",
              style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFB00020)),
            ),
        ]),
      ),
      ),
    );
  }

  /// Accounts-wise khata totals. Amounts arrive only for the main
  /// admin (server enforces no-money-on-dashboard for owners).
  Widget _accountsCard(Json data) {
    final s = AppScope.of(context).s;
    final boxes = jsonListOf(data["khataBoxes"]);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.account_balance_wallet_outlined,
                color: AppColors.green),
            const SizedBox(width: 8),
            Text(s.isUrdu ? "کھاتوں کا حساب" : "Accounts Summary",
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 10),
          for (final b in boxes)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                  child: Text(strOf(b, ["label"]),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                Text(
                  b.containsKey("total")
                      ? "${s.t("today")} ${fmtNum(numOf(b, ["todayTotal"]))} • ${s.t("grandTotal")} ${fmtNum(numOf(b, ["total"]))}"
                      : "${fmtNum(numOf(b, ["gates"]))} ${s.t("gateKhata")}",
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ]),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user!;
    _loadBoxSeen(user.username);
    bool can(String module) => user.can(module);
    bool canAny(List<String> modules) => modules.any(can);
    final canChangeWeight = user.isAdmin || user.role == "storekeeper";

    // Closed boxes: id, label, icon, permission, page builder.
    // Admin-arranged on the server (hide / rename / reorder / custom
    // khata boxes) — no new APK needed to change them.
    // fix61: boxes ONLY the khatas Shan listed; cameras removed,
    // packing inside rice, attendance inside guard.
    final builtinBoxes = <(String, String, IconData, bool, Widget Function())>[
      ("paddy", "paddy", Icons.grass, canAny(["gate", "stock"]),
          () => const GateScreen(preset: "arrival")),
      ("rice", "rice", Icons.rice_bowl_outlined, can("stock"),
          () => const StockScreen(mode: "rice")),
      ("kachra", "kachra", Icons.delete_sweep_outlined,
          canAny(["kachra", "accounts"]), () => const KhataScreen(type: "kachra")),
      ("misc", "misc", Icons.receipt_long_outlined, canAny(["misc", "accounts"]),
          () => const KhataScreen(type: "misc")),
      ("miscNikasi", "miscNikasiKhata", Icons.output_outlined,
          canAny(["misc", "accounts"]),
          () => const KhataScreen(type: "miscNikasi")),
      ("kitchen", "kitchen", Icons.restaurant_outlined,
          canAny(["kitchen", "accounts"]),
          () => const KhataScreen(type: "kitchen")),
      ("labourKhata", "labourKhata", Icons.engineering_outlined,
          canAny(["labour", "contractors", "bori", "dailymazdoori"]),
          () => const LabourKhataScreen()),
      ("accountant", "accounts", Icons.account_balance_wallet_outlined,
          can("accounts"), () => const AccountsOverviewScreen()),
      ("guard", "guard", Icons.shield_outlined,
          canAny(["attendance", "gate"]), () => const StaffScreen()),
      ("gallery", "gallery", Icons.photo_library_outlined, can("gallery"),
          () => const GalleryScreen()),
      ("contacts", "contacts", Icons.contacts_outlined, can("contacts"),
          () => const ContactsScreen()),
      ("store", "factoryGoodsStock", Icons.storefront_outlined, can("store"),
          () => const StoreScreen()),
      ("qabliWapsi", "qabliWapsi", Icons.assignment_return_outlined,
          canAny(["repair", "udhaar"]) &&
              (user.role != "owner" || _udhaarOwnerVisible || can("repair")),
          () => const QabliWapsiScreen()),
      ("bardanaArrival", "bardanaArrival", Icons.inventory_2_outlined,
          canAny(["bardanaArrival", "accounts"]),
          () => const KhataScreen(type: "bardanaArrival")),
      ("petrol", "petrolKhata", Icons.local_gas_station_outlined,
          canAny(["petrol", "accounts"]),
          () => const KhataScreen(type: "petrol")),
      ("lab", "labReport", Icons.science_outlined, can("lab"),
          () => const LabScreen()),
      ("trainer", "trainer", Icons.school_outlined, can("lab"),
          () => const TrainerScreen()),
      ("dailyReport", "dailyReport", Icons.summarize_outlined,
          can("reports"), () => const DailyReportScreen()),
      ("calculator", "calculator", Icons.calculate_outlined, true,
          () => const CalculatorScreen()),
    ];
    final customBoxes = <(String, String, IconData, bool, Widget Function())>[
      for (final b in AppConfigCache.custom)
        (
          strOf(b, ["id"]),
          strOf(b, ["id"]),
          boxIcon(strOf(b, ["icon"])),
          can(strOf(b, ["perm"], "misc")),
          () => strOf(b, ["kind"]) == "module"
              ? _ModuleBoxPage(
                  target: strOf(b, ["target"], "dashboard"),
                  onOpenTab: widget.onOpenTab)
              : KhataScreen(type: strOf(b, ["id"])),
        ),
    ];
    final allBoxes = [...builtinBoxes, ...customBoxes];
    final hiddenIds = AppConfigCache.hidden;
    final orderIds = AppConfigCache.order;
    int rank(String id) {
      final i = orderIds.indexOf(id);
      return i < 0 ? 1000 + allBoxes.indexWhere((b) => b.$1 == id) : i;
    }

    // Per-person dashboard (admin-designed): layout.boxes, when set,
    // is exactly what this person sees, in that order. Permission
    // ticks still gate every box. Null = global admin arrangement.
    final layoutBoxes = _layoutBoxes;
    final boxes = layoutBoxes != null
        ? [
            for (final id in layoutBoxes)
              ...allBoxes.where((b) => b.$1 == id && b.$4),
          ]
        : (allBoxes.where((b) => b.$4 && !hiddenIds.contains(b.$1)).toList()
          ..sort((a, b) {
            final lo = _localOrder;
            if (lo != null) {
              final ia = lo.indexOf(a.$1), ib = lo.indexOf(b.$1);
              if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
            }
            return rank(a.$1).compareTo(rank(b.$1));
          }));
    String boxLabel((String, String, IconData, bool, Widget Function()) b) =>
        AppConfigCache.renamedTitle(b.$1, s.isUrdu) ??
        AppConfigCache.customTitle(b.$1, s.isUrdu) ??
        s.t(b.$2);

    return FutureBuilder<Json>(
      future: _load,
      builder: (context, snap) {
        final data = snap.data ?? const <String, dynamic>{};
        final date = strOf(data, ["date"], todayIso());
        final parsed = DateTime.tryParse(date);
        final dateLabel = parsed == null
            ? date
            : "${s.t("weekday_${parsed.weekday}")}، ${parsed.day} "
                "${s.t("month_${parsed.month}")} ${parsed.year}  •  $date";
        final paddy = sectionOf(data, ["paddy"]);
        final rice = sectionOf(data, ["rice"]);
        final today = sectionOf(data, ["today"]);
        final weightsMap = sectionOf(data, ["weights"]);
        const shownWeights = <Object>["company", "party", "afterCut"];
        final selected = data["selectedWeight"] ?? "company";
        String weightLabel(Object w) {
          final kg = numOf(weightsMap, ["${w}Kg"]);
          final name = s.t(w == "company"
              ? "companyWeight"
              : w == "party"
                  ? "partyWeight"
                  : "afterCutWeight");
          return kg == 0 ? name : "$name\n${fmtNum(kg)} kg";
        }

        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            // Search bar on top — opens global search.
            if (widget.onSearch != null) ...[
              Card(
                child: InkWell(
                  onTap: widget.onSearch,
                  borderRadius: BorderRadius.circular(24),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                    child: Row(children: [
                      const Icon(Icons.search, color: AppColors.green),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(s.t("searchHint"),
                            style: const TextStyle(color: AppColors.muted)),
                      ),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],
            Text(dateLabel,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: AppColors.green)),
            const SizedBox(height: 4),
            // Gemini spec: swipeable dashboard pages, dots, no arrows.
            if (can("stock") || can("reports") || user.isAdmin) ...[
              _SwipeStockPages(
                paddy: paddy,
                rice: rice,
                onOpenStock: can("stock")
                    ? () => openBoxPage(
                        context, s.t("paddyStock"), const StockScreen(mode: "paddy"))
                    : null,
              ),
              const SizedBox(height: 14),
            ],
            if (!user.isAdmin && _my.isNotEmpty) ...[
              MyDashboardCard(data: _my),
              const SizedBox(height: 14),
            ],
            if (can("stock") || can("reports") || user.isAdmin)
              Text(s.t("stockHisaab"), style: urduHeading(22)),
            if (_failed) ...[
              const SizedBox(height: 6),
              Text(s.t("couldNotLoad"),
                  style: const TextStyle(color: AppColors.muted)),
            ],
            const SizedBox(height: 12),
            if (snap.connectionState == ConnectionState.waiting &&
                !snap.hasData)
              const Center(child: CircularProgressIndicator())
            else if (can("stock") || can("reports") || user.isAdmin) ...[
              InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: can("stock")
                    ? () => openBoxPage(context, s.t("paddyStock"),
                        const StockScreen(mode: "paddy"))
                    : null,
                child: _stockCard(s.t("paddyStock"), paddy, Icons.grass,
                    color: AppColors.paddy, bg: AppColors.paddyBg),
              ),
              const SizedBox(height: 12),
              InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: can("stock")
                    ? () => openBoxPage(context, s.t("riceStock"),
                        const StockScreen(mode: "rice"))
                    : null,
                child: _stockCard(s.t("riceStock"), rice, Icons.rice_bowl,
                    color: AppColors.rice, bg: AppColors.riceBg),
              ),
              _stockFlowCard(data),
              if (jsonListOf(sectionOf(data, ["stockFlow"])["warnings"])
                  .isNotEmpty) ...[
                const SizedBox(height: 12),
                _warningsCard(data),
              ],
              if (jsonListOf(data["khataBoxes"]).isNotEmpty) ...[
                const SizedBox(height: 12),
                _accountsCard(data),
              ],
              if (jsonListOf(data["riceGradeStock"]).isNotEmpty) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.t("gradeStock"),
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 8),
                          for (final r in jsonListOf(data["riceGradeStock"]))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(children: [
                                Expanded(
                                  child: Text(
                                      "${strOf(r, ["variety"])} "
                                      "${strOf(r, ["riceType"]) == "steam" ? s.t("steam") : strOf(r, ["riceType"]) == "sela" ? s.t("sela") : strOf(r, ["riceType"])}"
                                      " — ${strOf(r, ["grade"])}"),
                                ),
                                Text(
                                  "${s.t("made")} ${fmtNum(numOf(r, ["madeBags"]))} • "
                                  "${s.t("nikasi")} ${fmtNum(numOf(r, ["nikasiBags"]))} • "
                                  "${s.t("remaining")} ${fmtNum(numOf(r, ["remainingBags"]))}",
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800),
                                ),
                              ]),
                            ),
                        ]),
                  ),
                ),
              ],
            ],
            if (can("stock") || can("reports") || user.isAdmin) ...[
            const SizedBox(height: 14),
            // Weight selector: 3 buttons, selected deep green.
            Text(s.t("chooseWeight"),
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Row(children: [
              for (var i = 0; i < shownWeights.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: canChangeWeight && !_savingWeight
                        ? () => _setWeight(shownWeights[i])
                        : null,
                    child: Container(
                      height: 54,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: "$selected" == "${shownWeights[i]}"
                            ? AppColors.deep
                            : AppColors.mint,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                            color: "$selected" == "${shownWeights[i]}"
                                ? AppColors.gold
                                : AppColors.green,
                            width:
                                "$selected" == "${shownWeights[i]}" ? 2 : 1),
                      ),
                      child: Text(
                        weightLabel(shownWeights[i]),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            color: "$selected" == "${shownWeights[i]}"
                                ? Colors.white
                                : AppColors.green),
                      ),
                    ),
                  ),
                ),
              ],
            ]),
            if (user.isAdmin) ...[
              const SizedBox(height: 12),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: NewEntryButton(
                  label: "+ ${s.t("addVariety")}",
                  onPressed: _addVariety,
                ),
              ),
            ],
            if (today.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(s.t("today"),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    for (final e in today.entries)
                      detailLine(
                        switch (e.key) {
                          "arrival" || "paddyArrival" => s.t("todayArrival"),
                          "crushing" || "crushed" => s.t("todayCrushing"),
                          "output" || "packing" => s.t("todayOutput"),
                          "gateIn" => s.t("goodsIn"),
                          "gateOut" => s.t("goodsOut"),
                          _ => e.key,
                        },
                        e.value is Map
                            ? "${fmtNum(numOf((e.value as Map).cast<String, dynamic>(), ["bags", "totalBags", "total"]))} ${s.t("bags")}  •  ${fmtNum(numOf((e.value as Map).cast<String, dynamic>(), ["totalMaund", "maund"]))} ${s.t("maund")}"
                            : fmtNum(num.tryParse("${e.value}") ?? 0),
                      ),
                  ]),
                ),
              ),
            ],
            ],
            const SizedBox(height: 18),
            Row(children: [
              Expanded(child: Text(s.t("sections"), style: urduHeading(20))),
              if (user.isAdmin)
                TextButton.icon(
                  onPressed: () => setState(() => _editMode = !_editMode),
                  icon: Icon(
                      _editMode ? Icons.check : Icons.dashboard_customize_outlined,
                      size: 18),
                  label: Text(
                      _editMode ? s.t("doneEditing") : s.t("editDashboard")),
                ),
            ]),
            if (_editMode && user.isAdmin) ...[
              const SizedBox(height: 6),
              Text(s.t("dashboardBoxesHint"),
                  style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 8),
              Wrap(spacing: 10, children: [
                NewEntryButton(
                  label: "+ ${s.t("addBox")}",
                  onPressed: () async {
                    await openBoxPage(
                        context, s.t("adminConfig"), const AdminConfigScreen());
                    if (mounted) _reload();
                  },
                ),
              ]),
              if (hiddenIds.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(s.t("hiddenBoxes"),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                for (final id in hiddenIds)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.visibility_off_outlined,
                        color: AppColors.muted),
                    title: Text(AppConfigCache.renamedTitle(id, s.isUrdu) ??
                        AppConfigCache.customTitle(id, s.isUrdu) ??
                        s.t(id)),
                    trailing: TextButton(
                      onPressed: () => _restoreBox(id),
                      child: Text(s.t("restoreBox")),
                    ),
                  ),
              ],
            ],
            if (user.isAdmin && layoutBoxes == null) ...[
              const SizedBox(height: 4),
              Text(
                  s.isUrdu
                      ? "خانے کو دبا کر انگلی سے سلائیڈ کریں، ترتیب خود محفوظ ہو جائے گی"
                      : "Long-press a box and slide it; the order saves itself",
                  style: const TextStyle(color: AppColors.muted)),
            ],
            const SizedBox(height: 10),
            if (boxes.isEmpty)
              const EmptyState()
            else
              ClosedBoxGrid(boxes: [
                for (var i = 0; i < boxes.length; i++)
                  Builder(builder: (context) {
                    final box = boxes[i];
                    final canDrag = user.isAdmin && layoutBoxes == null;
                    Widget inner = Stack(children: [
                      Positioned.fill(
                        child: ClosedBox(
                          label: boxLabel(box),
                          icon: box.$3,
                          newCount:
                              _editMode ? 0 : _newCountFor(data, box.$1),
                          onTap: _editMode
                              ? () {}
                              : () {
                                  _markBoxSeen(user.username, box.$1);
                                  openBoxPage(
                                      context, boxLabel(box), box.$5());
                                },
                        ),
                      ),
                      if (_hoverId == box.$1 && _draggingId != box.$1)
                        const Positioned.fill(
                          child: IgnorePointer(
                            child: DragBlink(child: SizedBox.expand()),
                          ),
                        ),
                      if (_editMode && user.isAdmin)
                        PositionedDirectional(
                          top: 2,
                          end: 2,
                          child:
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            _miniBtn(Icons.edit_outlined, s.t("renameBox"),
                                () => _renameBox(box.$1, boxLabel(box))),
                            _miniBtn(Icons.delete_outline, s.t("hideBox"),
                                () => _hideBox(box.$1, boxLabel(box)),
                                red: true),
                          ]),
                        ),
                    ]);
                    if (!canDrag) return inner;
                    // fix59: long-press then slide with the finger;
                    // golden light glows/flashes on the moving box,
                    // drop saves the new order on the server at once.
                    return DragTarget<String>(
                      onWillAcceptWithDetails: (d) {
                        if (d.data != box.$1) {
                          setState(() => _hoverId = box.$1);
                        }
                        return d.data != box.$1;
                      },
                      onLeave: (_) {
                        if (_hoverId == box.$1) {
                          setState(() => _hoverId = null);
                        }
                      },
                      onAcceptWithDetails: (d) =>
                          _dropBox(boxes, d.data, box.$1),
                      builder: (_, __, ___) => LongPressDraggable<String>(
                        data: box.$1,
                        delay: const Duration(milliseconds: 220),
                        onDragStarted: () =>
                            setState(() => _draggingId = box.$1),
                        onDragEnd: (_) => setState(() {
                          _draggingId = null;
                          _hoverId = null;
                        }),
                        feedback: Material(
                          color: Colors.transparent,
                          child: SizedBox(
                            width: 168,
                            height: 134,
                            child: Transform.scale(
                              scale: 1.07,
                              child: DragBlink(
                                child: ClosedBox(
                                  label: boxLabel(box),
                                  icon: box.$3,
                                  onTap: () {},
                                ),
                              ),
                            ),
                          ),
                        ),
                        childWhenDragging:
                            Opacity(opacity: 0.3, child: inner),
                        child: inner,
                      ),
                    );
                  }),
              ]),
            const SizedBox(height: 16),
          ]),
        );
      },
    );
  }
}


/// Custom box that opens an existing section tab.
class _ModuleBoxPage extends StatelessWidget {
  const _ModuleBoxPage({required this.target, required this.onOpenTab});
  final String target;
  final void Function(String tabId) onOpenTab;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(boxIcon("box"), size: 44, color: AppColors.green),
          const SizedBox(height: 12),
          Text(s.module(target),
              style: const TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w900)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              onOpenTab(target);
            },
            child: Text(s.t("tapToOpen")),
          ),
        ]),
      ),
    );
  }
}

/// Swipeable stock pages (Gemini spec): total / variety-wise /
/// gate-wise / where-lying. Finger swipe, pagination dots, no arrows.
/// Tapping a page opens the full stock board.
class _SwipeStockPages extends StatefulWidget {
  const _SwipeStockPages(
      {required this.paddy, required this.rice, this.onOpenStock});
  final Json paddy;
  final Json rice;
  final VoidCallback? onOpenStock;
  @override
  State<_SwipeStockPages> createState() => _SwipeStockPagesState();
}

class _SwipeStockPagesState extends State<_SwipeStockPages> {
  int _page = 0;

  Widget _pageCard(String title, IconData icon, List<String> lines) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: widget.onOpenStock,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(icon, color: AppColors.green, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Text(title,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w800))),
                  const Icon(Icons.swipe_outlined,
                      color: AppColors.muted, size: 18),
                ]),
                const SizedBox(height: 8),
                for (final l in lines.take(5))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(l,
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700)),
                  ),
              ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    String totalLine(String label, Json sec) =>
        "$label: ${fmtNum(numOf(sec, ["totalMaund", "maund"]))} ${s.t("maund")} • "
        "${fmtNum(numOf(sec, ["totalBags", "bags"]))} ${s.t("bagsPlural")}";
    List<String> breakdownLines(Json sec) => [
          for (final r in jsonListOf(sec["breakdown"]))
            "${strOf(r, ["name", "variety", "label"], "—")}: "
                "${fmtNum(numOf(r, ["maund", "totalMaund"]))} ${s.t("maund")} • "
                "${fmtNum(numOf(r, ["bags", "totalBags"]))} ${s.t("bagsPlural")}",
        ];
    Widget stockHalf(IconData icon, String line, Color fg, Color bg,
            [String? image]) =>
        
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: fg, width: 1.5),
          ),
          child: Row(children: [
            if (image != null)
              ClipOval(
                  child: Image.asset(image,
                      width: 36, height: 36, fit: BoxFit.cover))
            else
              Icon(icon, color: fg, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      color: fg)),
            ),
          ]),
        );
    final pages = <Widget>[
      Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: widget.onOpenStock,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Icon(Icons.inventory_2_outlined,
                        color: AppColors.green, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(s.t("totalStock"),
                            style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800))),
                    const Icon(Icons.swipe_outlined,
                        color: AppColors.muted, size: 18),
                  ]),
                  const SizedBox(height: 8),
                  stockHalf(Icons.grass,
                      totalLine(s.t("paddyStock"), widget.paddy),
                      AppColors.paddy, AppColors.paddyBg, "assets/paddy.png"),
                  const SizedBox(height: 8),
                  stockHalf(Icons.rice_bowl,
                      totalLine(s.t("riceStock"), widget.rice),
                      AppColors.rice, AppColors.riceBg, "assets/rice.png"),
                ]),
          ),
        ),
      ),
      _pageCard("ورائٹی وار اسٹاک", Icons.grass_outlined, [
        ...breakdownLines(widget.paddy),
        ...breakdownLines(widget.rice),
        if (breakdownLines(widget.paddy).isEmpty &&
            breakdownLines(widget.rice).isEmpty)
          s.t("stockBoard"),
      ]),
      _pageCard("گیٹ وار اسٹاک", Icons.door_front_door_outlined,
          [s.t("stockBoard"), "گیٹ نمبر، پارٹی، ورائٹی، باقی — دبائیں"]),
      _pageCard("اسٹاک کہاں پڑا ہے", Icons.warehouse_outlined,
          ["ہودی پر / شیڈ کے نیچے — چھٹہ نمبر کے ساتھ", s.t("stockBoard")]),
    ];
    return Column(children: [
      SizedBox(
        height: 188,
        child: PageView.builder(
          itemCount: pages.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: pages[i]),
        ),
      ),
      const SizedBox(height: 6),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < pages.length; i++)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: _page == i ? 18 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: _page == i ? AppColors.green : AppColors.line,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
        ],
      ),
    ]);
  }
}
