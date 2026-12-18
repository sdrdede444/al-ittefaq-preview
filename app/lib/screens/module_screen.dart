import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Generic permission-gated list + form screen for a CRUD module.
/// Buttons follow the action permissions of [permissionModule] (defaults
/// to [module]; sub-collections like accountdefs gate on "accounts"):
/// add -> new entry, edit -> pencil, delete -> bin. [canCreate] adds an
/// extra create allowance for request-style flows. The server enforces
/// the same rules.
class ModuleScreen extends StatefulWidget {
  const ModuleScreen({
    super.key,
    required this.module,
    required this.title,
    required this.fields,
    required this.titleOf,
    required this.subtitleOf,
    this.filter,
    this.canCreate = false,
    this.createLabel,
    this.onCreate,
    this.extraTop,
    this.onTapItem,
    this.showPhoto = false,
    this.permissionModule,
    this.transform,
    this.canEditItem,
    this.onChanged,
  });

  final String module;
  final String title;
  final List<FieldSpec> fields;
  final String Function(Json) titleOf;
  final String Function(Json) subtitleOf;
  final bool Function(Json)? filter;
  final bool canCreate;
  final String? createLabel;

  /// Custom create flow (e.g. contractor request). Return true if saved.
  final Future<bool> Function(BuildContext)? onCreate;
  final Widget? extraTop;
  final void Function(BuildContext, Json)? onTapItem;
  final bool showPhoto;

  /// Module whose action permissions gate the buttons (see class doc).
  final String? permissionModule;

  /// Last-mile value conversion before save (e.g. present -> bool,
  /// name -> linked id, amount = qty x rate).
  final Json Function(Json values)? transform;

  /// Per-row edit/delete veto (e.g. own share rows are read-only).
  final bool Function(Json item)? canEditItem;

  /// Called after a successful create/edit/delete (summary refresh).
  final VoidCallback? onChanged;

  String get permModule => permissionModule ?? module;

  @override
  State<ModuleScreen> createState() => _ModuleScreenState();
}

class _ModuleScreenState extends State<ModuleScreen> {
  late Future<List<Json>> _future;
  String _query = "";

  @override
  void initState() {
    super.initState();
    _future = Api.instance.list(widget.module);
  }

  void _reload() => setState(() => _future = Api.instance.list(widget.module));

  Future<void> _create() async {
    final s = AppScope.of(context).s;
    if (widget.onCreate != null) {
      if (await widget.onCreate!(context) && mounted) _reload();
      return;
    }
    final values = await showRecordForm(context,
        title: "${s.t("newEntry").replaceAll("+ ", "")} — ${widget.title}",
        fields: widget.fields,
        showNotifyOwners: true);
    if (values == null || !mounted) return;
    try {
      await Api.instance
          .create(widget.module, widget.transform?.call(values) ?? values);
      widget.onChanged?.call();
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _edit(Json item) async {
    final s = AppScope.of(context).s;
    final values = await showRecordForm(context,
        title: "${s.t("edit")} — ${widget.title}",
        fields: widget.fields,
        initial: item,
        showNotifyOwners: true);
    if (values == null || !mounted) return;
    try {
      await Api.instance.update(widget.module, "${item["id"]}",
          widget.transform?.call(values) ?? values);
      widget.onChanged?.call();
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _delete(Json item) async {
    final s = AppScope.of(context).s;
    if (!await confirmDialog(context, s.t("confirmDelete")) || !mounted) return;
    try {
      await Api.instance.remove(widget.module, "${item["id"]}");
      widget.onChanged?.call();
      if (mounted) {
        showSnack(context, s.t("deleted"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user;
    final canAdd =
        widget.canCreate || (user?.can(widget.permModule, "add") ?? false);
    final canEdit = user?.can(widget.permModule, "edit") ?? false;
    final canDelete = user?.can(widget.permModule, "delete") ?? false;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Row(children: [
          Expanded(
            child: TextField(
              decoration: InputDecoration(
                hintText: s.t("search"),
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
          if (canAdd) ...[
            const SizedBox(width: 10),
            NewEntryButton(onPressed: _create, label: widget.createLabel),
          ],
        ]),
      ),
      if (widget.extraTop != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: widget.extraTop!,
        ),
      Expanded(
        child: FutureBuilder<List<Json>>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: ErrorRetry(error: snap.error!, onRetry: _reload),
              );
            }
            var items = snap.data ?? const <Json>[];
            if (widget.filter != null) items = items.where(widget.filter!).toList();
            if (_query.isNotEmpty) {
              items = items
                  .where((j) =>
                      "${widget.titleOf(j)} ${widget.subtitleOf(j)}"
                          .contains(_query))
                  .toList();
            }
            if (items.isEmpty) {
              return const Padding(
                  padding: EdgeInsets.all(16), child: EmptyState());
            }
            return RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final item = items[i];
                  return Card(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: widget.onTapItem == null
                          ? null
                          : () => widget.onTapItem!(context, item),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Expanded(
                                  child: Text(widget.titleOf(item),
                                      style: const TextStyle(
                                          fontSize: 19,
                                          fontWeight: FontWeight.w800)),
                                ),
                                if (item["_pending"] == true)
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    avatar: const Icon(
                                        Icons.schedule_outlined,
                                        size: 16),
                                    label: Text(
                                        AppScope.of(context)
                                            .s
                                            .t("pendingMark"),
                                        style:
                                            const TextStyle(fontSize: 12)),
                                  ),
                                if (item["_pending"] != true &&
                                    (canEdit || canDelete) &&
                                    (widget.canEditItem?.call(item) ??
                                        true)) ...[
                                  if (canEdit)
                                    IconButton(
                                      icon: const Icon(Icons.edit_outlined,
                                          color: AppColors.green),
                                      onPressed: () => _edit(item),
                                    ),
                                  if (canDelete)
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline,
                                          color: AppColors.red),
                                      onPressed: () => _delete(item),
                                    ),
                                ],
                              ]),
                              Text(widget.subtitleOf(item),
                                  style: const TextStyle(
                                      color: AppColors.muted, height: 1.7)),
                              if (widget.showPhoto &&
                                  strOf(item, ["photo", "image"]).isNotEmpty) ...[
                                const SizedBox(height: 10),
                                dataUriImage(strOf(item, ["photo", "image"])),
                              ],
                            ]),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    ]);
  }
}
