import "package:flutter/material.dart";
import "package:url_launcher/url_launcher.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Contacts box: every company worker's mobile number in one place.
/// Search by name / number / department; tap Call or WhatsApp to reach
/// the person. View/add/edit/delete follow the contacts ticks.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});
  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  late Future<List<Json>> _future = _load();
  final _search = TextEditingController();
  String _query = "";

  Future<List<Json>> _load() async {
    final rows = await Api.instance.list("contacts");
    rows.sort((a, b) => strOf(a, ["name"]).compareTo(strOf(b, ["name"])));
    return rows;
  }

  void _reload() => setState(() => _future = _load());

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Digits only, Pakistani local 03xx… -> international 923xx… for wa.me.
  static String _intlDigits(String mobile) {
    var d = mobile.replaceAll(RegExp(r"[^0-9]"), "");
    if (d.startsWith("00")) d = d.substring(2);
    if (d.startsWith("0")) d = "92${d.substring(1)}";
    return d;
  }

  Future<void> _open(Uri uri) async {
    final s = AppScope.of(context).s;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) showSnack(context, s.t("cannotOpenLink"));
    } catch (_) {
      if (mounted) showSnack(context, s.t("cannotOpenLink"));
    }
  }

  Future<void> _call(String mobile) =>
      _open(Uri(scheme: "tel", path: mobile.replaceAll(" ", "")));

  Future<void> _whatsapp(String mobile) =>
      _open(Uri.parse("https://wa.me/${_intlDigits(mobile)}"));

  Future<void> _editContact([Json? existing]) async {
    final s = AppScope.of(context).s;
    final name = TextEditingController(text: strOf(existing ?? {}, ["name"]));
    final mobile =
        TextEditingController(text: strOf(existing ?? {}, ["mobile"]));
    final department =
        TextEditingController(text: strOf(existing ?? {}, ["department"]));
    final note = TextEditingController(text: strOf(existing ?? {}, ["note"]));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
            existing == null ? s.t("addContact") : s.t("editContact")),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: name,
                decoration: InputDecoration(labelText: s.t("personName"))),
            TextField(
                controller: mobile,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: s.t("mobileNumber"))),
            TextField(
                controller: department,
                decoration: InputDecoration(
                    labelText: s.t("department"),
                    hintText: s.t("departmentHint"))),
            TextField(
                controller: note,
                decoration: InputDecoration(labelText: s.t("note"))),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(s.t("cancel"))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(s.t("save"))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (name.text.trim().isEmpty || mobile.text.trim().isEmpty) {
      showSnack(context, s.t("contactRequired"));
      return;
    }
    final data = {
      "name": name.text.trim(),
      "mobile": mobile.text.trim(),
      "department": department.text.trim(),
      "note": note.text.trim(),
    };
    try {
      if (existing == null) {
        await Api.instance.create("contacts", data);
      } else {
        await Api.instance.update("contacts", "${existing["id"]}", data);
      }
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _deleteContact(Json contact) async {
    final s = AppScope.of(context).s;
    if (!await confirmDialog(context, s.t("confirmDelete")) || !mounted) {
      return;
    }
    try {
      await Api.instance.remove("contacts", "${contact["id"]}");
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user!;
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
        final all = snap.data ?? const <Json>[];
        final q = _query.trim().toLowerCase();
        final contacts = q.isEmpty
            ? all
            : all
                .where((c) =>
                    strOf(c, ["name"]).toLowerCase().contains(q) ||
                    strOf(c, ["mobile"]).toLowerCase().contains(q) ||
                    strOf(c, ["department"]).toLowerCase().contains(q))
                .toList();
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(child: Text(s.t("contacts"), style: urduHeading(21))),
              if (user.can("contacts", "add"))
                NewEntryButton(
                    onPressed: () => _editContact(),
                    label: s.t("addContact")),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: s.t("searchContacts"),
                prefixIcon: const Icon(Icons.search, color: AppColors.green),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: const BorderSide(color: AppColors.line),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(999),
                  borderSide: const BorderSide(color: AppColors.line),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (contacts.isEmpty) EmptyState(message: s.t("noContacts")),
            for (final c in contacts) _contactCard(c, user),
          ]),
        );
      },
    );
  }

  Widget _contactCard(Json c, AppUser user) {
    final s = AppScope.of(context).s;
    final mobile = strOf(c, ["mobile"]);
    final department = strOf(c, ["department"]);
    final note = strOf(c, ["note"]);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const CircleAvatar(
              backgroundColor: AppColors.mint2,
              child: Icon(Icons.person_outline, color: AppColors.green),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(strOf(c, ["name"]),
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    if (department.isNotEmpty)
                      Text(department,
                          style: const TextStyle(color: AppColors.muted)),
                  ]),
            ),
            if (user.can("contacts", "edit"))
              IconButton(
                icon: const Icon(Icons.edit_outlined, color: AppColors.green),
                onPressed: () => _editContact(c),
              ),
            if (user.can("contacts", "delete"))
              IconButton(
                icon: const Icon(Icons.delete_outline, color: AppColors.red),
                onPressed: () => _deleteContact(c),
              ),
          ]),
          const SizedBox(height: 8),
          Text(mobile,
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: AppColors.green),
              textDirection: TextDirection.ltr),
          if (note.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(note, style: const TextStyle(color: AppColors.muted)),
          ],
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _call(mobile),
                icon: const Icon(Icons.call, size: 18),
                label: Text(s.t("call")),
                style: FilledButton.styleFrom(
                    backgroundColor: AppColors.green,
                    foregroundColor: Colors.white),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => _whatsapp(mobile),
                icon: const Icon(Icons.chat_outlined, size: 18),
                label: Text(s.t("whatsapp")),
                style: FilledButton.styleFrom(
                    backgroundColor: AppColors.mint2,
                    foregroundColor: AppColors.green),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
