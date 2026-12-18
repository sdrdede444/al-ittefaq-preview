import "package:flutter/material.dart";

import "../models.dart";
import "../widgets.dart";
import "generic_screens.dart";
import "module_screen.dart";

/// Bori (bag) repair: repaired bags per worker at their rate, with
/// today / previous / total and balance on top. A linked bori worker
/// sees his own repair view from /api/bori/summary. Worker definitions
/// (boriworkers) live one tap away.
class BoriScreen extends StatefulWidget {
  const BoriScreen({super.key});
  @override
  State<BoriScreen> createState() => _BoriScreenState();
}

class _BoriScreenState extends State<BoriScreen> {
  List<Json> _defs = const [];
  int _refresh = 0;

  @override
  void initState() {
    super.initState();
    _loadDefs();
  }

  Future<void> _loadDefs() async {
    final defs = await loadDefs("boriworkers");
    if (mounted) setState(() => _defs = defs);
  }

  Json _transform(Json values) {
    final out = Map<String, dynamic>.of(values);
    final name = "${values["worker"] ?? ""}";
    for (final d in _defs) {
      if (strOf(d, ["name"]) == name) {
        out["workerId"] = d["id"];
        if (numOf(out, ["rate"]) == 0) out["rate"] = numOf(d, ["rate"]);
        break;
      }
    }
    final qty = numOf(out, ["qty"]);
    final rate = numOf(out, ["rate"]);
    if (numOf(out, ["amount"]) == 0 && qty != 0 && rate != 0) {
      out["amount"] = qty * rate;
    }
    return out;
  }

  Widget _summary(BuildContext context, Json summary) {
    final s = AppScope.of(context).s;
    final user = AppScope.of(context).user;
    final own = user?.linkedType == "bori";
    final qty = tripleOf(summary, ["qty", "bags", "repaired"], "qty");
    final amount = tripleOf(summary, ["amount", "earning", "earnings"], "amount");
    final perWorker =
        jsonListOf(summary["workers"] ?? summary["perWorker"] ?? summary["boriworkers"]);
    final stats = summaryStats(context, summary, [
      (["balance"], "balance"),
      (["advances", "advance"], "advances"),
    ]);
    return Column(children: [
      if (qty.isNotEmpty) ...[
        TripleCard(
            label: own ? s.t("myRepairWork") : s.t("repairedBags"),
            values: qty,
            unit: s.t("bags")),
        const SizedBox(height: 12),
      ],
      if (amount.isNotEmpty) ...[
        TripleCard(label: s.t("earning"), values: amount),
        const SizedBox(height: 12),
      ],
      if (stats.isNotEmpty) ...[
        StatGrid(stats: stats),
        const SizedBox(height: 12),
      ],
      summaryRows(
        context,
        title: s.t("boriWorkers"),
        rows: perWorker,
        nameOf: (r) => strOf(r, ["worker", "name"], "—"),
        lineOf: (r) =>
            "${fmtNum(numOf(r, ["qty", "total", "bags"]))} ${s.t("bags")}"
            "  •  ${fmtNum(numOf(r, ["amount", "earning"]))}",
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return ModuleScreen(
      module: "bori",
      title: s.t("bori"),
      onChanged: () => setState(() => _refresh++),
      transform: _transform,
      fields: [
        FieldSpec("date", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        nameField("worker", s.t("workerName"), namesOf(_defs),
            required: true),
        FieldSpec("qty", s.t("repairedBags"),
            type: FieldType.number, required: true),
        FieldSpec("rate", s.t("ratePerBag"), type: FieldType.number),
        FieldSpec("amount", s.t("amount"), type: FieldType.number),
      ],
      titleOf: (j) => strOf(j, ["worker", "name"], "—"),
      subtitleOf: (j) => [
        "${fmtNum(numOf(j, ["qty", "quantity"]))} ${s.t("bags")}",
        if (numOf(j, ["rate"]) != 0)
          "${s.t("ratePerBag")}: ${fmtNum(numOf(j, ["rate"]))}",
        if (numOf(j, ["amount"]) != 0)
          "${s.t("amount")}: ${fmtNum(numOf(j, ["amount"]))}",
        strOf(j, ["date"]),
      ].where((e) => e.trim().isNotEmpty).join("  •  "),
      extraTop: Column(children: [
        SummaryBar(module: "bori", refreshKey: _refresh, builder: _summary),
        DefinitionsButton(
          label: s.t("boriWorkers"),
          module: "boriworkers",
          permissionModule: "bori",
          onReturn: _loadDefs,
          fields: [
            FieldSpec("name", s.t("workerName"), required: true),
            FieldSpec("group", s.t("group")),
            FieldSpec("rate", s.t("ratePerBag"), type: FieldType.number),
            FieldSpec("username", s.t("username")),
          ],
          titleOf: (j) => strOf(j, ["name"], "—"),
          subtitleOf: (j) => [
            strOf(j, ["group"]),
            if (numOf(j, ["rate"]) != 0)
              "${s.t("ratePerBag")}: ${fmtNum(numOf(j, ["rate"]))}",
            if (strOf(j, ["username"]).isNotEmpty) "@${strOf(j, ["username"])}",
          ].where((e) => e.trim().isNotEmpty).join("  •  "),
        ),
      ]),
    );
  }
}
