import "dart:async";
import "dart:convert";

import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:shared_preferences/shared_preferences.dart";

import "../api.dart";
import "../i18n.dart";
import "../biometric.dart";
import "../models.dart";
import "../share_app.dart";
import "../theme.dart";
import "../widgets.dart";
import "account_switcher.dart";
import "accounts.dart";
import "app_update.dart";
import "admin_config.dart";
import "admin_users.dart";
import "lab.dart";
import "packing.dart";
import "leave.dart";
import "qabli_wapsi.dart";
import "ai.dart";
import "calculator.dart";
import "contacts.dart";
import "daily_record.dart";
import "daily_report.dart";
import "demo_common.dart";
import "gate.dart";
import "gallery.dart";
import "greeting.dart";
import "kitchen.dart";
import "labour_khata.dart";
import "maintenance.dart";
import "messages.dart";
import "notifications.dart";
import "staff.dart";
import "owner_dashboard.dart";
import "khata.dart";
import "reports.dart";
import "search.dart";
import "stock.dart";
import "store.dart";
import "work.dart";

class _Tab {
  const _Tab(this.id, this.labelKey, this.icon, this.page,
      {this.visible = true});
  final String id;
  final String labelKey;
  final IconData icon;
  final Widget page;
  final bool visible;
}

/// App shell: gradient header + horizontal pill nav (active deep green),
/// permission-gated tabs, notifications badge, dashboard with
/// today/previous/total counts only (no money on the dashboard).
class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key, required this.onLogout});
  final VoidCallback onLogout;
  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen>
    with WidgetsBindingObserver {
  String _current = "dashboard";
  // fix85: page history so every page has a working واپس (back).
  final List<String> _history = [];
  final List<String> _forward = [];
  int _refreshTick = 0; // F5: rebuild current page (fresh data)

  void _go(String id) {
    if (id == _current) return;
    setState(() {
      _history.add(_current);
      if (_history.length > 50) _history.removeAt(0);
      _forward.clear();
      _current = id;
    });
    if (id == "notifications") _loadUnread();
  }

  void _back() {
    setState(() {
      _forward.add(_current);
      _current = _history.isNotEmpty ? _history.removeLast() : "dashboard";
    });
  }

  void _forwardGo() {
    if (_forward.isEmpty) return;
    setState(() {
      _history.add(_current);
      _current = _forward.removeLast();
    });
  }

  bool get _canBack => _history.isNotEmpty || _current != "dashboard";

  /// fix85: paddy = golden-brown + baali, rice = light white-green
  /// + grain, everywhere (pills, sidebar, all-khatas).
  (Color, Color)? _tabColours(String id) => switch (id) {
        "paddy" || "paddyStock" => (AppColors.paddy, AppColors.paddyBg),
        "rice" => (AppColors.rice, AppColors.riceBg),
        _ => null,
      };

  void _resetTo(String id) {
    setState(() {
      _history.clear();
      _forward.clear();
      _current = id;
    });
  }
  int _unread = 0;
  List<Json> _rates = const [];
  Timer? _syncTimer;
  Timer? _updateTimer;
  bool _backupDue = false;
  bool _aiVisible = false; // server decides (hidden/blocked -> no menu)
  // fix59: nav pill order, finger-slide reorder, saved on this phone.
  List<String> _tabOrder = const [];
  String? _hoverTab;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadUnread();
    _loadRates();
    _loadAiVisible();
    _loadTabOrder();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final u = AppScope.of(context).user;
      if (u != null) checkAppUpdateOnOpen(context, u);
    });
    // Mubarakbad greeting from admin (Eid/Jumma/...) — once per greeting.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final u = Api.instance.user;
      if (mounted && u != null) checkGreeting(context, u);
    });
    _checkBackupDue();
    // Offline queue: try now, then every minute while the app is open.
    Api.instance.syncQueue();
    _syncTimer = Timer.periodic(
        const Duration(minutes: 1), (_) => Api.instance.syncQueue());
    // fix85: auto-update check while the app stays open (every 4h);
    // a newer build on the server shows one OK button, nothing typed.
    _updateTimer = Timer.periodic(const Duration(hours: 4), (_) {
      final u = AppScope.of(context).user;
      if (mounted && u != null) checkAppUpdateOnOpen(context, u);
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    _updateTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      Api.instance.syncQueue();
      final u = AppScope.of(context).user;
      if (u != null) checkAppUpdateOnOpen(context, u);
    }
  }

  /// Weekly backup reminder (admin only): due when no backup in 7+ days.
  Future<void> _checkBackupDue() async {
    final p = await SharedPreferences.getInstance();
    final last = DateTime.tryParse(p.getString("last_backup_at") ?? "");
    if (!mounted) return;
    setState(() => _backupDue =
        last == null || DateTime.now().difference(last).inDays >= 7);
  }

  Future<void> _exportBackupNow() async {
    final s = AppScope.of(context).s;
    try {
      final backup = await Api.instance.backup();
      await shareTextFile("al-ittefaq-backup-${todayIso()}.json",
          const JsonEncoder.withIndent("  ").convert(backup));
      final p = await SharedPreferences.getInstance();
      await p.setString(
          "last_backup_at", DateTime.now().toIso8601String());
      if (mounted) {
        setState(() => _backupDue = false);
        showSnack(context, s.t("backupDone"));
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  /// AI menu visibility from server; old server -> keep AI visible.
  Future<void> _loadAiVisible() async {
    try {
      final st = await Api.instance.aiState();
      if (mounted) setState(() => _aiVisible = st["visible"] == true);
    } catch (_) {
      if (mounted) setState(() => _aiVisible = true);
    }
  }

  Future<void> _loadTabOrder() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString("tabOrder") ?? "";
    if (mounted && raw.isNotEmpty) {
      setState(() => _tabOrder = raw.split(","));
    }
  }

  Future<void> _dropTab(List<_Tab> tabs, String dragged, String target) async {
    final ids = [for (final t in tabs) t.id];
    final from = ids.indexOf(dragged), to = ids.indexOf(target);
    if (from < 0 || to < 0 || from == to) return;
    ids.removeAt(from);
    ids.insert(to, dragged);
    setState(() {
      _tabOrder = ids;
      _hoverTab = null;
    });
    final p = await SharedPreferences.getInstance();
    await p.setString("tabOrder", ids.join(","));
  }

  /// Rates ticker data (server-side; hidden when empty/unreachable).
  Future<void> _loadRates() async {
    try {
      final rates = await Api.instance.rates();
      if (mounted) setState(() => _rates = rates);
    } catch (_) {
      // Ticker is best-effort; screens surface real connection errors.
    }
  }

  Future<void> _loadUnread() async {
    try {
      final items = await Api.instance.notifications();
      if (mounted) {
        setState(() => _unread = items.where((n) => n["read"] != true).length);
      }
    } catch (_) {
      // Badge is best-effort; the notifications screen shows real errors.
    }
  }

  /// Only modules the user may view appear; the dashboard opens for
  /// dashboard / work / reports viewers. Notifications are for everyone.
  List<_Tab> _tabs(AppUser user) {
    bool v(String module) => user.can(module);
    // fix61: khata tabs ONLY as Shan listed. Dashboard, notifications
    // and admin panel are functions, not khatas.
    final tabs = <_Tab>[
      _Tab("dashboard", "dashboard", Icons.dashboard_outlined,
          OwnerDashboard(
              onOpenTab: _go,
              onSearch: _openSearch),
          visible: v("dashboard") || v("work") || v("reports")),
      _Tab("paddy", "paddy", Icons.grass, const GateScreen(preset: "arrival"),
          visible: v("gate") || v("stock")),
      // Shan 2026-12-18: paddy aamad untouched, then SEPARATE paddy
      // stock (no rice inside), then separate rice stock.
      _Tab("paddyStock", "paddyStock", Icons.grass,
          const StockScreen(mode: "paddy"),
          visible: v("stock")),
      _Tab("rice", "riceStock", Icons.rice_bowl_outlined,
          const StockScreen(mode: "rice"),
          visible: v("stock")),
      _Tab("kachra", "kachra", Icons.delete_sweep_outlined,
          const KhataScreen(type: "kachra"),
          visible: v("kachra") || v("accounts")),
      _Tab("misc", "misc", Icons.receipt_long_outlined,
          const KhataScreen(type: "misc"),
          visible: v("misc") || v("accounts")),
      _Tab("kitchen", "kitchen", Icons.restaurant_outlined,
          const KhataScreen(type: "kitchen"),
          visible: v("kitchen") || v("accounts")),
      _Tab("labourKhata", "labourKhata", Icons.engineering_outlined,
          const LabourKhataScreen(),
          visible: v("labour") || v("contractors") || v("bori") || v("dailymazdoori")),
      _Tab("accounts", "accounts", Icons.account_balance_wallet_outlined,
          const AccountsOverviewScreen(),
          visible: v("accounts") || user.role == "storekeeper" || user.isAdmin),
      _Tab("guard", "guard", Icons.shield_outlined, const StaffScreen(),
          visible: v("attendance") || v("gate")),
      _Tab("gallery", "gallery", Icons.photo_library_outlined,
          const GalleryScreen(),
          visible: v("gallery")),
      _Tab("contacts", "contacts", Icons.contacts_outlined,
          const ContactsScreen(),
          visible: v("contacts")),
      _Tab("store", "factoryGoodsStock", Icons.storefront_outlined,
          const StoreScreen(),
          visible: v("store")),
      _Tab("qabliWapsi", "qabliWapsi", Icons.assignment_return_outlined,
          const QabliWapsiScreen(), visible: v("repair") || v("udhaar")),
      _Tab("bardanaArrival", "bardanaArrival", Icons.inventory_2_outlined,
          const KhataScreen(type: "bardanaArrival"),
          visible: v("bardanaArrival") || v("accounts")),
      _Tab("petrol", "petrolKhata", Icons.local_gas_station_outlined,
          const KhataScreen(type: "petrol"),
          visible: v("petrol") || v("accounts")),
      _Tab("lab", "labReport", Icons.science_outlined, const LabScreen(),
          visible: v("lab")),
      _Tab("dailyReport", "dailyReport", Icons.summarize_outlined,
          const DailyReportScreen(),
          visible: v("reports")),
      _Tab("calculator", "calculator", Icons.calculate_outlined,
          const CalculatorScreen()),
      _Tab(
          "notifications",
          "notifications",
          Icons.notifications_outlined,
          NotificationsScreen(onRead: _loadUnread)),
      _Tab("admin", "adminPanel", Icons.admin_panel_settings_outlined,
          const AdminUsersScreen(),
          visible: user.isAdmin || v("admin")),
    ];
    return tabs.where((t) => t.visible).toList();
  }

  /// Global search from header icon or dashboard search bar.
  void _openSearch() {
    final user = AppScope.of(context).user;
    if (user == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          availableTabs: {for (final t in _tabs(user)) t.id},
          onOpenTab: _go,
        ),
      ),
    );
  }

  PopupMenuItem<String> _menuItem(String value, IconData icon, String label) {
    return PopupMenuItem<String>(
      value: value,
      child: Row(children: [
        Icon(icon, size: 19, color: AppColors.green),
        const SizedBox(width: 10),
        Text(label, style: const TextStyle(fontSize: 14)),
      ]),
    );
  }

  Future<void> _onMenu(BuildContext context, String value, AppUser user) async {
    final s = AppScope.of(context).s;
    switch (value) {
      case "home":
        _resetTo("dashboard");
      case "ai":
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(s.t("aiSection"))),
            body: const AiScreen(),
          ),
        ));
      case "calculator":
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(s.t("calculator"))),
            body: const CalculatorScreen(),
          ),
        ));
      case "addUser":
        _go("admin");
      case "adminConfig":
        await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(s.t("adminConfig"))),
            body: const AdminConfigScreen(),
          ),
        ));
        _loadRates();
      case "settings":
        await _showSettings(context, user);
      case "appUpdate":
        await showAppUpdate(context, user);
      case "greeting":
        await showGreetingAdmin(context, user);
      case "info":
        await _showInfo(context);
      case "todayLogins":
        await _showTodayLogins(context);
      case "editRates":
        await _showEditRates(context);
      case "share":
        await _showShareApp(context);
      case "switchAccount":
        final switched = await showAccountSwitcher(context);
        if (switched != null && context.mounted) {
          AppScope.of(context).setUser(switched);
          _resetTo("dashboard");
          _loadUnread();
          _loadRates();
          _loadAiVisible();
        }
      case "logout":
        final tookOver = await Api.instance.logout();
        if (context.mounted) {
          if (tookOver) {
            AppScope.of(context).setUser(Api.instance.user);
            _resetTo("dashboard");
            _loadUnread();
            _loadRates();
            _loadAiVisible();
          } else {
            AppScope.of(context).setUser(null);
            widget.onLogout();
          }
        }
    }
  }

  /// fix66 Share App: two clear options — (1) send the whole
  /// installed APK file (size in MB shown), (2) send the latest
  /// app Drive link held on the server (same link auto-update
  /// uses). Nothing to type.
  Future<void> _showShareApp(BuildContext context) async {
    final s = AppScope.of(context).s;
    final infoFuture = installedApkInfo();
    final latestFuture = () async {
      try {
        final r = await Api.instance.appVersion(currentVersionCode);
        final latest = (r["latest"] as Map?)?.cast<String, dynamic>() ?? {};
        var url = "${latest["apkUrl"] ?? ""}".trim();
        if (url.startsWith("/")) url = "${Api.instance.baseUrl}$url";
        return (url: url, version: "${latest["versionName"] ?? ""}");
      } catch (_) {
        return (url: "", version: "");
      }
    }();
    if (!context.mounted) return;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(s.t("shareApp"), style: const TextStyle(fontSize: 17)),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(s.t("shareAppChoose"),
                style: const TextStyle(fontSize: 14)),
            const SizedBox(height: 12),
            FutureBuilder<InstalledApkInfo?>(
              future: infoFuture,
              builder: (_, snap) {
                final info = snap.data;
                return ListTile(
                  leading: const Icon(Icons.android),
                  title: Text(s.t("shareApkFile")),
                  subtitle: Text(info == null
                      ? "$currentVersionName ($currentVersionCode)"
                      : "${s.t("installedApp")}: $currentVersionName"
                          " ($currentVersionCode) • ${s.t("apkSize")}:"
                          " ${info.sizeLabel}"),
                  onTap: () => Navigator.pop(dialogContext, "file"),
                );
              },
            ),
            FutureBuilder<({String url, String version})>(
              future: latestFuture,
              builder: (_, snap) {
                final latest = snap.data;
                final usable =
                    latest != null && isUsableLatestLink(latest.url);
                return ListTile(
                  leading: const Icon(Icons.link),
                  title: Text(s.t("shareLatestLink")),
                  subtitle: Text(usable
                      ? "v${latest.version}"
                      : s.t("latestLinkUnavailable")),
                  enabled: usable,
                  onTap: usable
                      ? () => Navigator.pop(dialogContext, "link")
                      : null,
                );
              },
            ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(s.t("close"))),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    // Anchor for the share sheet (required on iPad, harmless else).
    final box = context.findRenderObject() as RenderBox?;
    final origin =
        box == null ? null : box.localToGlobal(Offset.zero) & box.size;
    try {
      if (choice == "link") {
        final latest = await latestFuture;
        await shareLatestAppLink(s.t("shareAppText"), latest.url,
            versionName: latest.version, sharePositionOrigin: origin);
      } else {
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => AlertDialog(
            content: Row(children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 16),
              Expanded(child: Text(s.t("preparingApk"))),
            ]),
          ),
        );
        try {
          await shareAppApk(s.t("shareAppText"),
              versionName: currentVersionName,
              sharePositionOrigin: origin);
        } finally {
          if (context.mounted) Navigator.of(context).pop();
        }
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.t("shareFailed"))));
      }
    }
  }

  Future<void> _showSettings(BuildContext context, AppUser user) async {
    final state = AppScope.of(context);
    await showDialog<void>(
      context: context,
      builder: (context) => AnimatedBuilder(
        animation: state,
        builder: (context, _) {
          final s = state.s;
          return AlertDialog(
            title: Text(s.t("settings"), style: const TextStyle(fontSize: 17)),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.t("language"),
                  style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 6),
              const LangToggle(),
              const SizedBox(height: 8),
              Row(children: [
                Icon(
                    state.darkMode
                        ? Icons.dark_mode_outlined
                        : Icons.light_mode_outlined,
                    size: 19,
                    color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(s.t("darkMode"),
                        style: const TextStyle(fontSize: 14))),
                Switch(
                  value: state.darkMode,
                  onChanged: (v) => state.setDarkMode(v),
                ),
              ]),
              const SizedBox(height: 6),
              // fix85: quick green / white / dark theme (remembered).
              Wrap(spacing: 8, children: [
                for (final (v, lbl) in [
                  ("green", s.isUrdu ? "سبز" : "Green"),
                  ("white", s.isUrdu ? "سفید" : "White"),
                  ("dark", s.isUrdu ? "ڈارک" : "Dark"),
                ])
                  ChoiceChip(
                    label: Text(lbl),
                    selected: state.themeChoice == v,
                    onSelected: (_) => state.setThemeChoice(v),
                  ),
              ]),
              const SizedBox(height: 10),
              // fix85: elements — style + paddy/rice/stock element.
              Text(s.isUrdu ? "عناصر کا انداز" : "Element style",
                  style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                for (final (v, lbl) in [
                  ("classic", s.isUrdu ? "کلاسک" : "Classic"),
                  ("colour", s.isUrdu ? "رنگین" : "Colourful"),
                  ("simple", s.isUrdu ? "سادہ" : "Simple"),
                ])
                  ChoiceChip(
                    label: Text(lbl),
                    selected: state.elementStyle == v,
                    onSelected: (_) => state.setElementStyle(v),
                  ),
              ]),
              for (final (kind, label, icons, current) in [
                ("paddy", s.isUrdu ? "دھان کا عنصر" : "Paddy element",
                    paddyElements, state.paddyElement),
                ("rice", s.isUrdu ? "چاول کا عنصر" : "Rice element",
                    riceElements, state.riceElement),
                ("stock", s.isUrdu ? "اسٹاک کا عنصر" : "Stock element",
                    stockElements, state.stockElement),
              ]) ...[
                const SizedBox(height: 10),
                Text(label,
                    style: TextStyle(
                        fontSize: 13,
                        color:
                            Theme.of(context).colorScheme.onSurfaceVariant)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (var i = 0; i < icons.length; i++)
                    InkWell(
                      onTap: () => state.setElement(kind, i),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: current == i
                              ? (kind == "paddy"
                                  ? AppColors.paddyBg
                                  : kind == "rice"
                                      ? AppColors.riceBg
                                      : AppColors.mint)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: current == i
                                  ? (kind == "paddy"
                                      ? AppColors.paddy
                                      : kind == "rice"
                                          ? AppColors.rice
                                          : state.themeOption.seed)
                                  : AppColors.line,
                              width: current == i ? 2 : 1),
                        ),
                        child: Icon(icons[i],
                            size: 22,
                            color: kind == "paddy"
                                ? AppColors.paddy
                                : kind == "rice"
                                    ? AppColors.rice
                                    : state.themeOption.seed),
                      ),
                    ),
                ]),
              ],
              if (state.themeLocked && !user.isAdmin) ...[
                const SizedBox(height: 8),
                Text(
                    s.isUrdu
                        ? "تھیم ایڈمن نے مقرر کی ہے"
                        : "Theme set by admin",
                    style: const TextStyle(
                        fontSize: 12.5, color: AppColors.muted)),
              ],
              const SizedBox(height: 6),
              // fix85: 15 themes picker
              Text(s.isUrdu ? "تھیم" : "Theme", style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0; i < appThemes.length; i++)
                  InkWell(onTap: () => state.setTheme(i), borderRadius: BorderRadius.circular(999),
                    child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(color: appThemes[i].seed, borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: state.themeIndex == i ? appThemes[i].accent : Colors.transparent, width: 2.5)),
                      child: Text(s.isUrdu ? appThemes[i].nameUr : appThemes[i].nameEn,
                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)))),
              ]),
              const SizedBox(height: 8),
          Text("${s.t("currentUser")}: ${user.name} (${user.username})",
              style: const TextStyle(fontSize: 14)),
          const SizedBox(height: 4),
          Text("${s.t("roleLabel")}: ${s.role(user.role)}",
              style: const TextStyle(fontSize: 14)),
          const SizedBox(height: 10),
              _FingerprintSetting(user: user),
              if (user.isAdmin) _BackupSetting(onExport: _exportBackupNow),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () => showAppUpdate(context, user),
                icon: const Icon(Icons.system_update_alt, size: 19),
                label: Text(
                    "${s.t("appUpdate")} — $currentVersionName ($currentVersionCode)"),
              ),
            ]))),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(s.t("close"))),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showInfo(BuildContext context) async {
    final s = AppScope.of(context).s;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Al Ittefaq Rice Mill",
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        content: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.t("factoryDescription"),
              style: const TextStyle(fontSize: 14, height: 1.5)),
          const SizedBox(height: 12),
          Text("${s.t("appVersion")}: $currentVersionName ($currentVersionCode)",
              style: const TextStyle(fontSize: 13, color: AppColors.muted)),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.t("close"))),
        ],
      ),
    );
  }

  Future<void> _showTodayLogins(BuildContext context) async {
    final s = AppScope.of(context).s;
    final now = DateTime.now();
    final today =
        "${now.year.toString().padLeft(4, "0")}-${now.month.toString().padLeft(2, "0")}-${now.day.toString().padLeft(2, "0")}";
    List<Json> rows;
    try {
      rows = await Api.instance
          .auditLog(action: "login", from: today, to: today);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.t("couldNotLoad"))));
      }
      return;
    }
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.t("todayLogins"), style: const TextStyle(fontSize: 17)),
        content: SizedBox(
          width: double.maxFinite,
          child: rows.isEmpty
              ? Text(s.t("noLoginsToday"),
                  style: const TextStyle(fontSize: 14))
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final created = "${rows[i]["created"] ?? ""}";
                    final time = created.length >= 16
                        ? created.substring(11, 16)
                        : created;
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.person_outline,
                          size: 19, color: AppColors.green),
                      title: Text("${rows[i]["actor"] ?? ""}",
                          style: const TextStyle(fontSize: 14)),
                      trailing: Text(time,
                          style: const TextStyle(
                              fontSize: 13, color: AppColors.muted)),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.t("close"))),
        ],
      ),
    );
  }

  /// Main admin edits today's rates (name + rupees per maund); saving
  /// updates the server, so the ticker changes everywhere with no rebuild.
  Future<void> _showEditRates(BuildContext context) async {
    final s = AppScope.of(context).s;
    List<Json> current = _rates;
    try {
      current = await Api.instance.rates();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.t("couldNotLoad"))));
      }
      return;
    }
    if (!context.mounted) return;
    final rows = <({TextEditingController name, TextEditingController rate, String nameEn})>[
      for (final r in current)
        (
          name: TextEditingController(text: "${r["name"] ?? ""}"),
          rate: TextEditingController(
              text: "${(r["rate"] as num?)?.toInt() ?? r["rate"] ?? ""}"),
          nameEn: "${r["nameEn"] ?? ""}",
        ),
    ];
    final kinds = <String>[
      for (final r in current)
        _rateKinds.contains("${r["kind"]}") ? "${r["kind"]}" : "paddy",
    ];
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: Text("${s.t("editRates")} (${s.t("perMaund")})",
              style: const TextStyle(fontSize: 17)),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (var i = 0; i < rows.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: rows[i].name,
                          style: const TextStyle(fontSize: 14),
                          decoration: InputDecoration(
                              labelText: s.t("variety"), isDense: true),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: rows[i].rate,
                          keyboardType: TextInputType.number,
                          style: const TextStyle(fontSize: 14),
                          decoration: InputDecoration(
                              labelText: s.t("rupees"), isDense: true),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 20),
                        color: AppColors.red,
                        tooltip: s.t("delete"),
                        onPressed: () => setLocal(() {
                          rows[i].name.dispose();
                          rows[i].rate.dispose();
                          rows.removeAt(i);
                          kinds.removeAt(i);
                        }),
                      ),
                          ]),
                          const SizedBox(height: 4),
                          Wrap(spacing: 6, runSpacing: 4, children: [
                            for (final k in _rateKinds)
                              ChoiceChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(s.t(_rateKindLabelKey(k)),
                                    style: const TextStyle(fontSize: 12)),
                                avatar: _rateKindIcons[k] == null
                                    ? null
                                    : Icon(_rateKindIcons[k], size: 15),
                                selected: kinds[i] == k,
                                onSelected: (_) =>
                                    setLocal(() => kinds[i] = k),
                              ),
                          ]),
                        ]),
                  ),
                TextButton.icon(
                  onPressed: () => setLocal(() {
                    rows.add((
                      name: TextEditingController(),
                      rate: TextEditingController(),
                      nameEn: "",
                    ));
                    kinds.add("none");
                  }),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(s.t("addVariety"),
                      style: const TextStyle(fontSize: 14)),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(
                onPressed: saving ? null : () => Navigator.pop(context),
                child: Text(s.t("cancel"))),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final out = <Json>[];
                      for (var i = 0; i < rows.length; i++) {
                        final r = rows[i];
                        final name = r.name.text.trim();
                        final rate = num.tryParse(r.rate.text.trim());
                        if (name.isEmpty && r.rate.text.trim().isEmpty) {
                          continue;
                        }
                        if (name.isEmpty || rate == null || rate < 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(s.t("couldNotLoad"))));
                          return;
                        }
                        out.add({
                          "name": name,
                          "nameEn": r.nameEn,
                          "rate": rate,
                          "kind": kinds[i],
                        });
                      }
                      setLocal(() => saving = true);
                      try {
                        final saved = await Api.instance.updateRates(out);
                        if (mounted) setState(() => _rates = saved);
                        if (context.mounted) {
                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(s.t("ratesSaved"))));
                        }
                      } catch (e) {
                        if (context.mounted) {
                          setLocal(() => saving = false);
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text("$e")));
                        }
                      }
                    },
              child: Text(s.t("save")),
            ),
          ],
        ),
      ),
    );
    for (final r in rows) {
      r.name.dispose();
      r.rate.dispose();
    }
  }

  // fix75: one centre mic only. Tap = voice starts at once in a
  // half sheet over the current page; drag down / tap outside to
  // keep working on the page behind it.
  OverlayEntry? _micOverlay;
  // fix83: TAP mic = talk on SAME page (small floating panel, page
  // behind stays usable, stays while changing tabs). LONG PRESS =
  // full AI page.
  void _openAi() {
    if (_micOverlay != null) { _micOverlay!.remove(); _micOverlay = null; return; }
    _micOverlay = OverlayEntry(builder: (_) => Positioned(
      left: 10, right: 10, bottom: 86, height: 320,
      child: Material(elevation: 12, borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          const Positioned.fill(child: AiScreen(autoVoice: true)),
          Positioned(top: 2, left: 2, child: IconButton(
            icon: const Icon(Icons.close), tooltip: "بند کریں",
            onPressed: () { _micOverlay?.remove(); _micOverlay = null; })),
        ]))));
    Overlay.of(context).insert(_micOverlay!);
  }
  void _openAiPage() => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const AiScreen(autoVoice: true)));

  // fix75: four-dot grid opens ALL khatas menu (was: go home, so on
  // dashboard it looked dead). Tap a khata to open it.
  void _allKhatasSheet(List<_Tab> tabs, String currentId) {
    final s = AppScope.of(context).s;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(s.isUrdu ? "تمام کھاتے" : "All Khatas",
                style: const TextStyle(
                    fontSize: 19, fontWeight: FontWeight.w900)),
            const SizedBox(height: 12),
            Flexible(
              child: GridView.builder(
                shrinkWrap: true,
                itemCount: tabs.length,
                gridDelegate:
                    SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount:
                            MediaQuery.of(context).size.width > 900 ? 6 : 3,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.05),
                itemBuilder: (_, i) {
                  final tab = tabs[i];
                  final active = tab.id == currentId;
                  final tc = _tabColours(tab.id);
                  return InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _go(tab.id);
                    },
                    child: Container(
                      decoration: BoxDecoration(
                        color: active
                            ? (tc?.$1 ?? AppColors.green)
                            : (tc?.$2 ?? const Color(0xFFEAF4EE)),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: active
                                ? AppColors.gold
                                : (tc?.$1 ?? AppColors.line),
                            width: active || tc != null ? 2 : 1),
                      ),
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(AppScope.of(context).elementFor(tab.id, tab.icon),
                                size: 28,
                                color: active
                                    ? Colors.white
                                    : (tc?.$1 ?? AppColors.green)),
                            const SizedBox(height: 6),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 4),
                              child: Text(s.t(tab.labelKey),
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: active
                                          ? Colors.white
                                          : AppColors.ink)),
                            ),
                          ]),
                    ),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }

  /// fix85: Windows side menu — every khata one click away, mouse
  /// friendly, active khata highlighted. Urdu: menu on the right
  /// (start side); English: on the left.
  Widget _sidebar(List<_Tab> tabs, _Tab current, Strings s, AppUser user) {
    return Container(
      width: 248,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: BorderDirectional(
          end: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: Row(children: [
            Icon(Icons.menu_book_outlined,
                size: 20, color: AppColors.green),
            const SizedBox(width: 8),
            Text(s.isUrdu ? "تمام کھاتے" : "All Khatas",
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w900)),
          ]),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            itemCount: tabs.length,
            itemBuilder: (context, i) {
              final tab = tabs[i];
              final active = tab.id == current.id;
              final tc = _tabColours(tab.id);
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Material(
                  color: active
                      ? (tc?.$1 ?? AppColors.green)
                      : (tc?.$2 ?? Colors.transparent),
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    hoverColor: AppColors.mint,
                    onTap: () => _go(tab.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 11),
                      child: Row(children: [
                        Icon(AppScope.of(context).elementFor(tab.id, tab.icon),
                            size: 21,
                            color: active
                                ? Colors.white
                                : (tc?.$1 ?? AppColors.green)),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(s.t(tab.labelKey),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: active
                                      ? Colors.white
                                      : (tc?.$1 ??
                                          Theme.of(context)
                                              .colorScheme
                                              .onSurface))),
                        ),
                        if (tab.id == "notifications" && _unread > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 1),
                            decoration: BoxDecoration(
                              color: AppColors.red,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text("$_unread",
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800)),
                          ),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Text("$currentVersionName ($currentVersionCode)",
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
      ]),
    );
  }

  /// fix85: shortcut list inside the app (Ctrl+/ or toolbar ⌨).
  /// Only shortcuts that really work are listed.
  void _showShortcuts() {
    final s = AppScope.of(context).s;
    final rows = <(String, String)>[
      ("Tab / Shift+Tab", s.isUrdu ? "اگلے / پچھلے خانے پر جائیں" : "Next / previous field"),
      ("Enter", s.isUrdu ? "لاگ ان اور تلاش میں OK" : "OK in login and search"),
      ("Esc", s.isUrdu ? "واپس پچھلے صفحے پر" : "Back to previous page"),
      ("Alt + ←", s.isUrdu ? "پیچھے (Back)" : "Back"),
      ("Alt + →", s.isUrdu ? "آگے (Forward)" : "Forward"),
      ("Ctrl + N", s.isUrdu ? "نیا اندراج" : "New entry"),
      ("Ctrl + F", s.isUrdu ? "تلاش" : "Search"),
      ("Ctrl + P", s.isUrdu ? "روزانہ رپورٹ / پرنٹ والا صفحہ" : "Daily report / print page"),
      ("F5", s.isUrdu ? "صفحہ تازہ کریں (Refresh)" : "Refresh page"),
      ("Ctrl + Tab", s.isUrdu ? "اگلا کھاتہ" : "Next khata"),
      ("Ctrl + Shift + Tab", s.isUrdu ? "پچھلا کھاتہ" : "Previous khata"),
      ("Alt + Home", s.isUrdu ? "ڈیش بورڈ (ہوم)" : "Dashboard (home)"),
      ("Ctrl + S / F9 / F10", s.isUrdu ? "محفوظ کریں (Save)" : "Save"),
      ("Ctrl + O", s.isUrdu ? "کھاتہ کھولیں (تمام کھاتے)" : "Open khata (all khatas)"),
      ("Ctrl + Q", s.isUrdu ? "لاگ آؤٹ (پہلے پوچھے گا)" : "Log out (asks first)"),
      ("Ctrl + 1 … 9", s.isUrdu ? "سائیڈ مینو کا کھاتہ نمبر سے کھولیں" : "Open sidebar khata by number"),
      ("F1", s.isUrdu ? "مدد — یہ شارٹ کٹ فہرست" : "Help — this list"),
      ("F2", s.isUrdu ? "ریٹ تبدیل کریں (صرف ایڈمن)" : "Edit rates (admin only)"),
      ("Home / End", s.isUrdu ? "فہرست کے شروع / آخر پر" : "List start / end"),
      ("PageUp / PageDown", s.isUrdu ? "فہرست اوپر / نیچے" : "Scroll list up / down"),
      ("Ctrl + A / C / V / X", s.isUrdu ? "لکھائی میں: سب منتخب / نقل / چسپاں / کاٹیں" : "Text: select all / copy / paste / cut"),
      ("Ctrl + Z / Y", s.isUrdu ? "لکھائی میں واپس / دوبارہ (Undo/Redo)" : "Text undo / redo"),
      ("Delete", s.isUrdu ? "لکھائی میں حرف مٹائیں" : "Delete text character"),
      ("Ctrl + /", s.isUrdu ? "یہ شارٹ کٹ فہرست" : "This shortcut list"),
    ];
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s.isUrdu ? "کی بورڈ شارٹ کٹ" : "Keyboard Shortcuts"),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    SizedBox(
                      width: 170,
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(r.$1,
                            style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                color: AppColors.green)),
                      ),
                    ),
                    Expanded(child: Text(r.$2)),
                  ]),
                ),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(s.t("close"))),
        ],
      ),
    );
  }

  /// fix85: Ctrl+S / F9 / F10 — press the visible محفوظ کریں (Save)
  /// button of the open form/dialog, like accounting software.
  /// Searches the whole widget tree; the topmost (last found, e.g.
  /// a dialog above the page) enabled Save button wins.
  void _pressSave() {
    VoidCallback? found;
    void visit(Element e) {
      final w = e.widget;
      VoidCallback? cb;
      Widget? child;
      if (w is FilledButton) { cb = w.onPressed; child = w.child; }
      if (w is ElevatedButton) { cb = w.onPressed; child = w.child; }
      if (cb != null && child != null) {
        var isSave = false;
        void scan(Widget? x) {
          if (x is Text) {
            final t = (x.data ?? "").trim();
            if (t == "محفوظ کریں" || t == "Save") isSave = true;
          }
          if (x is Row) x.children.forEach(scan);
          if (x is Column) x.children.forEach(scan);
        }
        scan(child);
        if (isSave) found = cb;
      }
      e.visitChildren(visit);
    }
    WidgetsBinding.instance.rootElement?.visitChildren(visit);
    if (found != null) {
      found!();
    } else if (mounted) {
      final s = AppScope.of(context).s;
      showSnack(context, s.isUrdu
          ? "اس صفحے پر محفوظ کریں والا بٹن نہیں ہے"
          : "No Save button on this page");
    }
  }

  /// fix85: Home/End/PageUp/PageDown scroll the open list.
  void _scrollPage(double fraction, {bool toEnd = false, bool toStart = false}) {
    ScrollableState? target;
    void visit(Element e) {
      if (target == null && e is StatefulElement &&
          e.state is ScrollableState) {
        target = e.state as ScrollableState;
      }
      e.visitChildren(visit);
    }
    context.visitChildElements(visit);
    final pos = target?.position;
    if (pos == null || !pos.hasContentDimensions) return;
    final dest = toStart
        ? pos.minScrollExtent
        : toEnd
            ? pos.maxScrollExtent
            : (pos.pixels + pos.viewportDimension * fraction)
                .clamp(pos.minScrollExtent, pos.maxScrollExtent);
    pos.animateTo(dest,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut);
  }

  /// fix85: Ctrl+Q — logout, but always ask first.
  Future<void> _confirmLogout(AppUser user) async {
    final s = AppScope.of(context).s;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(s.isUrdu
            ? "کیا آپ واقعی لاگ آؤٹ کرنا چاہتے ہیں؟"
            : "Do you really want to log out?"),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(s.t("cancel"))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(s.t("logout"))),
        ],
      ),
    );
    if (yes == true && mounted) _onMenu(context, "logout", user);
  }

  /// fix85: Windows toolbar under the header — Back/Forward in
  /// front, then the everyday tools, like desktop software.
  Widget _toolbar(List<_Tab> tabs, _Tab current, Strings s, AppUser user) {
    Widget tool(IconData icon, String label, VoidCallback? onTap,
        {String? tip}) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Tooltip(
          message: tip ?? label,
          child: TextButton.icon(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.green,
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            icon: Icon(icon, size: 20),
            label: Text(label,
                style: const TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w800)),
          ),
        ),
      );
    }

    final hasDaily = tabs.any((t) => t.id == "dailyReport");
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(
          bottom: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          tool(s.isUrdu ? Icons.arrow_forward : Icons.arrow_back,
              s.t("back"), _canBack ? _back : null,
              tip: "${s.t("back")} (Alt+←)"),
          tool(s.isUrdu ? Icons.arrow_back : Icons.arrow_forward,
              s.isUrdu ? "آگے" : "Forward",
              _forward.isEmpty ? null : _forwardGo,
              tip: "Forward (Alt+→)"),
          tool(Icons.home_outlined, s.t("home"),
              () => _resetTo("dashboard"),
              tip: "${s.t("home")} (Alt+Home)"),
          const SizedBox(
              height: 26, child: VerticalDivider(width: 14)),
          if (user.role != "owner")
            tool(Icons.add_circle_outline,
                s.t("newEntry").replaceAll("+ ", ""),
                () => _newEntrySheet(context, user, current.id),
                tip: "${s.t("newEntry")} (Ctrl+N)"),
          tool(Icons.search, s.t("globalSearch"), _openSearch,
              tip: "${s.t("globalSearch")} (Ctrl+F)"),
          tool(Icons.refresh, s.isUrdu ? "تازہ" : "Refresh",
              () => setState(() => _refreshTick++),
              tip: "Refresh (F5)"),
          if (hasDaily)
            tool(Icons.print_outlined, s.t("dailyReport"),
                () => _go("dailyReport"),
                tip: "${s.t("dailyReport")} (Ctrl+P)"),
          tool(Icons.calculate_outlined, s.t("calculator"),
              () => _onMenu(context, "calculator", user)),
          tool(Icons.notifications_outlined, s.t("notifications"),
              () => _go("notifications")),
          const SizedBox(
              height: 26, child: VerticalDivider(width: 14)),
          PopupMenuButton<String>(
            tooltip: s.isUrdu ? "تھیم" : "Theme",
            onSelected: (v) => AppScope.of(context).setThemeChoice(v),
            itemBuilder: (context) {
              final cur = AppScope.of(context).themeChoice;
              PopupMenuItem<String> item(
                      String v, IconData icon, String label) =>
                  PopupMenuItem<String>(
                    value: v,
                    child: Row(children: [
                      Icon(icon,
                          size: 19,
                          color: cur == v
                              ? AppColors.gold
                              : AppColors.green),
                      const SizedBox(width: 10),
                      Text(label,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: cur == v
                                  ? FontWeight.w900
                                  : FontWeight.w600)),
                      if (cur == v) ...[
                        const SizedBox(width: 8),
                        const Icon(Icons.check,
                            size: 17, color: AppColors.gold),
                      ],
                    ]),
                  );
              return [
                item("green", Icons.eco_outlined,
                    s.isUrdu ? "سبز تھیم" : "Green theme"),
                item("white", Icons.light_mode_outlined,
                    s.isUrdu ? "سفید تھیم" : "White theme"),
                item("dark", Icons.dark_mode_outlined,
                    s.isUrdu ? "ڈارک تھیم" : "Dark theme"),
              ];
            },
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.palette_outlined,
                    size: 20, color: AppColors.green),
                const SizedBox(width: 6),
                Text(s.isUrdu ? "تھیم" : "Theme",
                    style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.green)),
              ]),
            ),
          ),
          tool(Icons.keyboard_outlined,
              s.isUrdu ? "شارٹ کٹ" : "Shortcuts", _showShortcuts,
              tip: "Shortcuts (Ctrl+/)"),
          tool(Icons.settings_outlined, s.t("settings"),
              () => _onMenu(context, "settings", user)),
          tool(Icons.system_update_alt, s.t("appUpdate"),
              () => _onMenu(context, "appUpdate", user)),
          tool(Icons.share_outlined, s.t("shareApp"),
              () => _onMenu(context, "share", user)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user!;
    final tabs = _tabs(user)
      ..sort((a, b) {
        final ia = _tabOrder.indexOf(a.id), ib = _tabOrder.indexOf(b.id);
        if (ia >= 0 && ib >= 0) return ia.compareTo(ib);
        if (ia >= 0) return -1;
        if (ib >= 0) return 1;
        return 0;
      });
    final current =
        tabs.firstWhere((t) => t.id == _current, orElse: () => tabs.first);
    // fix85: Windows/wide = proper desktop software: side menu,
    // content uses the whole window. Mobile layout unchanged.
    final wide = MediaQuery.of(context).size.width > 900;
    void nextTab(int dir) {
      final i = tabs.indexWhere((t) => t.id == current.id);
      if (i < 0 || tabs.length < 2) return;
      _go(tabs[(i + dir) % tabs.length].id);
    }

    bool editing() {
      final ctx = FocusManager.instance.primaryFocus?.context;
      return ctx != null &&
          ctx.findAncestorWidgetOfExactType<EditableText>() != null;
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (!editing() && _canBack) _back();
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () {
          if (!editing()) _back();
        },
        const SingleActivator(LogicalKeyboardKey.arrowRight, alt: true): () {
          if (!editing()) _forwardGo();
        },
        const SingleActivator(LogicalKeyboardKey.home, alt: true): () =>
            _resetTo("dashboard"),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
          if (user.role != "owner") {
            _newEntrySheet(context, user, current.id);
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _openSearch,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openSearch,
        const SingleActivator(LogicalKeyboardKey.keyP, control: true): () {
          if (tabs.any((t) => t.id == "dailyReport")) _go("dailyReport");
        },
        const SingleActivator(LogicalKeyboardKey.f5): () =>
            setState(() => _refreshTick++),
        const SingleActivator(LogicalKeyboardKey.tab, control: true): () =>
            nextTab(1),
        const SingleActivator(LogicalKeyboardKey.tab,
            control: true, shift: true): () => nextTab(-1),
        const SingleActivator(LogicalKeyboardKey.slash, control: true):
            _showShortcuts,
        const SingleActivator(LogicalKeyboardKey.f1): _showShortcuts,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true):
            _pressSave,
        const SingleActivator(LogicalKeyboardKey.f9): _pressSave,
        const SingleActivator(LogicalKeyboardKey.f10): _pressSave,
        const SingleActivator(LogicalKeyboardKey.keyO, control: true): () =>
            _allKhatasSheet(tabs, current.id),
        const SingleActivator(LogicalKeyboardKey.keyQ, control: true): () =>
            _confirmLogout(user),
        const SingleActivator(LogicalKeyboardKey.f2): () {
          if (user.isAdmin) _showEditRates(context);
        },
        const SingleActivator(LogicalKeyboardKey.home): () {
          if (!editing()) _scrollPage(0, toStart: true);
        },
        const SingleActivator(LogicalKeyboardKey.end): () {
          if (!editing()) _scrollPage(0, toEnd: true);
        },
        const SingleActivator(LogicalKeyboardKey.pageUp): () {
          if (!editing()) _scrollPage(-0.9);
        },
        const SingleActivator(LogicalKeyboardKey.pageDown): () {
          if (!editing()) _scrollPage(0.9);
        },
        for (var i = 0; i < 9; i++)
          SingleActivator(
              [
                LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2,
                LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4,
                LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit6,
                LogicalKeyboardKey.digit7, LogicalKeyboardKey.digit8,
                LogicalKeyboardKey.digit9,
              ][i],
              control: true): () {
            if (i < tabs.length) _go(tabs[i].id);
          },
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
      canPop: _current == "dashboard" && _history.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
      // fix75: no floating mic/camera (they overlapped the bottom
      // bar); the single centre mic + camera live in the bottom bar.
      body: Column(children: [
        AppHeader(
          onBack: current.id == "dashboard" ? null : _back,
          pageTitle: current.id == "dashboard" &&
                  const {"contractor", "labour", "bori"}.contains(user.role)
              ? s.t("myDashboard")
              : s.t(current.labelKey),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              tooltip: s.t("globalSearch"),
              icon: const Icon(Icons.search, color: Colors.white),
              onPressed: _openSearch,
            ),
            PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white),
            onSelected: (value) => _onMenu(context, value, user),
            itemBuilder: (context) => [
              _menuItem("home", Icons.home_outlined, s.t("home")),
              _menuItem(
                  "calculator", Icons.calculate_outlined, s.t("calculator")),
              if (_aiVisible)
                _menuItem("ai", Icons.auto_awesome_outlined, s.t("aiSection")),
              _menuItem("settings", Icons.settings_outlined, s.t("settings")),
              if (user.isAdmin || user.can("admin"))
                _menuItem("addUser", Icons.person_add_outlined,
                    s.t("addNewUser")),
              if (user.isAdmin)
                _menuItem("adminConfig", Icons.dashboard_customize_outlined,
                    s.t("adminConfig")),
              if (user.isAdmin)
                _menuItem("todayLogins", Icons.how_to_reg_outlined,
                    s.t("todayLogins")),
              if (user.isAdmin)
                _menuItem("editRates", Icons.trending_up_outlined,
                    s.t("editRates")),
              if (user.isAdmin)
                _menuItem("greeting", Icons.card_giftcard_outlined,
                    s.t("greeting")),
              _menuItem("info", Icons.info_outline, s.t("appFactoryInfo")),
              _menuItem("appUpdate", Icons.system_update_alt,
                  s.t("appUpdate")),
              _menuItem("share", Icons.share_outlined, s.t("shareApp")),
              _menuItem("switchAccount", Icons.switch_account_outlined,
                  s.t("switchAccount")),
              const PopupMenuDivider(),
              _menuItem("logout", Icons.logout, s.t("logout")),
            ],
            ),
          ]),
        ),
        // Rates ticker (چلتی پٹی): today's rates under the header, all tabs.
        if (_rates.isNotEmpty) _RatesTicker(rates: _rates),
        // Offline cache banner: saved-on-phone data is being shown.
        ValueListenableBuilder<bool>(
          valueListenable: Api.instance.servingCache,
          builder: (context, offline, _) => !offline
              ? const SizedBox.shrink()
              : Container(
                  width: double.infinity,
                  color: const Color(0xFFE8EEF5),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Row(children: [
                    const Icon(Icons.cloud_off_outlined,
                        size: 18, color: Color(0xFF37506B)),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(s.t("offlineCache"),
                            style: const TextStyle(
                                fontSize: 13, color: Color(0xFF37506B)))),
                  ]),
                ),
        ),
        // Offline pending banner + manual sync.
        ValueListenableBuilder<int>(
          valueListenable: Api.instance.pendingCount,
          builder: (context, pending, _) => pending == 0
              ? const SizedBox.shrink()
              : Container(
                  width: double.infinity,
                  color: const Color(0xFFFFF3D6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Row(children: [
                    const Icon(Icons.cloud_off_outlined,
                        size: 18, color: Color(0xFF8A6D00)),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text(
                            "${s.t("pendingEntries")}: $pending — ${s.t("pendingHint")}",
                            style: const TextStyle(
                                fontSize: 13, color: Color(0xFF8A6D00)))),
                    TextButton(
                      onPressed: () async {
                        final sent = await Api.instance.syncQueue();
                        if (context.mounted && sent > 0) {
                          showSnack(context, s.t("syncDone"));
                        }
                      },
                      child: Text(s.t("syncNow")),
                    ),
                  ]),
                ),
        ),
        // Weekly backup reminder (main admin only).
        if (user.isAdmin && _backupDue)
          Container(
            width: double.infinity,
            color: const Color(0xFFE3F2E8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Row(children: [
              const Icon(Icons.backup_outlined,
                  size: 18, color: AppColors.green),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(s.t("backupReminder"),
                      style: const TextStyle(
                          fontSize: 13, color: AppColors.deep))),
              TextButton(
                  onPressed: _exportBackupNow,
                  child: Text(s.t("backupNow"))),
            ]),
          ),
        if (wide) _toolbar(tabs, current, s, user),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (wide) _sidebar(tabs, current, s, user),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: wide ? 1600 : double.infinity),
                  child: Column(children: [
        // Horizontal pill navigation (mobile only; Windows uses sidebar).
        if (!wide)
        SizedBox(
          height: 58,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.fromLTRB(wide ? 24 : 16, 12, wide ? 24 : 16, 6),
            itemCount: tabs.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, i) {
              final tab = tabs[i];
              final active = tab.id == current.id;
              final tc = _tabColours(tab.id);
              final pill = InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => _go(tab.id),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  decoration: BoxDecoration(
                    color: active
                        ? (tc?.$1 ?? AppColors.green)
                        : (tc?.$2 ??
                            Theme.of(context).colorScheme.surface),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                        color: active
                            ? (tc?.$1 ?? AppColors.green)
                            : tc != null
                                ? tc.$1
                                : _hoverTab == tab.id
                                ? AppColors.gold
                                : Theme.of(context)
                                    .colorScheme
                                    .outlineVariant,
                        width: _hoverTab == tab.id ? 2.5 : 1),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(AppScope.of(context).elementFor(tab.id, tab.icon),
                        size: 19,
                        color: active
                            ? Colors.white
                            : (tc?.$1 ??
                                Theme.of(context).colorScheme.primary)),
                    const SizedBox(width: 7),
                    Text(s.t(tab.labelKey),
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: active
                                ? Colors.white
                                : (tc?.$1 ??
                                    Theme.of(context)
                                        .colorScheme
                                        .onSurface))),
                    if (tab.id == "notifications" && _unread > 0) ...[
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppColors.red,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text("$_unread",
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ]),
                ),
              );
              // fix59: long-press pill, slide with finger, golden
              // glow while moving, drop saves order on this phone.
              return DragTarget<String>(
                onWillAcceptWithDetails: (d) {
                  if (d.data != tab.id) setState(() => _hoverTab = tab.id);
                  return d.data != tab.id;
                },
                onLeave: (_) {
                  if (_hoverTab == tab.id) setState(() => _hoverTab = null);
                },
                onAcceptWithDetails: (d) => _dropTab(tabs, d.data, tab.id),
                builder: (_, __, ___) => LongPressDraggable<String>(
                  data: tab.id,
                  delay: const Duration(milliseconds: 220),
                  axis: Axis.horizontal,
                  onDragEnd: (_) => setState(() => _hoverTab = null),
                  feedback: Material(
                    color: Colors.transparent,
                    child: Transform.scale(
                        scale: 1.08, child: DragBlink(child: pill)),
                  ),
                  childWhenDragging: Opacity(opacity: 0.3, child: pill),
                  child: pill,
                ),
              );
            },
          ),
        ),
        Expanded(child: KeyedSubtree(key: ValueKey(_refreshTick), child: current.page)),
        // fix75 bottom bar, clean, nothing overlaps:
        // [grid][camera]   ( centre mic )   [+ نیا اندراج]
        // Owner: no entry pill, grid + mic still work.
        // fix76: mic smaller and neat (44, was default 56 FAB).
        SafeArea(
          top: false,
          child: Container(
            margin: const EdgeInsets.fromLTRB(10, 4, 10, 8),
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(28),
              boxShadow: [BoxShadow(color: AppColors.green.withValues(alpha: 0.16), blurRadius: 18, offset: const Offset(0, 4))],
            ),
            child: Row(children: [
              Expanded(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton.filledTonal(
                    icon: const Icon(Icons.grid_view_rounded),
                    tooltip: s.isUrdu ? "تمام کھاتے" : "All Khatas",
                    onPressed: () => _allKhatasSheet(tabs, current.id),
                  ),
                  if (_aiVisible) ...[
                    const SizedBox(width: 6),
                    IconButton.filledTonal(
                      style: IconButton.styleFrom(
                          backgroundColor: AppColors.gold,
                          foregroundColor: Colors.white),
                      icon: const Icon(Icons.photo_camera_outlined),
                      tooltip: "تصویر سے تلاش / ورائٹی چیک",
                      onPressed: _openAi,
                    ),
                  ],
                ]),
              ),
              if (_aiVisible)
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.gold, width: 2),
                      boxShadow: [BoxShadow(color: AppColors.gold.withValues(alpha: 0.45), blurRadius: 10)]),
                  child: GestureDetector(
                    onLongPress: _openAiPage,
                    child: FloatingActionButton.small(
                    heroTag: "bottomMic",
                    backgroundColor: AppColors.green,
                    tooltip: s.isUrdu ? "بولیں" : "Speak",
                    onPressed: _openAi,
                    child: const Icon(Icons.mic, color: Colors.white, size: 20),
                    ),
                  ),
                ),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: user.role == "owner"
                      ? const SizedBox.shrink()
                      : FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFBFE8CF),
                            foregroundColor: AppColors.green,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(99)),
                          ),
                          icon: const Icon(Icons.add, size: 20),
                          label: Text(
                              s.t("newEntry").replaceAll("+ ", ""),
                              style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800)),
                          onPressed: () =>
                              _newEntrySheet(context, user, current.id),
                        ),
                ),
              ),
            ]),
          ),
        ),
              ]),
                  ),
                ),
              ),
          ]),
        ),
      ]),
      ),
        ),
      ),
    );
  }

  /// + نیا اندراج options (Shan): current khata's option on top,
  /// permission-filtered. Owner never sees the button.
  void _newEntrySheet(BuildContext context, AppUser user, String currentId) {
    final s = AppScope.of(context).s;
    bool canAdd(String m) => user.can(m, "add") || user.isAdmin;
    final options =
        <(String, String, IconData, bool, Widget Function())>[
      ("paddy", "دھان آمد", Icons.grass, canAdd("gate"),
          () => const GateScreen(preset: "arrival")),
      ("paddy", "دھان نکاسی", Icons.output_outlined, canAdd("gate"),
          () => const GateScreen(preset: "paddyNikasi")),
      ("paddy", "ہودی کرشنگ", Icons.precision_manufacturing_outlined,
          canAdd("stock") || canAdd("packing"),
          () => const HodiCrushingScreen()),
      ("rice", "چاول آمد (پیکنگ)", Icons.rice_bowl_outlined,
          canAdd("packing") || canAdd("stock"),
          () => const PackingScreen()),
      ("rice", "چاول نکاسی", Icons.output_outlined, canAdd("gate"),
          () => const GateScreen(preset: "nikas")),
      ("kachra", "کچرہ نکاسی", Icons.delete_sweep_outlined,
          canAdd("kachra"), () => const KhataScreen(type: "kachra")),
      ("bardanaArrival", "باردانہ آمد", Icons.inventory_2_outlined,
          canAdd("bardanaArrival"),
          () => const KhataScreen(type: "bardanaArrival")),
      ("misc", "متفرق آمد", Icons.receipt_long_outlined,
          canAdd("misc"), () => const KhataScreen(type: "misc")),
      ("miscNikasi", "متفرق نکاسی", Icons.output_outlined,
          canAdd("misc"), () => const KhataScreen(type: "miscNikasi")),
      ("kitchen", "کچن آمد", Icons.restaurant_outlined,
          canAdd("kitchen"), () => const KhataScreen(type: "kitchen")),
      ("petrol", "پیٹرول", Icons.local_gas_station_outlined,
          canAdd("petrol"), () => const KhataScreen(type: "petrol")),
      ("labourKhata", "لیبر کام", Icons.engineering_outlined,
          canAdd("labour") || canAdd("contractors"),
          () => const LabourKhataScreen()),
      ("lab", "لیب سیمپل", Icons.science_outlined, canAdd("lab"),
          () => const LabScreen()),
      ("qabliWapsi", "قابلی واپسی", Icons.assignment_return_outlined,
          canAdd("repair") || canAdd("udhaar"),
          () => const QabliWapsiScreen()),
    ].where((o) => o.$4).toList()
          ..sort((a, b) => (b.$1 == currentId ? 1 : 0)
              .compareTo(a.$1 == currentId ? 1 : 0));
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(14),
          children: [
            Text(s.t("newEntry"),
                style: const TextStyle(
                    fontSize: 19, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            for (final o in options)
              ListTile(
                leading: Icon(o.$3, color: AppColors.green),
                title: Text(o.$2,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                trailing: o.$1 == currentId
                    ? const Icon(Icons.star, color: AppColors.gold)
                    : null,
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => Scaffold(
                            appBar: AppBar(title: Text(o.$2)),
                            body: o.$5(),
                          )));
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Scrolling rates strip (چلتی پٹی) under the header: deep-green band,
/// gold "آج کے ریٹ" label, then variety rates (rupees per maund) gliding
/// across in a seamless loop. Direction follows the UI language (Urdu
/// right-to-left, English left-to-right). Data comes from /api/rates, so
/// admin rate changes appear with no app rebuild.
/// Optional element/icon per rate (admin may apply or not).
const Map<String, IconData> _rateKindIcons = {
  "paddy": Icons.grass,
  "rice": Icons.rice_bowl,
  "wheat": Icons.agriculture,
  "corn": Icons.eco,
  "seed": Icons.spa,
  "bag": Icons.shopping_bag_outlined,
  "truck": Icons.local_shipping_outlined,
  "warehouse": Icons.warehouse_outlined,
  "money": Icons.payments_outlined,
  "chartUp": Icons.trending_up,
  "chartDown": Icons.trending_down,
  "star": Icons.star,
  "leaf": Icons.eco_outlined,
  "water": Icons.water_drop_outlined,
  "sun": Icons.wb_sunny_outlined,
};
const List<String> _rateKinds = [
  "none", "paddy", "rice", "wheat", "corn", "seed", "bag", "truck",
  "warehouse", "money", "chartUp", "chartDown", "star", "leaf", "water",
  "sun",
];
String _rateKindLabelKey(String kind) =>
    "kind${kind[0].toUpperCase()}${kind.substring(1)}";

class _RatesTicker extends StatefulWidget {
  const _RatesTicker({required this.rates});
  final List<Json> rates;
  @override
  State<_RatesTicker> createState() => _RatesTickerState();
}

class _RatesTickerState extends State<_RatesTicker>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this);
  final _segmentKey = GlobalKey();
  double _segmentWidth = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(_RatesTicker old) {
    super.didUpdateWidget(old);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _measure() {
    final box = _segmentKey.currentContext?.findRenderObject() as RenderBox?;
    final w = box?.size.width ?? 0;
    if (!mounted || w <= 0 || (w - _segmentWidth).abs() < 1) return;
    setState(() => _segmentWidth = w);
    // ~45 px/second glide, looped seamlessly over one segment width.
    _anim.duration = Duration(milliseconds: (w / 45 * 1000).round());
    _anim.repeat();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final rtl = state.isUrdu;
    String label(Json r) {
      final name = rtl
          ? "${r["name"] ?? ""}"
          : ("${r["nameEn"] ?? ""}".isNotEmpty
              ? "${r["nameEn"]}"
              : "${r["name"] ?? ""}");
      final rate = (r["rate"] as num?) ?? num.tryParse("${r["rate"]}") ?? 0;
      return "$name  ${fmtNum(rate)} ${s.t("rupees")} ${s.t("perMaund")}";
    }

    Widget segment(Key? key) => Row(
          key: key,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final r in widget.rates) ...[
              if (_rateKindIcons["${r["kind"]}"] != null) ...[
                Icon(_rateKindIcons["${r["kind"]}"],
                    color: AppColors.gold, size: 16),
                const SizedBox(width: 5),
              ],
              Text(label(r),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700)),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: Text("✦",
                    style: TextStyle(color: AppColors.gold, fontSize: 11)),
              ),
            ],
          ],
        );

    return Container(
      height: 34,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
            colors: [AppColors.deep, AppColors.green, AppColors.deep]),
        border: Border(
            bottom: BorderSide(color: AppColors.gold, width: 1.2)),
      ),
      child: Row(children: [
        Container(
          height: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          color: AppColors.gold,
          child: Text(s.t("todayRates"),
              style: const TextStyle(
                  color: AppColors.deep,
                  fontSize: 13,
                  fontWeight: FontWeight.w900)),
        ),
        Expanded(
          child: ClipRect(
            child: Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: AnimatedBuilder(
                animation: _anim,
                builder: (context, _) {
                  final dx = _segmentWidth <= 0
                      ? 0.0
                      : -_segmentWidth * _anim.value * (rtl ? -1 : 1);
                  return Transform.translate(
                    offset: Offset(dx, 0),
                    child: OverflowBox(
                      alignment:
                          rtl ? Alignment.centerRight : Alignment.centerLeft,
                      minWidth: 0,
                      maxWidth: double.infinity,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        segment(_segmentKey),
                        segment(null),
                        segment(null),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Settings row: fingerprint login on/off. Turning on asks the password
/// once (stored in secure storage); turning off wipes it.
class _FingerprintSetting extends StatefulWidget {
  const _FingerprintSetting({required this.user});
  final AppUser user;
  @override
  State<_FingerprintSetting> createState() => _FingerprintSettingState();
}

class _FingerprintSettingState extends State<_FingerprintSetting> {
  bool? _on; // null = unavailable on this device

  @override
  void initState() {
    super.initState();
    () async {
      final avail = await BiometricLogin.instance.available();
      final on = avail && await BiometricLogin.instance.enabled();
      if (mounted) setState(() => _on = avail ? on : null);
    }();
  }

  Future<void> _toggle(bool v) async {
    final s = AppScope.of(context).s;
    if (!v) {
      await BiometricLogin.instance.disable();
      if (mounted) setState(() => _on = false);
      return;
    }
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s.t("fingerprintSetupTitle")),
        content: TextField(
          controller: controller,
          obscureText: true,
          decoration: InputDecoration(labelText: s.t("password")),
        ),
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
    if (ok == true && controller.text.isNotEmpty) {
      await BiometricLogin.instance.enable(
          widget.user.username, controller.text, Api.instance.baseUrl);
      if (mounted) setState(() => _on = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_on == null) return const SizedBox.shrink();
    final s = AppScope.of(context).s;
    return Row(children: [
      Icon(Icons.fingerprint,
          size: 19, color: Theme.of(context).colorScheme.primary),
      const SizedBox(width: 8),
      Expanded(
          child: Text(s.t("fingerprintLogin"),
              style: const TextStyle(fontSize: 14))),
      Switch(value: _on!, onChanged: _toggle),
    ]);
  }
}

/// Settings row (admin): last backup date + export now.
class _BackupSetting extends StatelessWidget {
  const _BackupSetting({required this.onExport});
  final VoidCallback onExport;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FutureBuilder<SharedPreferences>(
      future: SharedPreferences.getInstance(),
      builder: (context, snap) {
        final last = snap.data?.getString("last_backup_at");
        final label = last == null
            ? s.t("backupNever")
            : "${s.t("lastBackup")}: ${last.substring(0, 10)}";
        return Row(children: [
          Icon(Icons.backup_outlined,
              size: 19, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
              child: Text(label, style: const TextStyle(fontSize: 14))),
          TextButton(onPressed: onExport, child: Text(s.t("backupNow"))),
        ]);
      },
    );
  }
}
