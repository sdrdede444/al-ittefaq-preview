import "package:flutter/material.dart";

import "../models.dart";
import "../widgets.dart";
import "khata.dart";

/// Labour Khata — ONE place for everything labour (Shan, fix38):
/// Khan Mahmood contractor work categories, contractors list,
/// bardana repair khata and daily mazdoori khata all live INSIDE
/// here as tabs. There are no separate contractor / bardana /
/// daily-mazdoori boxes or tabs outside on dashboard or navigation.
class LabourKhataScreen extends StatelessWidget {
  const LabourKhataScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final user = AppScope.of(context).user;
    bool canAny(List<String> m) => m.any((x) => user?.can(x) ?? false);
    final tabs = <(String, Widget)>[
      if (canAny(["labour", "contractors"]))
        (s.t("khanMahmoodWork"), const KhataScreen(type: "labour")),
      if (canAny(["bori", "labour"]))
        (s.t("bardanaRepairKhata"), const KhataScreen(type: "bardana")),
      if (canAny(["dailymazdoori", "labour"]))
        (s.t("dailyMazdooriKhata"),
            const KhataScreen(type: "dailymazdoori")),
    ];
    if (tabs.isEmpty) return Center(child: Text(s.t("labourKhata")));
    return DefaultTabController(
      length: tabs.length,
      child: Column(children: [
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: TabBar(
            isScrollable: true,
            tabs: [for (final t in tabs) Tab(text: t.$1)],
          ),
        ),
        Expanded(
          child: TabBarView(children: [for (final t in tabs) t.$2]),
        ),
      ]),
    );
  }
}
