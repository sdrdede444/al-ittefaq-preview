import "package:flutter/material.dart";

import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "generic_screens.dart";
import "module_screen.dart";
import "../api.dart";
import "demo_common.dart";
import "khata.dart";
import "../app_config.dart";
import "admin_config.dart" show DashboardBoxesEditor;
import "packing.dart";

/// Store: items received / issued / returned, balance per item and
/// low-stock warnings on top. Item definitions (storeitems) one tap away.
class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key});
  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

class _StoreScreenState extends State<StoreScreen> {
  List<Json> _defs = const [];
  int _refresh = 0;

  @override
  void initState() {
    super.initState();
    _loadDefs();
  }

  Future<void> _loadDefs() async {
    final defs = await loadDefs("storeitems");
    if (mounted) setState(() => _defs = defs);
  }

  String _kindLabel(BuildContext context, String kind) {
    final s = AppScope.of(context).s;
    return s.t(switch (kind) {
      "issue" => "storeIssue",
      "return" => "storeReturn",
      _ => "storeIn",
    });
  }

  Widget _summary(BuildContext context, Json summary) {
    final s = AppScope.of(context).s;
    final items = jsonListOf(summary["items"] ?? summary["balances"]);
    final low = jsonListOf(summary["lowStock"] ?? summary["low"]);
    final rows = items.isNotEmpty ? items : low;
    bool isLow(Json r) =>
        r["low"] == true ||
        r["lowStock"] == true ||
        low.any((l) => strOf(l, ["name", "item"]) == strOf(r, ["name", "item"]));
    return Column(children: [
      summaryRows(
        context,
        title: s.t("inStock"),
        rows: rows,
        nameOf: (r) => strOf(r, ["name", "item"], "—"),
        lineOf: (r) =>
            "${fmtNum(numOf(r, ["balance", "qty", "quantity", "stock"]))} ${strOf(r, ["unit"])}"
                .trim(),
        warnOf: isLow,
        warnLabel: s.t("lowStock"),
      ),
      if (low.isNotEmpty && items.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Card(
            color: const Color(0xFFF9E8E6),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                const Icon(Icons.warning_amber_outlined, color: AppColors.red),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    "${s.t("lowStock")}: ${low.map((r) => strOf(r, ["name", "item"])).join("، ")}",
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
            ),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return ModuleScreen(
      module: "store",
      title: s.t("store"),
      onChanged: () => setState(() => _refresh++),
      fields: [
        FieldSpec("date", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        nameField("item", s.t("itemName"), namesOf(_defs), required: true),
        FieldSpec("kind", s.t("direction"),
            type: FieldType.dropdown,
            required: true,
            defaultValue: "in",
            options: [
              ("in", s.t("storeIn")),
              ("issue", s.t("storeIssue")),
              ("return", s.t("storeReturn")),
            ]),
        FieldSpec("qty", s.t("quantity"),
            type: FieldType.number, required: true),
        FieldSpec("issuedTo", s.t("issuedTo")),
        // Factory stock: where it is lying (Shan).
        FieldSpec("location", "کہاں پڑا ہے (جگہ)"),
        FieldSpec("note", s.t("note"), type: FieldType.textarea),
      ],
      titleOf: (j) =>
          "${strOf(j, ["item", "name"], "—")} — ${fmtNum(numOf(j, ["qty", "quantity"]))}",
      subtitleOf: (j) => [
        _kindLabel(context, strOf(j, ["kind", "type"])),
        strOf(j, ["issuedTo"]),
        if (strOf(j, ["location"]).isNotEmpty) "جگہ: ${strOf(j, ["location"])}",
        strOf(j, ["date"]),
        strOf(j, ["note"]),
      ].where((e) => e.trim().isNotEmpty).join("  •  "),
      extraTop: Column(children: [
        SummaryBar(module: "store", refreshKey: _refresh, builder: _summary),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            icon: const Icon(Icons.summarize_outlined),
            label: Text(s.t("storeDailyReport")),
            onPressed: () async {
              try {
                final sum = await Api.instance.dailySummary();
                await sharePlainText(strOf(sum, ["textUr"]));
              } catch (e) {
                if (context.mounted) showSnack(context, "$e");
              }
            },
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.inventory_2_outlined),
            label: Text(s.t("bardanaArrival")),
            onPressed: () => pushAppPage(context, s.t("bardanaArrival"), const KhataScreen(type: "bardanaArrival")),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.precision_manufacturing_outlined),
            label: Text(s.t("crushingPacking")),
            onPressed: () => pushAppPage(context, s.t("crushingPacking"), const PackingScreen()),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.local_shipping_outlined),
            label: Text(s.t("riceNikas")),
            onPressed: () => pushAppPage(context, s.t("bardanaNikasi"), const KhataScreen(type: "bardanaNikasi")),
          ),
        ]),
        const SizedBox(height: 10),
        // Factory sub-khatas (Shan): admin creates e.g. electrician
        // material khata inside factory stock, gives access per person
        // (permission on the custom khata). Each opens its own khata.
        Builder(builder: (context) {
          final user = AppScope.of(context).user;
          final subs = AppConfigCache.custom;
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("فیکٹری کے اندر کے کھاتے",
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final b in subs)
                    OutlinedButton.icon(
                      icon: const Icon(Icons.folder_outlined),
                      label: Text(
                          AppConfigCache.customTitle(
                                  strOf(b, ["id"]), s.isUrdu) ??
                              strOf(b, ["id"])),
                      onPressed: () => pushAppPage(
                          context,
                          AppConfigCache.customTitle(
                                  strOf(b, ["id"]), s.isUrdu) ??
                              strOf(b, ["id"]),
                          KhataScreen(type: strOf(b, ["id"]))),
                    ),
                  if (user != null && user.isAdmin)
                    FilledButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text("نیا اندرونی کھاتہ بنائیں"),
                      onPressed: () => pushAppPage(context,
                          "اندرونی کھاتہ / رسائی", const DashboardBoxesEditor()),
                    ),
                ]),
                const SizedBox(height: 10),
              ]);
        }),
        const SizedBox(height: 10),
        DefinitionsButton(
          label: s.t("storeItems"),
          module: "storeitems",
          permissionModule: "store",
          onReturn: _loadDefs,
          fields: [
            FieldSpec("name", s.t("itemName"), required: true),
            FieldSpec("unit", s.t("unit")),
            FieldSpec("opening", s.t("openingStock"), type: FieldType.number),
            FieldSpec("lowLevel", s.t("lowLevel"), type: FieldType.number),
          ],
          titleOf: (j) => strOf(j, ["name"], "—"),
          subtitleOf: (j) => [
            strOf(j, ["unit"]),
            if (numOf(j, ["opening"]) != 0)
              "${s.t("openingStock")}: ${fmtNum(numOf(j, ["opening"]))}",
            if (numOf(j, ["lowLevel"]) != 0)
              "${s.t("lowLevel")}: ${fmtNum(numOf(j, ["lowLevel"]))}",
          ].where((e) => e.trim().isNotEmpty).join("  •  "),
        ),
      ]),
    );
  }
}
