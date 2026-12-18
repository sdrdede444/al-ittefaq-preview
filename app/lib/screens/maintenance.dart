import "package:flutter/material.dart";

import "../models.dart";
import "../widgets.dart";
import "generic_screens.dart";
import "module_screen.dart";

/// Maintenance: fault reports with pending / in-progress / done status,
/// assigned person, parts and cost. Pending count and total cost on top.
class MaintenanceScreen extends StatefulWidget {
  const MaintenanceScreen({super.key});
  @override
  State<MaintenanceScreen> createState() => _MaintenanceScreenState();
}

class _MaintenanceScreenState extends State<MaintenanceScreen> {
  int _refresh = 0;

  String _statusLabel(BuildContext context, String status) {
    final s = AppScope.of(context).s;
    return s.t(switch (status) {
      "in_progress" => "faultInProgress",
      "done" => "faultDone",
      _ => "faultPending",
    });
  }

  Widget _summary(BuildContext context, Json summary) {
    final byStatus = sectionOf(summary, ["byStatus", "status"]);
    final merged = {...summary, ...byStatus};
    final stats = summaryStats(context, merged, [
      (["pending"], "pendingFaults"),
      (["in_progress", "inProgress"], "faultInProgress"),
      (["done"], "faultDone"),
      (["totalCost", "cost"], "totalCost"),
    ]);
    return StatGrid(stats: stats);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return ModuleScreen(
      module: "maintenance",
      title: s.t("maintenance"),
      onChanged: () => setState(() => _refresh++),
      fields: [
        FieldSpec("date", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        FieldSpec("location", s.t("location"), required: true),
        FieldSpec("problem", s.t("problem"),
            type: FieldType.textarea, required: true),
        FieldSpec("status", s.t("status"),
            type: FieldType.dropdown,
            defaultValue: "pending",
            options: [
              ("pending", s.t("faultPending")),
              ("in_progress", s.t("faultInProgress")),
              ("done", s.t("faultDone")),
            ]),
        FieldSpec("assignedTo", s.t("assignedTo")),
        FieldSpec("cost", s.t("cost"), type: FieldType.number),
        FieldSpec("parts", s.t("parts")),
        FieldSpec("note", s.t("note"), type: FieldType.textarea),
      ],
      titleOf: (j) =>
          "${strOf(j, ["location", "name"], "—")} — ${_statusLabel(context, strOf(j, ["status"], "pending"))}",
      subtitleOf: (j) => [
        strOf(j, ["problem"]),
        strOf(j, ["assignedTo"]),
        if (numOf(j, ["cost"]) != 0)
          "${s.t("cost")}: ${fmtNum(numOf(j, ["cost"]))}",
        strOf(j, ["parts"]),
        strOf(j, ["date"]),
        strOf(j, ["note"]),
      ].where((e) => e.trim().isNotEmpty).join("  •  "),
      extraTop: SummaryBar(
          module: "maintenance", refreshKey: _refresh, builder: _summary),
    );
  }
}
