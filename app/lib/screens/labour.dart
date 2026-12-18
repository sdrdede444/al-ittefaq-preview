import "package:flutter/material.dart";

import "../models.dart";
import "../widgets.dart";
import "generic_screens.dart";
import "module_screen.dart";

/// Labour: daily attendance / wage / advance / piece-work entries, with
/// earning summary (today / previous / total, advances, balance) on top.
/// A linked labourer sees his own earning view from /api/labour/summary.
/// Labourer definitions (labourers) live one tap away.
class LabourScreen extends StatefulWidget {
  const LabourScreen({super.key, this.workType});

  /// Dashboard boxes open labour pre-filtered: unloading = paddy,
  /// processing = rice, bori = bardana. Null = all labour.
  final String? workType;
  @override
  State<LabourScreen> createState() => _LabourScreenState();
}

class _LabourScreenState extends State<LabourScreen> {
  List<Json> _defs = const [];
  int _refresh = 0;

  @override
  void initState() {
    super.initState();
    _loadDefs();
  }

  Future<void> _loadDefs() async {
    final defs = await loadDefs("labourers");
    if (mounted) setState(() => _defs = defs);
  }

  Json _transform(Json values) {
    final out = Map<String, dynamic>.of(values);
    if (widget.workType != null) out["workType"] = widget.workType;
    // Form dropdown sends "present"/"absent"; the API wants a boolean.
    out["present"] = values["present"] != "absent";
    final name = "${values["labourer"] ?? ""}";
    for (final d in _defs) {
      if (strOf(d, ["name"]) == name) {
        out["labourerId"] = d["id"];
        if ("${out["contractor"] ?? ""}".isEmpty) {
          out["contractor"] = strOf(d, ["contractor"]);
        }
        break;
      }
    }
    // Piece-work amount when left blank: qty x rate.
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
    final own = user?.linkedType == "labour";
    final earning = tripleOf(summary, ["earning", "earnings", "amount"], "earning");
    final perLabourer =
        jsonListOf(summary["labourers"] ?? summary["perLabourer"] ?? summary["workers"]);
    final stats = summaryStats(context, summary, [
      (["presentToday", "present"], "presentToday"),
      (["advances", "advance", "totalAdvance"], "advances"),
      (["balance"], "balance"),
    ]);
    return Column(children: [
      if (earning.isNotEmpty) ...[
        TripleCard(
            label: own ? s.t("myEarning") : s.t("earning"), values: earning),
        const SizedBox(height: 12),
      ],
      if (stats.isNotEmpty) ...[
        StatGrid(stats: stats),
        const SizedBox(height: 12),
      ],
      summaryRows(
        context,
        title: s.t("labourers"),
        rows: perLabourer,
        nameOf: (r) => strOf(r, ["labourer", "name"], "—"),
        lineOf: (r) =>
            "${s.t("earning")}: ${fmtNum(numOf(r, ["earning", "amount", "total"]))}"
            "  •  ${s.t("balance")}: ${fmtNum(numOf(r, ["balance"]))}",
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return ModuleScreen(
      module: "labour",
      title: widget.workType == null
          ? s.t("labour")
          : "${s.t("labour")} — ${s.workType(widget.workType!)}",
      filter: widget.workType == null
          ? null
          : (j) => strOf(j, ["workType"]) == widget.workType,
      onChanged: () => setState(() => _refresh++),
      transform: _transform,
      fields: [
        FieldSpec("date", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        nameField("labourer", s.t("labourerName"), namesOf(_defs),
            required: true),
        FieldSpec("contractor", s.t("contractorName")),
        FieldSpec("present", s.t("attendance"),
            type: FieldType.dropdown,
            defaultValue: "present",
            options: [("present", s.t("present")), ("absent", s.t("absent"))]),
        FieldSpec("wage", s.t("wage"), type: FieldType.number),
        FieldSpec("advance", s.t("advance"), type: FieldType.number),
        FieldSpec("workType", s.t("workType"),
            type: FieldType.dropdown,
            defaultValue: widget.workType,
            options: [
              for (final t in workTypeNames) (t, s.workType(t)),
            ]),
        FieldSpec("qty", "${s.t("quantity")} (${s.t("bags")})",
            type: FieldType.number),
        FieldSpec("rate", s.t("ratePerBag"), type: FieldType.number),
        FieldSpec("amount", s.t("amount"), type: FieldType.number),
      ],
      titleOf: (j) => strOf(j, ["labourer", "name"], "—"),
      subtitleOf: (j) => [
        j["present"] == false ? s.t("absent") : s.t("present"),
        strOf(j, ["contractor"]),
        if (strOf(j, ["workType"]).isNotEmpty) s.workType(strOf(j, ["workType"])),
        if (numOf(j, ["qty"]) != 0)
          "${fmtNum(numOf(j, ["qty"]))} ${s.t("bags")}",
        if (numOf(j, ["wage"]) != 0)
          "${s.t("wage")}: ${fmtNum(numOf(j, ["wage"]))}",
        if (numOf(j, ["advance"]) != 0)
          "${s.t("advance")}: ${fmtNum(numOf(j, ["advance"]))}",
        if (numOf(j, ["amount"]) != 0)
          "${s.t("amount")}: ${fmtNum(numOf(j, ["amount"]))}",
        strOf(j, ["date"]),
      ].where((e) => e.trim().isNotEmpty).join("  •  "),
      extraTop: Column(children: [
        SummaryBar(module: "labour", refreshKey: _refresh, builder: _summary),
        DefinitionsButton(
          label: s.t("labourers"),
          module: "labourers",
          permissionModule: "labour",
          onReturn: _loadDefs,
          fields: [
            FieldSpec("name", s.t("labourerName"), required: true),
            FieldSpec("contractor", s.t("contractorName")),
            FieldSpec("phone", s.t("phone")),
            FieldSpec("rate", s.t("ratePerBag"), type: FieldType.number),
            FieldSpec("workType", s.t("workType"),
                type: FieldType.dropdown,
                options: [
                  for (final t in workTypeNames) (t, s.workType(t)),
                ]),
            FieldSpec("username", s.t("username")),
          ],
          titleOf: (j) => strOf(j, ["name"], "—"),
          subtitleOf: (j) => [
            strOf(j, ["contractor"]),
            strOf(j, ["phone"]),
            if (numOf(j, ["rate"]) != 0)
              "${s.t("ratePerBag")}: ${fmtNum(numOf(j, ["rate"]))}",
            if (strOf(j, ["username"]).isNotEmpty) "@${strOf(j, ["username"])}",
          ].where((e) => e.trim().isNotEmpty).join("  •  "),
        ),
      ]),
    );
  }
}
