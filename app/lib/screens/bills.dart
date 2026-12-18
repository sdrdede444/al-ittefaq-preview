import "package:flutter/material.dart";

import "../models.dart";
import "../widgets.dart";
import "module_screen.dart";

class BillsScreen extends StatelessWidget {
  const BillsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return ModuleScreen(
      module: "bills",
      title: s.t("bills"),
      fields: [
        FieldSpec("contractorName", s.t("contractorName"), required: true),
        FieldSpec("details", s.t("details"), required: true),
        FieldSpec("amount", s.t("amount"),
            type: FieldType.number, required: true),
        FieldSpec("status", s.t("status"),
            type: FieldType.dropdown,
            defaultValue: "unpaid",
            options: [("unpaid", s.t("unpaid")), ("paid", s.t("paid"))]),
        FieldSpec("date", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        FieldSpec("note", s.t("note"), type: FieldType.textarea),
      ],
      titleOf: (j) =>
          "${strOf(j, ["contractorName", "name"], "—")} — ${fmtNum(numOf(j, ["amount"]))}",
      subtitleOf: (j) => [
        strOf(j, ["details", "title"]),
        strOf(j, ["status"]) == "paid" ? s.t("paid") : s.t("unpaid"),
        strOf(j, ["date"]),
        strOf(j, ["note"]),
      ].where((e) => e.trim().isNotEmpty).join("  •  "),
    );
  }
}
