import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "module_screen.dart";

/// Shared building blocks for the Phase 2 module screens (accounts, store,
/// labour, kitchen, maintenance, bori): summary cards on top, generic
/// entry list below, and a definitions list (accountdefs / storeitems /
/// labourers / kitchenitems / boriworkers) one tap away.

/// Fetches GET /api/<module>/summary and renders [builder] with it.
/// A failed summary (e.g. not permitted) simply shows nothing — the
/// entry list below still works and surfaces its own errors.
/// Bump [refreshKey] from the parent after entries change.
class SummaryBar extends StatelessWidget {
  const SummaryBar({
    super.key,
    required this.module,
    required this.builder,
    this.refreshKey = 0,
  });
  final String module;
  final Widget Function(BuildContext, Json) builder;
  final int refreshKey;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Json>(
      key: ValueKey("$module-$refreshKey"),
      future: Api.instance.moduleSummary(module),
      builder: (context, snap) {
        if (!snap.hasData) return const SizedBox.shrink();
        final child = builder(context, snap.data!);
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: child,
        );
      },
    );
  }
}

/// First present numeric value among [keys] in a summary, or null.
num? pickNum(Json j, List<String> keys) {
  for (final k in keys) {
    final v = j[k];
    if (v is num) return v;
    final parsed = num.tryParse("${v ?? ""}");
    if (parsed != null) return parsed;
  }
  return null;
}

/// (label, value) stats for whichever of [specs] the summary provides.
/// Spec: (candidate keys, i18n label key).
List<(String, String)> summaryStats(
    BuildContext context, Json summary, List<(List<String>, String)> specs) {
  final s = AppScope.of(context).s;
  return [
    for (final (keys, labelKey) in specs)
      if (pickNum(summary, keys) != null)
        (s.t(labelKey), fmtNum(pickNum(summary, keys)!)),
  ];
}

/// today/previous/total section of a summary under any of [keys]:
/// either a nested map or flat todayX/previousX/totalX numbers.
Json tripleOf(Json summary, List<String> keys, [String suffix = ""]) {
  final nested = sectionOf(summary, keys);
  if (nested.isNotEmpty) return nested;
  final cap = suffix.isEmpty
      ? ""
      : "${suffix[0].toUpperCase()}${suffix.substring(1)}";
  final out = <String, dynamic>{};
  for (final k in ["today", "previous", "total"]) {
    final v = pickNum(summary, ["$k$cap", "${k}_$suffix"]);
    if (v != null) out[k] = v;
  }
  return out;
}

/// Rows card for a summary list (balances per account, stock per item,
/// earnings per worker...). [lineOf] renders each row's right-hand text;
/// rows flagged by [warnOf] get a red low-stock style chip.
Widget summaryRows(
  BuildContext context, {
  required String title,
  required List<Json> rows,
  required String Function(Json) nameOf,
  required String Function(Json) lineOf,
  bool Function(Json)? warnOf,
  String? warnLabel,
}) {
  if (rows.isEmpty) return const SizedBox.shrink();
  return Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title,
            style: const TextStyle(
                color: AppColors.muted, fontWeight: FontWeight.w700)),
        for (final r in rows) ...[
          const Divider(height: 18),
          Row(children: [
            Expanded(
              child: Text(nameOf(r),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800)),
            ),
            if (warnOf?.call(r) ?? false)
              Chip(
                label: Text(warnLabel ?? "",
                    style: const TextStyle(color: Colors.white, fontSize: 12)),
                backgroundColor: AppColors.red,
                visualDensity: VisualDensity.compact,
              ),
            const SizedBox(width: 8),
            Text(lineOf(r),
                style: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w900)),
          ]),
        ],
      ]),
    ),
  );
}

/// Form field choosing a name from a definitions list; falls back to free
/// text while the list is empty/unavailable so entry is never blocked.
FieldSpec nameField(String name, String label, List<String> options,
    {bool required = false, String? defaultValue}) {
  final unique = options.where((o) => o.trim().isNotEmpty).toSet().toList()
    ..sort();
  if (unique.isEmpty) {
    return FieldSpec(name, label,
        required: required, defaultValue: defaultValue);
  }
  return FieldSpec(name, label,
      type: FieldType.dropdown,
      required: required,
      defaultValue: defaultValue,
      options: [for (final o in unique) (o, o)]);
}

/// Button row opening a definitions list page (its own CRUD screen,
/// gated on the parent module's action permissions).
class DefinitionsButton extends StatelessWidget {
  const DefinitionsButton({
    super.key,
    required this.label,
    required this.module,
    required this.permissionModule,
    required this.fields,
    required this.titleOf,
    required this.subtitleOf,
    this.onReturn,
  });
  final String label;
  final String module;
  final String permissionModule;
  final List<FieldSpec> fields;
  final String Function(Json) titleOf;
  final String Function(Json) subtitleOf;
  final VoidCallback? onReturn;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: OutlinedButton.icon(
        icon: const Icon(Icons.list_alt_outlined, size: 18),
        label: Text(label),
        onPressed: () async {
          await pushAppPage(
            context,
            label,
            ModuleScreen(
              module: module,
              permissionModule: permissionModule,
              title: label,
              fields: fields,
              titleOf: titleOf,
              subtitleOf: subtitleOf,
            ),
          );
          onReturn?.call();
        },
      ),
    );
  }
}

/// Load a definitions list best-effort (empty when not permitted/offline).
Future<List<Json>> loadDefs(String module) async {
  try {
    return await Api.instance.list(module);
  } catch (_) {
    return const [];
  }
}

List<String> namesOf(List<Json> defs) =>
    [for (final d in defs) strOf(d, ["name", "item", "title"])];
