import "package:flutter/material.dart";

import "../models.dart";
import "../widgets.dart";
import "demo_common.dart";
import "module_screen.dart";

/// مرمت رجسٹر — دو الگ صفحے (Shan): «باقی» جو چیز گئی اور واپس
/// نہیں آئی، «واپس آ گیا» جو واپس آ گئی۔ ایک گیٹ میں ساری چیزیں:
/// گیٹ نمبر خود، پارٹی، کون لے گیا، کہاں گئی، چیزیں تعداد سمیت۔
/// واپسی کا گیٹ وہی نمبر — سرور میچ چیک کرتا ہے۔
class RepairScreen extends StatelessWidget {
  const RepairScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: TabBar(tabs: [
            Tab(icon: const Icon(Icons.hourglass_top_outlined),
                text: s.t("pendingPage")),
            Tab(icon: const Icon(Icons.assignment_turned_in_outlined),
                text: s.t("returnedPage")),
          ]),
        ),
        const Expanded(
          child: TabBarView(children: [
            _RepairList(returned: false),
            _RepairList(returned: true),
          ]),
        ),
      ]),
    );
  }
}

class _RepairList extends StatelessWidget {
  const _RepairList({required this.returned});
  final bool returned;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final today = todayIso();
    bool overdue(Json r) =>
        strOf(r, ["status"]) != "returned" &&
        strOf(r, ["expectedReturn"]).isNotEmpty &&
        strOf(r, ["expectedReturn"]).compareTo(today) < 0;
    String itemsText(Json r) {
      final list = r["items"];
      if (list is List && list.isNotEmpty) {
        return list
            .map((e) => e is Map
                ? "${e["name"]} × ${fmtNum((e["qty"] as num?) ?? 0)}"
                : "$e")
            .join("، ");
      }
      return strOf(r, ["item"]);
    }

    return ModuleScreen(
      module: "repair",
      title: s.t("repair"),
      showPhoto: true,
      filter: (r) => (strOf(r, ["status"]) == "returned") == returned,
      fields: [
        FieldSpec("date", s.t("date"),
            type: FieldType.date, required: true, defaultValue: todayIso()),
        FieldSpec("itemsText", s.t("itemsList")),
        FieldSpec("item", s.t("itemName")),
        FieldSpec("qty", s.t("quantity"),
            type: FieldType.number, defaultValue: "1"),
        FieldSpec("party", s.t("party")),
        FieldSpec("takenBy", s.t("takenBy")),
        FieldSpec("destination", s.t("destination")),
        FieldSpec("reason", s.t("reason")),
        FieldSpec("expectedReturn", s.t("expectedReturn"),
            type: FieldType.date),
        FieldSpec("status", s.t("status"),
            type: FieldType.dropdown,
            defaultValue: returned ? "returned" : "pending",
            options: [
              ("pending", s.t("repairPending")),
              ("returned", s.t("repairReturned")),
            ]),
        FieldSpec("returnDate", s.t("returnDate"), type: FieldType.date),
        FieldSpec("returnNote", s.t("returnNote")),
        FieldSpec("cost", s.t("repairCost"), type: FieldType.number),
        FieldSpec("storeItem", s.t("storeItem")),
        FieldSpec("photo", s.t("photo"), type: FieldType.photo),
        FieldSpec("note", s.t("note")),
      ],
      transform: (v) {
        final text = "${v["itemsText"] ?? ""}".trim();
        if (text.isNotEmpty) {
          v["items"] = [
            for (final line in text.split("\n"))
              if (line.trim().isNotEmpty)
                {
                  "name": line.split(RegExp(r"[×x,]")).first.trim(),
                  "qty":
                      num.tryParse(line.split(RegExp(r"[×x,]")).last.trim()) ??
                          1,
                }
          ];
        }
        v.remove("itemsText");
        return v;
      },
      titleOf: (r) =>
          "${overdue(r) ? "🔴 " : ""}${s.t("gateNo")} ${fmtNum(numOf(r, ["gateNo"]))} — ${itemsText(r)}",
      subtitleOf: (r) => [
        strOf(r, ["date"]),
        strOf(r, ["party"]),
        strOf(r, ["takenBy"]),
        strOf(r, ["destination", "workshop"]),
        if (strOf(r, ["expectedReturn"]).isNotEmpty)
          "${s.t("expectedReturn")}: ${strOf(r, ["expectedReturn"])}",
        if (strOf(r, ["returnDate"]).isNotEmpty)
          "${s.t("returnDate")}: ${strOf(r, ["returnDate"])} (${s.t("returnGateNo")}: ${fmtNum(numOf(r, ["returnGateNo"]))})",
        if (numOf(r, ["cost"]) != 0)
          "${s.t("repairCost")}: ${fmtNum(numOf(r, ["cost"]))}",
      ].where((e) => e.isNotEmpty).join(" • "),
      onTapItem: (ctx, r) {
        final text = [
          "Al Ittefaq Rice Mill — ${s.t("repair")}",
          "${s.t("gateNo")}: ${fmtNum(numOf(r, ["gateNo"]))}",
          "${s.t("itemsList")}: ${itemsText(r)}",
          "${s.t("date")}: ${strOf(r, ["date"])}",
          "${s.t("party")}: ${strOf(r, ["party"])}",
          "${s.t("takenBy")}: ${strOf(r, ["takenBy"])}",
          "${s.t("destination")}: ${strOf(r, ["destination", "workshop"])}",
          "${s.t("reason")}: ${strOf(r, ["reason"])}",
          "${s.t("expectedReturn")}: ${strOf(r, ["expectedReturn"])}",
          "${s.t("status")}: ${strOf(r, ["status"]) == "returned" ? s.t("repairReturned") : s.t("repairPending")}",
          if (strOf(r, ["returnDate"]).isNotEmpty)
            "${s.t("returnDate")}: ${strOf(r, ["returnDate"])} — ${s.t("returnGateNo")}: ${fmtNum(numOf(r, ["returnGateNo"]))}",
          "${s.t("repairCost")}: ${fmtNum(numOf(r, ["cost"]))}",
          if (strOf(r, ["note"]).isNotEmpty)
            "${s.t("note")}: ${strOf(r, ["note"])}",
        ].join("\n");
        showDialog<void>(
          context: ctx,
          builder: (_) => AlertDialog(
            title: Text(s.t("repair")),
            content: SingleChildScrollView(child: Text(text)),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(s.t("close"))),
              FilledButton.icon(
                icon: const Icon(Icons.print_outlined),
                label: Text(s.t("print")),
                onPressed: () => sharePlainText(text),
              ),
            ],
          ),
        );
      },
    );
  }
}
