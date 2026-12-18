import "package:flutter/material.dart";

import "../models.dart";
import "../widgets.dart";
import "generic_screens.dart";
import "module_screen.dart";

/// Kitchen: ration received, expenses and meals served, with today's
/// meals and expense summary on top. Item definitions (kitchenitems)
/// live one tap away.
class KitchenScreen extends StatefulWidget {
  const KitchenScreen({super.key});
  @override
  State<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends State<KitchenScreen> {
  List<Json> _defs = const [];
  int _refresh = 0;

  @override
  void initState() {
    super.initState();
    _loadDefs();
  }

  Future<void> _loadDefs() async {
    final defs = await loadDefs("kitchenitems");
    if (mounted) setState(() => _defs = defs);
  }

  String _kindLabel(BuildContext context, String kind) {
    final s = AppScope.of(context).s;
    return s.t(switch (kind) {
      "expense" => "expense",
      "meal" => "meal",
      _ => "ration",
    });
  }

  Widget _summary(BuildContext context, Json summary) {
    final s = AppScope.of(context).s;
    final expense = tripleOf(summary, ["expense", "expenses"], "expense");
    final meals = tripleOf(summary, ["meals"], "meals");
    final stats = summaryStats(context, summary, [
      (["mealsToday"], "mealsToday"),
      (["totalExpense", "expenseTotal"], "kitchenExpense"),
      (["totalMeals"], "meals"),
    ]);
    return Column(children: [
      if (meals.isNotEmpty) ...[
        TripleCard(label: s.t("meals"), values: meals),
        const SizedBox(height: 12),
      ],
      if (expense.isNotEmpty) ...[
        TripleCard(label: s.t("kitchenExpense"), values: expense),
        const SizedBox(height: 12),
      ],
      if (stats.isNotEmpty) StatGrid(stats: stats),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return ModuleScreen(
      module: "kitchen",
      title: s.t("kitchen"),
      onChanged: () => setState(() => _refresh++),
      fields: [
        FieldSpec("date", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        nameField("item", s.t("itemName"), namesOf(_defs)),
        FieldSpec("kind", s.t("dataType"),
            type: FieldType.dropdown,
            required: true,
            defaultValue: "ration",
            options: [
              ("ration", s.t("ration")),
              ("expense", s.t("expense")),
              ("meal", s.t("meal")),
            ]),
        FieldSpec("qty", s.t("quantity"), type: FieldType.number),
        FieldSpec("amount", s.t("amount"), type: FieldType.number),
        FieldSpec("meals", s.t("meals"), type: FieldType.number),
        FieldSpec("note", s.t("note"), type: FieldType.textarea),
      ],
      titleOf: (j) =>
          "${strOf(j, ["item", "name"], _kindLabel(context, strOf(j, ["kind"])))} — ${_kindLabel(context, strOf(j, ["kind"]))}",
      subtitleOf: (j) => [
        if (numOf(j, ["qty"]) != 0)
          "${s.t("quantity")}: ${fmtNum(numOf(j, ["qty"]))}",
        if (numOf(j, ["amount"]) != 0)
          "${s.t("amount")}: ${fmtNum(numOf(j, ["amount"]))}",
        if (numOf(j, ["meals"]) != 0)
          "${s.t("meals")}: ${fmtNum(numOf(j, ["meals"]))}",
        strOf(j, ["date"]),
        strOf(j, ["note"]),
      ].where((e) => e.trim().isNotEmpty).join("  •  "),
      extraTop: Column(children: [
        SummaryBar(module: "kitchen", refreshKey: _refresh, builder: _summary),
        DefinitionsButton(
          label: s.t("kitchenItems"),
          module: "kitchenitems",
          permissionModule: "kitchen",
          onReturn: _loadDefs,
          fields: [
            FieldSpec("name", s.t("itemName"), required: true),
            FieldSpec("unit", s.t("unit")),
          ],
          titleOf: (j) => strOf(j, ["name"], "—"),
          subtitleOf: (j) => strOf(j, ["unit"]),
        ),
      ]),
    );
  }
}
