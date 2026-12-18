import "package:flutter/material.dart";

import "../models.dart";
import "../widgets.dart";
import "demo_common.dart";
import "module_screen.dart";

/// ادھار رجسٹر (Shan): کون کیا ادھار لے گیا — چیز یا رقم، کب
/// واپس آئے گا۔ دو الگ صفحے: «باقی» اور «واپس آ گیا»۔ گیٹ نمبر
/// خود بنتا ہے، واپسی کا گیٹ وہی نمبر۔ اونر کو دکھانا ایڈمن کے
/// اختیار میں ہے (ترتیب میں سوئچ، سرور پر نافذ)۔
class UdhaarScreen extends StatelessWidget {
  const UdhaarScreen({super.key});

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
            _UdhaarList(returned: false),
            _UdhaarList(returned: true),
          ]),
        ),
      ]),
    );
  }
}

class _UdhaarList extends StatelessWidget {
  const _UdhaarList({required this.returned});
  final bool returned;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final today = todayIso();
    bool overdue(Json r) =>
        strOf(r, ["status"]) != "returned" &&
        strOf(r, ["expectedReturn"]).isNotEmpty &&
        strOf(r, ["expectedReturn"]).compareTo(today) < 0;
    return ModuleScreen(
      module: "udhaar",
      title: s.t("udhaar"),
      showPhoto: true,
      filter: (r) => (strOf(r, ["status"]) == "returned") == returned,
      fields: [
        FieldSpec("date", s.t("date"),
            type: FieldType.date, required: true, defaultValue: todayIso()),
        FieldSpec("person", s.t("udhaarPerson"), required: true),
        FieldSpec("mobile", s.t("mobile")),
        FieldSpec("kind", s.t("udhaarKind"),
            type: FieldType.dropdown,
            defaultValue: "thing",
            options: [
              ("thing", s.t("udhaarThing")),
              ("money", s.t("udhaarMoney")),
            ]),
        FieldSpec("item", s.t("itemName")),
        FieldSpec("qty", s.t("quantity"),
            type: FieldType.number, defaultValue: "1"),
        FieldSpec("amount", s.t("amount"), type: FieldType.number),
        FieldSpec("destination", s.t("destination")),
        FieldSpec("expectedReturn", s.t("expectedReturn"),
            type: FieldType.date),
        FieldSpec("status", s.t("status"),
            type: FieldType.dropdown,
            defaultValue: returned ? "returned" : "pending",
            options: [
              ("pending", s.t("udhaarPending")),
              ("returned", s.t("udhaarReturned")),
            ]),
        FieldSpec("returnDate", s.t("returnDate"), type: FieldType.date),
        FieldSpec("returnNote", s.t("returnNote")),
        FieldSpec("photo", s.t("photo"), type: FieldType.photo),
        FieldSpec("note", s.t("note")),
      ],
      titleOf: (r) =>
          "${overdue(r) ? "🔴 " : ""}${s.t("gateNo")} ${fmtNum(numOf(r, ["gateNo"]))} — ${strOf(r, ["person"])}${strOf(r, ["item"]).isNotEmpty ? " — ${strOf(r, ["item"])}" : ""}",
      subtitleOf: (r) => [
        strOf(r, ["date"]),
        if (numOf(r, ["qty"]) != 0)
          "${s.t("quantity")}: ${fmtNum(numOf(r, ["qty"]))}",
        if (numOf(r, ["amount"]) != 0)
          "${s.t("amount")}: ${fmtNum(numOf(r, ["amount"]))}",
        strOf(r, ["destination"]),
        if (strOf(r, ["expectedReturn"]).isNotEmpty)
          "${s.t("expectedReturn")}: ${strOf(r, ["expectedReturn"])}",
        if (strOf(r, ["returnDate"]).isNotEmpty)
          "${s.t("returnDate")}: ${strOf(r, ["returnDate"])} (${s.t("returnGateNo")}: ${fmtNum(numOf(r, ["returnGateNo"]))})",
      ].where((e) => e.isNotEmpty).join(" • "),
      onTapItem: (ctx, r) {
        final text = [
          "Al Ittefaq Rice Mill — ${s.t("udhaar")}",
          "${s.t("gateNo")}: ${fmtNum(numOf(r, ["gateNo"]))}",
          "${s.t("udhaarPerson")}: ${strOf(r, ["person"])}",
          if (strOf(r, ["item"]).isNotEmpty)
            "${s.t("itemName")}: ${strOf(r, ["item"])} × ${fmtNum(numOf(r, ["qty"]))}",
          if (numOf(r, ["amount"]) != 0)
            "${s.t("amount")}: ${fmtNum(numOf(r, ["amount"]))}",
          "${s.t("date")}: ${strOf(r, ["date"])}",
          "${s.t("expectedReturn")}: ${strOf(r, ["expectedReturn"])}",
          "${s.t("status")}: ${strOf(r, ["status"]) == "returned" ? s.t("udhaarReturned") : s.t("udhaarPending")}",
          if (strOf(r, ["returnDate"]).isNotEmpty)
            "${s.t("returnDate")}: ${strOf(r, ["returnDate"])} — ${s.t("returnGateNo")}: ${fmtNum(numOf(r, ["returnGateNo"]))}",
          if (strOf(r, ["note"]).isNotEmpty)
            "${s.t("note")}: ${strOf(r, ["note"])}",
        ].join("\n");
        showDialog<void>(
          context: ctx,
          builder: (_) => AlertDialog(
            title: Text(s.t("udhaar")),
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
