import "package:flutter/material.dart";

import "../api.dart";
import "../app_config.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "admin_tools.dart";
import "admin_users.dart";
import "contractors.dart";
import "demo_common.dart";
import "my_dashboard.dart";

/// «ترتیب / Settings» hub (main admin / ZZ only): everything Shan may
/// want to change later is editable INSIDE the app and saved on the
/// server, so all phones update with no new APK:
/// dashboard boxes (add / hide-delete / rename / reorder, custom
/// khatas with gate system), work types + rates, rice grades + rates,
/// packing sizes, brands, bardana types, low-stock warning level,
/// varieties, ticker rates/icons, users/roles/permissions,
/// contractors, notification switches + audit.
class AdminConfigScreen extends StatelessWidget {
  const AdminConfigScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    Widget tile(IconData icon, String title, String sub, Widget page) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: AppColors.mint,
                foregroundColor: AppColors.green,
                child: Icon(icon),
              ),
              title: Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
              subtitle: Text(sub),
              trailing: const Icon(Icons.chevron_left),
              onTap: () => openBoxPage(context, title, page),
            ),
          ),
        );
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(s.t("adminConfig"), style: urduHeading(22)),
      const SizedBox(height: 4),
      Text(s.t("adminConfigHint"),
          style: const TextStyle(color: AppColors.muted)),
      const SizedBox(height: 14),
      tile(Icons.dashboard_customize_outlined, s.t("dashboardBoxes"),
          s.t("dashboardBoxesHint"), const DashboardBoxesEditor()),
      tile(Icons.engineering_outlined, s.t("workTypesRates"), s.t("rate"),
          const _RateListEditor(listKey: "paddyWork")),
      tile(Icons.rice_bowl, s.t("gradesRates"), s.t("rate"),
          const _RateListEditor(listKey: "riceGrades")),
      tile(Icons.scale_outlined, s.t("packSizes"), "25 / 40 / 50",
          const _PackSizesEditor()),
      tile(Icons.local_offer_outlined, s.t("brands"), "Lazzat / Mezan",
          const _NameListEditor(listKey: "brands")),
      tile(Icons.shopping_bag_outlined, s.t("bardanaTypes"), "",
          const _NameListEditor(listKey: "bardanaTypes")),
      tile(Icons.output_outlined, s.t("nikasiTypes"), "چاول / پھک / پالش / ٹوٹ",
          const _NameListEditor(listKey: "nikasiTypes")),
      tile(Icons.category_outlined, s.t("accountCategories"), "کچرہ وغیرہ",
          const _NameListEditor(listKey: "accountCategories")),
      tile(Icons.add_box_outlined, s.t("customFields"), "",
          const _NameListEditor(listKey: "customFields")),
      tile(Icons.grass, s.t("varietiesList"), s.t("addVariety"),
          const _VarietiesEditor()),
      tile(Icons.trending_up_outlined, s.t("tickerRates"),
          s.t("editRates"), const _TickerEditor()),
      tile(Icons.people_outline, s.t("usersRoles"), s.t("adminPanel"),
          const AdminUsersScreen()),
      tile(Icons.dashboard_customize_outlined, s.t("personDashboards"),
          s.t("personDashboardsHint"), const PersonDashboardsEditor()),
      tile(Icons.engineering_outlined, s.t("contractorsList"),
          s.t("contractors"), const ContractorsScreen()),
      tile(Icons.scale_outlined, s.t("kantaCodes"), s.t("kantaCodesHint"),
          const KantaCodesEditor()),
      tile(Icons.notifications_outlined, s.t("adminTools"), "",
          const AdminToolsScreen()),
    ]);
  }
}

Future<bool> _saveConfig(BuildContext context, Json config) async {
  final s = AppScope.of(context).s;
  try {
    final saved = await Api.instance.saveAppConfig(config);
    AppConfigCache.set(sectionOf(saved, ["config"]));
    if (context.mounted) showSnack(context, s.t("configSavedAll"));
    return true;
  } catch (e) {
    if (context.mounted) showSnack(context, "$e");
    return false;
  }
}

/// Dashboard boxes editor: hide (delete) / restore / rename / reorder
/// built-in boxes, add custom khata/module boxes, remove custom boxes.
/// Hiding never destroys data.
class DashboardBoxesEditor extends StatefulWidget {
  const DashboardBoxesEditor({super.key});
  @override
  State<DashboardBoxesEditor> createState() => _DashboardBoxesEditorState();
}

class _DashboardBoxesEditorState extends State<DashboardBoxesEditor> {
  bool _busy = false;

  String _label(String id) {
    final s = AppScope.of(context).s;
    final renamed = AppConfigCache.renamedTitle(id, s.isUrdu);
    if (renamed != null) return renamed;
    final custom = AppConfigCache.customTitle(id, s.isUrdu);
    if (custom != null) return custom;
    return s.t(id);
  }

  List<String> _orderedIds() {
    final all = [
      ...builtinBoxIds,
      for (final b in AppConfigCache.custom) strOf(b, ["id"]),
    ];
    final order = AppConfigCache.order.where(all.contains).toList();
    return [...order, ...all.where((id) => !order.contains(id))];
  }

  Future<void> _mutate(void Function(Json config) change) async {
    if (_busy) return;
    setState(() => _busy = true);
    final config = copyConfig(AppConfigCache.config);
    change(config);
    await _saveConfig(context, config);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _rename(String id) async {
    final s = AppScope.of(context).s;
    final ur = TextEditingController(text: _label(id));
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
    await _mutate((config) {
      final dash = sectionOf(config, ["dashboard"]);
      final renamed = Map<String, dynamic>.from(sectionOf(dash, ["renamed"]));
      renamed[id] = {"ur": ur.text.trim(), "en": en.text.trim()};
      dash["renamed"] = renamed;
      // Custom box label follows the rename too.
      for (final b in jsonListOf(dash["custom"])) {
        if (strOf(b, ["id"]) == id) {
          if (ur.text.trim().isNotEmpty) b["labelUr"] = ur.text.trim();
          if (en.text.trim().isNotEmpty) b["labelEn"] = en.text.trim();
        }
      }
    });
  }

  Future<void> _hide(String id) async {
    final s = AppScope.of(context).s;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text("${s.t("hideBox")} — ${_label(id)}"),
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
    await _mutate((config) {
      final dash = sectionOf(config, ["dashboard"]);
      dash["hidden"] = [...AppConfigCache.hidden, id];
    });
  }

  Future<void> _addBox() async {
    final s = AppScope.of(context).s;
    final ur = TextEditingController();
    final en = TextEditingController();
    var icon = "khata";
    var kind = "khata";
    var target = "stock";
    var perm = "misc";
    var withContractor = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setSt) => AlertDialog(
          title: Text(s.t("addBox")),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: ur,
                  decoration:
                      InputDecoration(labelText: s.t("boxNameUr"))),
              const SizedBox(height: 10),
              TextField(
                  controller: en,
                  decoration:
                      InputDecoration(labelText: s.t("boxNameEn"))),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: icon,
                decoration: InputDecoration(labelText: s.t("boxIcon")),
                items: [
                  for (final i in boxIconNames)
                    DropdownMenuItem(
                      value: i,
                      child: Row(children: [
                        Icon(boxIcon(i), size: 18),
                        const SizedBox(width: 8),
                        Text(i),
                      ]),
                    ),
                ],
                onChanged: (v) => setSt(() => icon = v ?? icon),
              ),
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                ChoiceChip(
                  label: Text(s.t("boxKindKhata")),
                  selected: kind == "khata",
                  onSelected: (_) => setSt(() => kind = "khata"),
                ),
                ChoiceChip(
                  label: Text(s.t("boxKindModule")),
                  selected: kind == "module",
                  onSelected: (_) => setSt(() => kind = "module"),
                ),
              ]),
              if (kind == "module") ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: target,
                  decoration:
                      InputDecoration(labelText: s.t("boxTarget")),
                  items: [
                    for (final m in moduleNames)
                      if (m != "admin")
                        DropdownMenuItem(
                            value: m, child: Text(s.module(m))),
                  ],
                  onChanged: (v) => setSt(() => target = v ?? target),
                ),
              ] else ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.t("withContractor")),
                  subtitle: Text(s.t("goodsOnlyKhata")),
                  value: withContractor,
                  onChanged: (v) => setSt(() => withContractor = v),
                ),
              ],
              DropdownButtonFormField<String>(
                initialValue: perm,
                decoration:
                    InputDecoration(labelText: s.t("boxPermission")),
                items: [
                  for (final m in moduleNames)
                    if (m != "admin")
                      DropdownMenuItem(
                          value: m, child: Text(s.module(m))),
                ],
                onChanged: (v) => setSt(() => perm = v ?? perm),
              ),
            ]),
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
      ),
    );
    if (ok != true || ur.text.trim().isEmpty) return;
    final slug = en.text.trim().isNotEmpty
        ? en.text.trim().toLowerCase().replaceAll(RegExp(r"[^a-z0-9]+"), "_")
        : "khata_${DateTime.now().millisecondsSinceEpoch}";
    final id = "custom_$slug";
    await _mutate((config) {
      final dash = sectionOf(config, ["dashboard"]);
      final custom = jsonListOf(dash["custom"])
        ..removeWhere((b) => strOf(b, ["id"]) == id)
        ..add({
          "id": id,
          "labelUr": ur.text.trim(),
          "labelEn": en.text.trim(),
          "icon": icon,
          "kind": kind,
          "target": kind == "module" ? target : id,
          "perm": perm,
          "withContractor": withContractor,
        });
      dash["custom"] = custom;
      dash["hidden"] =
          AppConfigCache.hidden.where((x) => x != id).toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FutureBuilder<Json>(
      future: AppConfigCache.load(force: true),
      builder: (context, snap) {
        final ids = _orderedIds();
        final hidden = AppConfigCache.hidden;
        final visible = ids.where((id) => !hidden.contains(id)).toList();
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text(s.t("dashboardBoxesHint"),
              style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 12),
          NewEntryButton(label: "+ ${s.t("addBox")}", onPressed: _addBox),
          const SizedBox(height: 14),
          for (var i = 0; i < visible.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: Icon(
                      AppConfigCache.customBox(visible[i]) == null
                          ? Icons.dashboard_outlined
                          : boxIcon(strOf(
                              AppConfigCache.customBox(visible[i])!,
                              ["icon"])),
                      color: AppColors.green),
                  title: Text(_label(visible[i]),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(visible[i]),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      tooltip: s.t("moveUp"),
                      icon: const Icon(Icons.arrow_upward, size: 19),
                      onPressed: _busy || i == 0
                          ? null
                          : () => _mutate((config) {
                                final order = [...visible];
                                final tmp = order[i - 1];
                                order[i - 1] = order[i];
                                order[i] = tmp;
                                sectionOf(config, ["dashboard"])["order"] =
                                    [...order, ...hidden];
                              }),
                    ),
                    IconButton(
                      tooltip: s.t("moveDown"),
                      icon: const Icon(Icons.arrow_downward, size: 19),
                      onPressed: _busy || i == visible.length - 1
                          ? null
                          : () => _mutate((config) {
                                final order = [...visible];
                                final tmp = order[i + 1];
                                order[i + 1] = order[i];
                                order[i] = tmp;
                                sectionOf(config, ["dashboard"])["order"] =
                                    [...order, ...hidden];
                              }),
                    ),
                    IconButton(
                      tooltip: s.t("renameBox"),
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      onPressed: _busy ? null : () => _rename(visible[i]),
                    ),
                    IconButton(
                      tooltip: s.t("hideBox"),
                      icon: const Icon(Icons.delete_outline,
                          size: 19, color: AppColors.red),
                      onPressed: _busy ? null : () => _hide(visible[i]),
                    ),
                  ]),
                ),
              ),
            ),
          if (hidden.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(s.t("hiddenBoxes"), style: urduHeading(19)),
            const SizedBox(height: 8),
            for (final id in hidden)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    leading: const Icon(Icons.visibility_off_outlined,
                        color: AppColors.muted),
                    title: Text(_label(id)),
                    trailing: TextButton(
                      onPressed: _busy
                          ? null
                          : () => _mutate((config) {
                                sectionOf(config, ["dashboard"])["hidden"] =
                                    hidden.where((x) => x != id).toList();
                              }),
                      child: Text(s.t("restoreBox")),
                    ),
                  ),
                ),
              ),
          ],
          if (AppConfigCache.custom.isNotEmpty) ...[
            const SizedBox(height: 16),
            for (final b in AppConfigCache.custom)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    leading: Icon(boxIcon(strOf(b, ["icon"])),
                        color: AppColors.green),
                    title: Text(_label(strOf(b, ["id"]))),
                    subtitle: Text(s.t("deleteCustomBox")),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_forever_outlined,
                          color: AppColors.red),
                      onPressed: _busy
                          ? null
                          : () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  title: Text(s.t("deleteCustomBox")),
                                  content:
                                      Text(s.t("deleteCustomBoxConfirm")),
                                  actions: [
                                    TextButton(
                                        onPressed: () =>
                                            Navigator.pop(c, false),
                                        child: Text(s.t("cancel"))),
                                    FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(c, true),
                                        child: Text(s.t("delete"))),
                                  ],
                                ),
                              );
                              if (ok != true) return;
                              await _mutate((config) {
                                final dash =
                                    sectionOf(config, ["dashboard"]);
                                dash["custom"] = jsonListOf(dash["custom"])
                                    .where((x) =>
                                        strOf(x, ["id"]) != strOf(b, ["id"]))
                                    .toList();
                              });
                            },
                    ),
                  ),
                ),
              ),
          ],
        ]);
      },
    );
  }
}

/// Generic name+rate list editor (work types, rice grades).
class _RateListEditor extends StatefulWidget {
  const _RateListEditor({required this.listKey});
  final String listKey;
  @override
  State<_RateListEditor> createState() => _RateListEditorState();
}

class _RateListEditorState extends State<_RateListEditor> {
  List<({TextEditingController name, TextEditingController rate})> _rows =
      [];
  bool _loaded = false;

  Future<void> _load() async {
    await AppConfigCache.load(force: true);
    final fallback = widget.listKey == "paddyWork"
        ? const [("ان لوڈنگ", 25), ("شفٹنگ", 15), ("بھرائی", 18),
            ("ہودی چلائی / کرشنگ", 20)]
        : const [("مین چاول", 30), ("B1", 30), ("B2", 28), ("B3", 26),
            ("شارٹ گرین", 24), ("نکو", 20), ("داغی چاول", 22)];
    if (!mounted) return;
    setState(() {
      _rows = [
        for (final r in AppConfigCache.rateList(widget.listKey, fallback))
          (
            name: TextEditingController(text: r.$1),
            rate: TextEditingController(text: fmtNum(r.$2)),
          ),
      ];
      _loaded = true;
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      for (var i = 0; i < _rows.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _rows[i].name,
                decoration: InputDecoration(labelText: s.t("nameLabel")),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _rows[i].rate,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: s.t("rate")),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, color: AppColors.red),
              onPressed: () => setState(() => _rows.removeAt(i)),
            ),
          ]),
        ),
      TextButton.icon(
        onPressed: () => setState(() => _rows.add((
              name: TextEditingController(),
              rate: TextEditingController(),
            ))),
        icon: const Icon(Icons.add),
        label: Text(s.t("addRow")),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () async {
          final config = copyConfig(AppConfigCache.config);
          sectionOf(config, ["lists"])[widget.listKey] = [
            for (final r in _rows)
              if (r.name.text.trim().isNotEmpty)
                {
                  "name": r.name.text.trim(),
                  "rate": num.tryParse(r.rate.text.trim()) ?? 0,
                },
          ];
          await _saveConfig(context, config);
        },
        child: Text(s.t("save")),
      ),
    ]);
  }
}

/// Generic name list editor (brands, bardana types).
class _NameListEditor extends StatefulWidget {
  const _NameListEditor({required this.listKey});
  final String listKey;
  @override
  State<_NameListEditor> createState() => _NameListEditorState();
}

class _NameListEditorState extends State<_NameListEditor> {
  List<TextEditingController> _rows = [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    AppConfigCache.load(force: true).then((_) {
      if (!mounted) return;
      final fallback = switch (widget.listKey) {
        "brands" => const ["Lazzat", "Mezan"],
        "nikasiTypes" => const ["چاول", "پھک", "پالش", "ٹوٹ", "بھوسی", "چوکر", "دیگر"],
        "accountCategories" => const ["خرید", "فروخت", "مزدوری", "کچن", "متفرق", "پیٹرول", "کچرہ", "دیگر"],
        "customFields" => const <String>[],
        _ => const ["plastic", "jute", "pp", "cloth"],
      };
      setState(() {
        _rows = [
          for (final n in AppConfigCache.nameList(widget.listKey, fallback))
            TextEditingController(text: n),
        ];
        _loaded = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      for (var i = 0; i < _rows.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _rows[i],
                decoration: InputDecoration(labelText: s.t("nameLabel")),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, color: AppColors.red),
              onPressed: () => setState(() => _rows.removeAt(i)),
            ),
          ]),
        ),
      TextButton.icon(
        onPressed: () =>
            setState(() => _rows.add(TextEditingController())),
        icon: const Icon(Icons.add),
        label: Text(s.t("addRow")),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () async {
          final config = copyConfig(AppConfigCache.config);
          sectionOf(config, ["lists"])[widget.listKey] = [
            for (final r in _rows)
              if (r.text.trim().isNotEmpty) r.text.trim(),
          ];
          await _saveConfig(context, config);
        },
        child: Text(s.t("save")),
      ),
    ]);
  }
}

/// Packing sizes + low-stock warning level.
class _PackSizesEditor extends StatefulWidget {
  const _PackSizesEditor();
  @override
  State<_PackSizesEditor> createState() => _PackSizesEditorState();
}

class _PackSizesEditorState extends State<_PackSizesEditor> {
  List<TextEditingController> _rows = [];
  final _low = TextEditingController();
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    AppConfigCache.load(force: true).then((_) {
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final z in AppConfigCache.packSizes(const [25, 40, 50]))
            TextEditingController(text: fmtNum(z)),
        ];
        _low.text =
            fmtNum(numOf(AppConfigCache.lists, ["lowStockBags"]) == 0
                ? 100
                : numOf(AppConfigCache.lists, ["lowStockBags"]));
        _loaded = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      for (var i = 0; i < _rows.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _rows[i],
                keyboardType: TextInputType.number,
                decoration:
                    InputDecoration(labelText: s.t("packSizeKg")),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, color: AppColors.red),
              onPressed: () => setState(() => _rows.removeAt(i)),
            ),
          ]),
      ),
      TextButton.icon(
        onPressed: () =>
            setState(() => _rows.add(TextEditingController())),
        icon: const Icon(Icons.add),
        label: Text(s.t("addRow")),
      ),
      const SizedBox(height: 16),
      TextField(
        controller: _low,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: s.isUrdu
              ? "کم اسٹاک انتباہ (بوریاں اس سے کم ہوں تو)"
              : "Low-stock warning (bags below)",
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () async {
          final config = copyConfig(AppConfigCache.config);
          final lists = sectionOf(config, ["lists"]);
          lists["packSizes"] = [
            for (final r in _rows)
              if ((num.tryParse(r.text.trim()) ?? 0) > 0)
                num.parse(r.text.trim()),
          ];
          lists["lowStockBags"] = num.tryParse(_low.text.trim()) ?? 100;
          await _saveConfig(context, config);
        },
        child: Text(s.t("save")),
      ),
    ]);
  }
}

/// Varieties: add / rename / delete (server data, no APK).
class _VarietiesEditor extends StatefulWidget {
  const _VarietiesEditor();
  @override
  State<_VarietiesEditor> createState() => _VarietiesEditorState();
}

class _VarietiesEditorState extends State<_VarietiesEditor> {
  late Future<List<Json>> _future = Api.instance.varieties();
  void _reload() => setState(() => _future = Api.instance.varieties());

  Future<void> _edit([Json? row]) async {
    final s = AppScope.of(context).s;
    final name =
        TextEditingController(text: row == null ? "" : strOf(row, ["name"]));
    final nameEn = TextEditingController(
        text: row == null ? "" : strOf(row, ["nameEn"]));
    var category = row == null ? "paddy" : strOf(row, ["category"], "paddy");
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setSt) => AlertDialog(
          title: Text(s.t("addVariety")),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: name,
                decoration: InputDecoration(labelText: s.t("variety"))),
            const SizedBox(height: 10),
            TextField(
                controller: nameEn,
                decoration:
                    const InputDecoration(labelText: "Name (English)")),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              ChoiceChip(
                label: Text(s.t("paddyStock")),
                selected: category == "paddy",
                onSelected: (_) => setSt(() => category = "paddy"),
              ),
              ChoiceChip(
                label: Text(s.t("riceStock")),
                selected: category == "rice",
                onSelected: (_) => setSt(() => category = "rice"),
              ),
            ]),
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
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      final data = {
        "name": name.text.trim(),
        "nameEn": nameEn.text.trim(),
        "category": category,
      };
      if (row == null) {
        await Api.instance.createVariety(data);
      } else {
        await Api.instance.update("varieties", "${row["id"]}", data);
      }
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FutureBuilder<List<Json>>(
      future: _future,
      builder: (context, snap) {
        final rows = snap.data ?? const <Json>[];
        return ListView(padding: const EdgeInsets.all(16), children: [
          NewEntryButton(
              label: "+ ${s.t("addVariety")}", onPressed: () => _edit()),
          const SizedBox(height: 12),
          if (snap.connectionState == ConnectionState.waiting)
            const Center(child: CircularProgressIndicator()),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: const Icon(Icons.grass, color: AppColors.green),
                  title: Text(strOf(r, ["name"]),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                      "${strOf(r, ["nameEn"])} • ${strOf(r, ["category"])}"),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, size: 19),
                      onPressed: () => _edit(r),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline,
                          size: 19, color: AppColors.red),
                      onPressed: () async {
                        try {
                          await Api.instance
                              .remove("varieties", "${r["id"]}");
                          if (mounted) _reload();
                        } catch (e) {
                          if (mounted) showSnack(context, "$e");
                        }
                      },
                    ),
                  ]),
                ),
              ),
            ),
        ]);
      },
    );
  }
}

/// Ticker rates + icons (same server data as the header editor).
class _TickerEditor extends StatefulWidget {
  const _TickerEditor();
  @override
  State<_TickerEditor> createState() => _TickerEditorState();
}

class _TickerEditorState extends State<_TickerEditor> {
  List<({TextEditingController name, TextEditingController rate, String kind})>
      _rows = [];
  bool _loaded = false;
  bool _tickerOn = true;
  final _from = TextEditingController();
  final _to = TextEditingController();
  static const _kinds = [
    "none", "paddy", "rice", "wheat", "corn", "seed", "bag", "truck",
    "warehouse", "money", "chartUp", "chartDown", "star", "leaf",
    "water", "sun",
  ];

  @override
  void initState() {
    super.initState();
    Api.instance.ratesFull().then((full) {
      final rates = jsonListOf(full["rates"]);
      final cfg = (full["ticker"] as Map?)?.cast<String, dynamic>() ?? {};
      _tickerOn = cfg["enabled"] != false;
      _from.text = strOf(cfg, ["from"]);
      _to.text = strOf(cfg, ["to"]);
      if (!mounted) return;
      setState(() {
        _rows = [
          for (final r in rates)
            (
              name: TextEditingController(text: strOf(r, ["name"])),
              rate: TextEditingController(text: fmtNum(numOf(r, ["rate"]))),
              kind: _kinds.contains(strOf(r, ["kind"]))
                  ? strOf(r, ["kind"])
                  : "paddy",
            ),
        ];
        _loaded = true;
      });
    }).catchError((_) {
      if (mounted) setState(() => _loaded = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      // Ticker strip on/off + schedule (Shan). Announcement: add a row
      // with the announcement text and rate 0.
      SwitchListTile(
        title: const Text("چلتی پٹی چلائیں"),
        subtitle: const Text(
            "بند کریں تو پٹی سب کے لیے غائب ہو جائے گی۔ اعلان کے لیے نئی سطر میں اعلان لکھیں اور ریٹ 0 رکھیں۔"),
        value: _tickerOn,
        onChanged: (v) => setState(() => _tickerOn = v),
      ),
      Row(children: [
        Expanded(
            child: TextField(
                controller: _from,
                decoration: const InputDecoration(
                    labelText: "کس وقت سے (09:00)", isDense: true))),
        const SizedBox(width: 10),
        Expanded(
            child: TextField(
                controller: _to,
                decoration: const InputDecoration(
                    labelText: "کس وقت تک (18:00)", isDense: true))),
      ]),
      const SizedBox(height: 14),
      for (var i = 0; i < _rows.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _rows[i].name,
                decoration: InputDecoration(labelText: s.t("variety")),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _rows[i].rate,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: s.t("rupees")),
              ),
            ),
            const SizedBox(width: 8),
            DropdownButton<String>(
              value: _rows[i].kind,
              items: [
                for (final k in _kinds)
                  DropdownMenuItem(value: k, child: Text(k)),
              ],
              onChanged: (v) => setState(() {
                _rows[i] = (
                  name: _rows[i].name,
                  rate: _rows[i].rate,
                  kind: v ?? "paddy",
                );
              }),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, color: AppColors.red),
              onPressed: () => setState(() => _rows.removeAt(i)),
            ),
          ]),
        ),
      TextButton.icon(
        onPressed: () => setState(() => _rows.add((
              name: TextEditingController(),
              rate: TextEditingController(),
              kind: "paddy",
            ))),
        icon: const Icon(Icons.add),
        label: Text(s.t("addRow")),
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () async {
          try {
            await Api.instance.updateRates(
              [
                for (final r in _rows)
                  if (r.name.text.trim().isNotEmpty)
                    {
                      "name": r.name.text.trim(),
                      "rate": num.tryParse(r.rate.text.trim()) ?? 0,
                      "kind": r.kind,
                    },
              ],
              ticker: {
                "enabled": _tickerOn,
                "from": _from.text.trim(),
                "to": _to.text.trim(),
              },
            );
            if (mounted) showSnack(context, s.t("configSavedAll"));
          } catch (e) {
            if (mounted) showSnack(context, "$e");
          }
        },
        child: Text(s.t("save")),
      ),
    ]);
  }
}


/// Kanta codes master lists (party codes + variety/product codes).
/// Same server lists the Windows kanta software reads: entering a
/// party code there fills party name + history; entering a variety
/// code fills paddy/rice name automatically.
class KantaCodesEditor extends StatefulWidget {
  const KantaCodesEditor({super.key});
  @override
  State<KantaCodesEditor> createState() => _KantaCodesEditorState();
}

class _KantaCodesEditorState extends State<KantaCodesEditor> {
  List<Json> _parties = [];
  List<Json> _codes = [];
  bool _loading = true;
  final _partyCode = TextEditingController();
  final _partyName = TextEditingController();
  final _partyPhone = TextEditingController();
  final _code = TextEditingController();
  final _codeName = TextEditingController();
  final _codeVariety = TextEditingController();
  String _category = "paddy";

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final parties = await Api.instance.kantaParties();
      final codes = await Api.instance.kantaCodes();
      if (mounted) {
        setState(() {
          _parties = parties;
          _codes = codes;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showSnack(context, "$e");
      }
    }
  }

  Future<void> _run(Future<void> Function() fn) async {
    try {
      await fn();
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Widget _field(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: c,
          decoration: InputDecoration(
              labelText: label, border: const OutlineInputBorder()),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    if (_loading) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(s.t("partyCodes"), style: urduHeading(19)),
      const SizedBox(height: 8),
      for (final p in _parties)
        Card(
          child: ListTile(
            title: Text("${p["code"]} — ${p["name"]}",
                style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text("${p["phone"] ?? ""}"),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline, color: AppColors.red),
              onPressed: () => _run(
                  () => Api.instance.deleteKantaParty("${p["id"]}")),
            ),
          ),
        ),
      const SizedBox(height: 8),
      _field(_partyCode, s.t("code")),
      _field(_partyName, s.t("party")),
      _field(_partyPhone, s.t("phone")),
      FilledButton.icon(
        onPressed: () => _run(() async {
          await Api.instance.createKantaParty({
            "code": _partyCode.text.trim(),
            "name": _partyName.text.trim(),
            "phone": _partyPhone.text.trim(),
          });
          _partyCode.clear();
          _partyName.clear();
          _partyPhone.clear();
        }),
        icon: const Icon(Icons.add),
        label: Text(s.t("addCode")),
      ),
      const SizedBox(height: 24),
      Text(s.t("varietyCodes"), style: urduHeading(19)),
      const SizedBox(height: 8),
      for (final c in _codes)
        Card(
          child: ListTile(
            title: Text("${c["code"]} — ${c["name"]}",
                style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text("${c["variety"] ?? ""} • ${c["category"] ?? ""}"),
            trailing: IconButton(
              icon: const Icon(Icons.delete_outline, color: AppColors.red),
              onPressed: () =>
                  _run(() => Api.instance.deleteKantaCode("${c["id"]}")),
            ),
          ),
        ),
      const SizedBox(height: 8),
      _field(_code, s.t("code")),
      _field(_codeName, s.t("name")),
      _field(_codeVariety, s.t("variety")),
      DropdownButtonFormField<String>(
        initialValue: _category,
        decoration: const InputDecoration(
            border: OutlineInputBorder(), labelText: "paddy / rice / other"),
        items: const [
          DropdownMenuItem(value: "paddy", child: Text("دھان (Paddy)")),
          DropdownMenuItem(value: "rice", child: Text("چاول (Rice)")),
          DropdownMenuItem(value: "other", child: Text("دیگر (Other)")),
        ],
        onChanged: (v) => setState(() => _category = v ?? "paddy"),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: () => _run(() async {
          await Api.instance.createKantaCode({
            "code": _code.text.trim(),
            "name": _codeName.text.trim(),
            "variety": _codeVariety.text.trim(),
            "category": _category,
          });
          _code.clear();
          _codeName.clear();
          _codeVariety.clear();
        }),
        icon: const Icon(Icons.add),
        label: Text(s.t("addCode")),
      ),
    ]);
  }
}
