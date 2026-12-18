import "dart:async";

import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Global search: one box for everything — any item (پیاز), contractor
/// name, gate number, vehicle number, party, variety, mobile number…
/// Results come from GET /api/search, already limited to what this user
/// may view, LATEST ADDED FIRST then older (one flat tarteeb, no
/// grouping — the last-added entry is always on top). Tapping a result
/// opens the relevant tab; if that tab is not available to the user, a
/// detail dialog shows the information instead.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.availableTabs,
    required this.onOpenTab,
  });

  /// Tab ids currently visible in the shell for this user.
  final Set<String> availableTabs;

  /// Switch the shell to the given tab id.
  final void Function(String tabId) onOpenTab;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<Json> _results = const [];
  bool _loading = false;
  bool _searched = false;
  String? _error;
  int _requestSeq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final q = value.trim();
    if (q.isEmpty) {
      setState(() {
        _results = const [];
        _searched = false;
        _loading = false;
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(q));
  }

  Future<void> _run(String q) async {
    final seq = ++_requestSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Api.instance.search(q);
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _results = results;
        _loading = false;
        _searched = true;
      });
    } catch (_) {
      if (!mounted || seq != _requestSeq) return;
      setState(() {
        _loading = false;
        _searched = true;
        _error = "error";
      });
    }
  }

  IconData _iconFor(String type) => switch (type) {
        "contractor" => Icons.people_outline,
        "gate" => Icons.door_front_door_outlined,
        "stock" || "variety" => Icons.inventory_2_outlined,
        "work" => Icons.work_outline,
        "bill" => Icons.receipt_long_outlined,
        "payment" => Icons.payments_outlined,
        "labourer" || "labour" => Icons.engineering_outlined,
        "contact" => Icons.contacts_outlined,
        "attendance" => Icons.how_to_reg_outlined,
        "storeitem" || "store" => Icons.storefront_outlined,
        "boriworker" || "bori" => Icons.shopping_bag_outlined,
        "accounts" => Icons.account_balance_wallet_outlined,
        "kitchen" => Icons.restaurant_outlined,
        "maintenance" => Icons.build_outlined,
        "galleryfolder" || "gallery" => Icons.photo_library_outlined,
        "user" => Icons.person_outline,
        "khata" || "khatagate" || "khataitem" || "khatapayment" || "misc" ||
        "kachra" =>
          Icons.receipt_long_outlined,
        "kitchenitem" => Icons.restaurant_outlined,
        "stockmove" => Icons.swap_horiz_outlined,
        "request" => Icons.pending_actions_outlined,
        "message" => Icons.chat_bubble_outline,
        "dailymazdoori" => Icons.groups_outlined,
        "packing" => Icons.precision_manufacturing_outlined,
        "staff" => Icons.badge_outlined,
        "item" => Icons.inventory_2_outlined,
        _ => Icons.search,
      };

  void _open(Json result) {
    final module = "${result["module"] ?? ""}";
    if (widget.availableTabs.contains(module)) {
      widget.onOpenTab(module);
      Navigator.of(context).pop();
      return;
    }
    final s = AppScope.of(context).s;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("${result["title"] ?? ""}",
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: Text(
          [
            if ("${result["subtitle"] ?? ""}".isNotEmpty) "${result["subtitle"]}",
            if (result["date"] != null) "${s.t("date")}: ${result["date"]}",
          ].join("\n"),
          style: const TextStyle(fontSize: 14, height: 1.6),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(s.t("close")),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    // Flat list in server order: latest added first, then older.
    return Scaffold(
      body: Column(children: [
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: headerGradient,
            borderRadius:
                BorderRadius.vertical(bottom: Radius.circular(28)),
          ),
          padding: EdgeInsets.fromLTRB(
              12, MediaQuery.of(context).padding.top + 10, 12, 16),
          child: Row(children: [
            IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              tooltip: s.t("back"),
              onPressed: () => Navigator.of(context).pop(),
            ),
            Text(s.t("globalSearch"),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          child: TextField(
            controller: _controller,
            autofocus: true,
            onChanged: _onChanged,
            textInputAction: TextInputAction.search,
            onSubmitted: (v) {
              if (v.trim().isNotEmpty) _run(v.trim());
            },
            style: const TextStyle(fontSize: 15),
            decoration: InputDecoration(
              hintText: s.t("searchHint"),
              hintStyle: const TextStyle(fontSize: 13.5),
              prefixIcon: const Icon(Icons.search, color: AppColors.green),
              suffixIcon: _controller.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear, size: 20),
                      onPressed: () {
                        _controller.clear();
                        _onChanged("");
                      },
                    ),
            ),
          ),
        ),
        if (_loading) const LinearProgressIndicator(color: AppColors.green),
        Expanded(
          child: _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(s.t("errorGeneric"),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 14, color: AppColors.muted)),
                  ),
                )
              : !_searched
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(s.t("searchHint"),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 14, color: AppColors.muted)),
                      ),
                    )
                  : _results.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(s.t("noSearchResults"),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    fontSize: 14, color: AppColors.muted)),
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                          children: [
                            Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(4, 8, 4, 8),
                              child: Text(s.t("latestFirst"),
                                  style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.green)),
                            ),
                            Card(
                              child: Column(children: [
                                for (var i = 0;
                                    i < _results.length;
                                    i++) ...[
                                  if (i > 0)
                                    const Divider(
                                        height: 1,
                                        indent: 56,
                                        color: AppColors.line),
                                  ListTile(
                                    dense: true,
                                    leading: CircleAvatar(
                                      radius: 17,
                                      backgroundColor: AppColors.mint,
                                      child: Icon(
                                          _iconFor(
                                              "${_results[i]["type"] ?? ""}"),
                                          size: 18,
                                          color: AppColors.green),
                                    ),
                                    title: Text(
                                        "${_results[i]["title"] ?? ""}",
                                        style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700)),
                                    subtitle: Text(
                                      [
                                        s.module(
                                            "${_results[i]["module"] ?? ""}"),
                                        if ("${_results[i]["subtitle"] ?? ""}"
                                            .isNotEmpty)
                                          "${_results[i]["subtitle"]}",
                                        if (_results[i]["gateNo"] != null &&
                                            !"${_results[i]["subtitle"] ?? ""}"
                                                .contains("گیٹ"))
                                          "${s.t("gateNo")}: ${_results[i]["gateNo"]}",
                                        if (_results[i]["date"] != null)
                                          "${_results[i]["date"]}",
                                      ].join(" • "),
                                      style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.muted),
                                    ),
                                    trailing: const Icon(
                                        Icons.chevron_right,
                                        size: 18,
                                        color: AppColors.muted),
                                    onTap: () => _open(_results[i]),
                                  ),
                                ],
                              ]),
                            ),
                          ],
                        ),
        ),
      ]),
    );
  }
}
