import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, this.onRead});
  final VoidCallback? onRead;
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late Future<List<Json>> _future = Api.instance.notifications();

  void _reload() => setState(() => _future = Api.instance.notifications());

  Future<void> _readAll() async {
    try {
      await Api.instance.readAllNotifications();
      widget.onRead?.call();
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FutureBuilder<List<Json>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Padding(
              padding: const EdgeInsets.all(16),
              child: ErrorRetry(error: snap.error!, onRetry: _reload));
        }
        final items = snap.data ?? const <Json>[];
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton.icon(
                onPressed: items.isEmpty ? null : _readAll,
                icon: const Icon(Icons.done_all),
                label: Text(s.t("markAllRead")),
              ),
            ),
            const SizedBox(height: 12),
            if (items.isEmpty)
              EmptyState(message: s.t("noNotifications")),
            for (final n in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  color: n["read"] == true ? null : AppColors.mint,
                  child: ListTile(
                    leading: const Icon(Icons.notifications_outlined,
                        color: AppColors.green),
                    title: Text(
                        strOf(n, ["title", "text", "message"], "—"),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text([
                      strOf(n, ["body", "details"]),
                      strOf(n, ["createdAt", "date"]),
                    ].where((e) => e.isNotEmpty).join("\n")),
                    trailing: n["read"] == true
                        ? null
                        : Chip(label: Text(s.t("newBadge"))),
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }
}
