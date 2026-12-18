import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "demo_common.dart";
import "module_screen.dart";
import "packing.dart";

const stockCategories = ["paddy", "rice", "byproduct", "other"];
// New entries: only ہودی پر or شیڈ کے نیچے (default hodi). "main" is
// legacy old data only, shown when it still holds bags.
const stockLocations = ["godam", "hodi", "shed"];
// fix78: rice never on hodi — godam / shed / new box only.
const riceStockLocations = ["godam", "shed"];
const legacyStockLocations = ["main", "hodi", "shed"];

/// Main stock board (per-variety maund totals, gate-wise lots, party
/// totals) on top, then step-by-step category pages as before.
class StockScreen extends StatefulWidget {
  // Shan 2026-12-18: paddy stock and rice stock are SEPARATE.
  // mode "paddy" = only paddy (no rice inside); "rice" = only rice.
  const StockScreen({super.key, this.mode = "paddy"});
  final String mode;
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  String? _category;
  String _lotFilter = "all";
  String _boardView = "gate"; // gate|variety|crushing|location|percentage
  late Future<({List<Json> items, Json? board, List<Json> packing, Json? percentage})> _load;
  bool get _isRice => widget.mode == "rice";

  @override
  void initState() {
    super.initState();
    _load = _fetch();
  }

  Future<({List<Json> items, Json? board, List<Json> packing, Json? percentage})> _fetch() async {
    final items = await Api.instance.list("stock");
    Json? board;
    try {
      board = await Api.instance.stockBoard();
    } catch (_) {
      board = null;
    }
    var packing = const <Json>[];
    try { packing = await Api.instance.list("packing"); } catch (_) {}
    Json? percentage;
    try { percentage = await Api.instance.percentage(); } catch (_) {}
    return (items: items, board: board, packing: packing, percentage: percentage);
  }

  void _reload() => setState(() => _load = _fetch());

  List<FieldSpec> _fields(String category) {
    final s = AppScope.of(context).s;
    return [
      FieldSpec("name", s.t("itemName"), required: true),
      FieldSpec("category", s.t("stockCategories"),
          type: FieldType.dropdown,
          required: true,
          defaultValue: category,
          options: [(category, s.t("cat_$category"))]), // fix83 close; fix79 rice only rice
      FieldSpec("qty", s.t("quantity"),
          type: FieldType.number, required: true),
      FieldSpec("unit", s.t("unit")),
      FieldSpec("party", s.t("partyName")),
      FieldSpec("variety", s.t("variety")),
      if (category == "rice") ...[
        FieldSpec("riceType", s.t("riceType"),
            type: FieldType.choiceCustom,
            defaultValue: "sela",
            options: [
              for (final rt in riceTypes) (rt, s.t(rt)),
            ]),
        FieldSpec("grade", s.t("grade"),
            type: FieldType.dropdown,
            options: [
              for (final g in riceGrades) (g, gradeLabel(context, g)),
            ]),
      ],
      FieldSpec("bagSizeKg", "${s.t("bagSize")} (kg)", type: FieldType.number),
      FieldSpec("totalKg", s.t("totalKg"), type: FieldType.number),
      FieldSpec("warehouse", s.t("warehouse")),
      FieldSpec("location", s.t("stockLocation"),
          type: FieldType.choiceCustom,
          defaultValue: category == "rice" ? "godam" : "hodi",
          options: [
            for (final l in (category == "rice"
                ? riceStockLocations
                : stockLocations))
              (l, s.t("loc_$l")),
          ]),
      FieldSpec("chhataNumber",
          "${s.t("chhataNumber")} (${s.t("loc_shed")})",
          type: FieldType.number),
      FieldSpec("contractor", s.t("workByContractor"),
          type: FieldType.choiceCustom,
          defaultValue: "خان محمود",
          options: const [("خان محمود", "خان محمود")]),
      FieldSpec("stockSource", s.t("stockSource"),
          type: FieldType.choiceCustom,
          options: [
            ("crushing", s.t("src_crushing")),
            ("outside", s.t("src_outside")),
            ("bought", s.t("src_bought")),
            ("return", s.t("src_return")),
          ]),
      if (category == "rice")
      FieldSpec("packingType", s.t("packingHow"),
          type: FieldType.choiceCustom,
          options: [
            ("25kg-plastic", s.t("bardana_25plastic")),
            ("25kg-jute", s.t("bardana_25jute")),
            ("50kg-plastic", s.t("bardana_50plastic")),
            ("50kg-jute", s.t("bardana_50jute")),
            ("100kg-bori", s.t("bardana_100bori")),
            ("open", s.t("pack_open")),
          ]),
      if (category == "rice")
      FieldSpec("bardanaPhoto", s.t("bardanaPhoto"),
          type: FieldType.photo),
      FieldSpec("date", s.t("date"),
          type: FieldType.date, defaultValue: todayIso()),
      FieldSpec("note", s.t("note"), type: FieldType.textarea),
    ];
  }

  void _gateDetail(Json gate) {
    final state = AppScope.of(context);
    final s = state.s;
    final vehicles = jsonListOf(gate["vehicles"]);
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
            "${s.t("gateNo")} ${fmtNum(numOf(gate, ["gateNo"]))}  •  ${strOf(gate, ["date"])}"),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (strOf(gate, ["party"]).isNotEmpty)
                Text("${s.t("party")}: ${strOf(gate, ["party"])}",
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700)),
              if (strOf(gate, ["variety"]).isNotEmpty)
                Text("${s.t("variety")}: ${strOf(gate, ["variety"])}"),
              const SizedBox(height: 8),
              for (final v in vehicles)
                Text(
                    "• ${strOf(v, ["vehicle"], "—")} — ${fmtNum(numOf(v, ["bags"]))} ${s.t("bags")} • ${fmtNum(numOf(v, ["kg"]))} kg"),
              const SizedBox(height: 8),
              Text(
                  "${s.t("bags")}: ${fmtNum(numOf(gate, ["bags"]))}  •  ${s.t("totalKg")}: ${fmtNum(numOf(gate, ["totalKg"]))}  •  ${fmtNum(numOf(gate, ["maund"]))} ${s.t("maund")}",
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(s.t("kgPerMaund"),
                  style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 10),
              Row(children: [
                const Icon(Icons.lock_outline, size: 18, color: AppColors.gold),
                const SizedBox(width: 6),
                Expanded(
                    child: Text(s.t("lockedNote"),
                        style: const TextStyle(color: AppColors.muted))),
              ]),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(s.t("close"))),
        ],
      ),
    );
  }


  Future<void> _crushDialog(Json board, {Json? lot, String? presetKind, String? presetFrom}) async {
    final state = AppScope.of(context);
    final s = state.s;
    final varieties = lot != null
        ? [strOf(lot, ["variety"])]
        : [
            for (final v in jsonListOf(board["byVariety"]))
              strOf(v, ["variety"]),
          ].where((e) => e.isNotEmpty).toList();
    if (varieties.isEmpty || varieties.first.isEmpty) return;
    var variety = varieties.first;
    var kind = presetKind ?? "crush";
    var fromLocation = presetFrom ?? "hodi";
    var riceType = "sela";
    var workType = "شفٹنگ";
    var toLocation = "shed";
    // Start from a place that actually holds this lot's bags.
    if (lot != null) {
      final locs = sectionOf(lot, ["locations"]);
      for (final l in legacyStockLocations) {
        if (numOf(locs, [l]) > 0) {
          fromLocation = l;
          break;
        }
      }
      toLocation = fromLocation == "shed" ? "hodi" : "shed";
    }
    final bagsCtl = TextEditingController();
    final fromChhataCtl = TextEditingController(
        text: lot != null && numOf(lot, ["chhataNumber"]) != 0
            ? fmtNum(numOf(lot, ["chhataNumber"]))
            : "");
    final toChhataCtl = TextEditingController();
    final contractorCtl = TextEditingController(text: "خان محمود");
    final kgCtl = TextEditingController();
    final customVarietyCtl = TextEditingController();
    final customRiceCtl = TextEditingController();
    final customWorkCtl = TextEditingController();
    final customLocCtl = TextEditingController();
    final locDefs = <String>{
      "hodi", "shed", "godam",
      for (final d in jsonListOf(board["locationDefs"]))
        strOf(d, ["name"]),
      for (final k in sectionOf(sectionOf(board, ["totals"]), ["locations"]).keys) k,
    }.where((e) => e.isNotEmpty).toList();
    String locLabel(String l) =>
        ["hodi", "shed", "godam", "main"].contains(l) ? s.t("loc_$l") : l;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setSt) => AlertDialog(
          title: Text(lot != null
              ? "${s.t("gateNo")} ${fmtNum(numOf(lot, ["gateNo"]))} — ${strOf(lot, ["variety"])}"
              : s.t("crushEntry")),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (lot == null)
                DropdownButtonFormField<String>(
                  value: variety,
                  decoration: InputDecoration(labelText: s.t("variety")),
                  items: [
                    for (final v in varieties)
                      DropdownMenuItem(value: v, child: Text(v)),
                  ],
                  onChanged: (v) => setSt(() => variety = v ?? variety),
                ),
              if (lot != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                      "${s.t("stockRemaining")}: ${fmtNum(numOf(lot, ["remainingBags"]))} / ${fmtNum(numOf(lot, ["totalBags"]))} ${s.t("bags")}",
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              const SizedBox(height: 10),
              TextField(controller: customVarietyCtl,
                  decoration: InputDecoration(labelText: "+ ${s.t("newVariety")}")),
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                for (final (value, label) in [
                  ("crush", s.t("crushing")),
                  ("transfer", s.t("shiftingEntry")),
                  ("out", s.t("stockOut")),
                ])
                  ChoiceChip(
                    label: Text(label,
                        style: TextStyle(color: kind == value ? Colors.white : null,
                            fontWeight: FontWeight.w800)),
                    selected: kind == value,
                    selectedColor: AppColors.green,
                    onSelected: (_) => setSt(() => kind = value),
                  ),
              ]),
              if (kind == "crush") ...[
                const SizedBox(height: 12),
                Text(s.t("whichRiceMade"),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final rt in riceTypes)
                    ChoiceChip(label: Text(s.t(rt),
                        style: TextStyle(color: riceType == rt && customRiceCtl.text.trim().isEmpty ? Colors.white : null,
                            fontWeight: FontWeight.w800)),
                      selected: riceType == rt && customRiceCtl.text.trim().isEmpty,
                      selectedColor: AppColors.green,
                      onSelected: (_) => setSt(() { riceType = rt; customRiceCtl.clear(); })),
                ]),
                const SizedBox(height: 8),
                TextField(controller: customRiceCtl,
                    decoration: InputDecoration(labelText: "+ ${s.t("addRiceType")}"),
                    onChanged: (_) => setSt(() {})),
                const SizedBox(height: 10),
                TextField(controller: kgCtl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: s.t("weightKg")),
                    onChanged: (_) => setSt(() {})),
                if ((num.tryParse(kgCtl.text.trim()) ?? 0) > 0)
                  Padding(padding: const EdgeInsets.only(top: 8),
                    child: Text("${s.t("bags40big")}: ${fmtNum((num.tryParse(kgCtl.text.trim()) ?? 0) / 40)}  •  "
                        "${s.t("bags65small")}: ${fmtNum((num.tryParse(kgCtl.text.trim()) ?? 0) / 65)}",
                      style: const TextStyle(fontWeight: FontWeight.w900, color: AppColors.paddy))),
              ],
              if (kind == "transfer") ...[
                const SizedBox(height: 12),
                Text(s.t("labourWork"),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final w in ["لوڈنگ", "ان لوڈنگ", "لوڈ ان لوڈ", "شفٹنگ"])
                    ChoiceChip(label: Text(w,
                        style: TextStyle(color: workType == w && customWorkCtl.text.trim().isEmpty ? Colors.white : null,
                            fontWeight: FontWeight.w800)),
                      selected: workType == w && customWorkCtl.text.trim().isEmpty,
                      selectedColor: AppColors.green,
                      onSelected: (_) => setSt(() { workType = w; customWorkCtl.clear(); })),
                ]),
                const SizedBox(height: 8),
                TextField(controller: customWorkCtl,
                    decoration: InputDecoration(labelText: "+ ${s.t("addWork")}"),
                    onChanged: (_) => setSt(() {})),
              ],
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: fromLocation,
                decoration: InputDecoration(labelText: s.t("fromLocation")),
                items: [
                  for (final l in <String>{
                    if (lot != null &&
                        numOf(sectionOf(lot, ["locations"]), ["main"]) > 0)
                      "main",
                    ...locDefs,
                    fromLocation,
                  })
                    DropdownMenuItem(value: l, child: Text(locLabel(l))),
                ],
                onChanged: (v) =>
                    setSt(() => fromLocation = v ?? fromLocation),
              ),
              if (kind == "transfer") ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: toLocation,
                  decoration: InputDecoration(labelText: s.t("toLocation")),
                  items: [
                    for (final l in <String>{...locDefs, toLocation})
                      DropdownMenuItem(value: l, child: Text(locLabel(l))),
                  ],
                  onChanged: (v) =>
                      setSt(() => toLocation = v ?? toLocation),
                ),
              ],
              if (fromLocation == "shed") ...[
                const SizedBox(height: 10),
                TextField(
                  controller: fromChhataCtl,
                  keyboardType: TextInputType.number,
                  decoration:
                      InputDecoration(labelText: s.t("chhataNumber")),
                ),
              ],
              if (kind == "transfer" && toLocation == "shed") ...[
                const SizedBox(height: 10),
                TextField(
                  controller: toChhataCtl,
                  keyboardType: TextInputType.number,
                  decoration:
                      InputDecoration(labelText: s.t("chhataNumber")),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: contractorCtl,
                decoration: InputDecoration(labelText: s.t("contractor")),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: bagsCtl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                    labelText: "${s.t("bagsCount")} (${s.t("bags")})"),
              ),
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
      ),
    );
    if (ok != true || !mounted) return;
    final kg = num.tryParse(kgCtl.text.trim()) ?? 0;
    var bags = num.tryParse(bagsCtl.text.trim()) ?? 0;
    if (kind == "crush" && kg > 0) bags = kg / 65; // contractor 65kg
    if (bags <= 0) return;
    if (customVarietyCtl.text.trim().isNotEmpty) {
      variety = customVarietyCtl.text.trim();
    }
    final fromChhata = num.tryParse(fromChhataCtl.text.trim());
    final toChhata = num.tryParse(toChhataCtl.text.trim());
    if (kind == "transfer" && toLocation == "shed" && toChhata == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.t("chhataRequired"))));
      return;
    }
    try {
      await Api.instance.stockMovement({
        "kind": kind,
        "variety": variety,
        "bags": bags,
        "date": todayIso(),
        "fromLocation": kind == "crush" ? "hodi" : fromLocation,
        "contractor": contractorCtl.text.trim(),
        if (kind == "crush") "paddyKg": kg > 0 ? kg : bags * 65,
        if (kind == "crush") "bagSizeKg": 65,
        if (kind == "crush")
          "riceType": customRiceCtl.text.trim().isNotEmpty
              ? customRiceCtl.text.trim() : riceType,
        "workType": kind == "crush"
            ? "ہودی چلائی / کرشنگ"
            : (customWorkCtl.text.trim().isNotEmpty
                ? customWorkCtl.text.trim() : workType),
        if (fromLocation == "shed" && fromChhata != null)
          "fromChhataNumber": fromChhata,
        if (kind == "transfer") "toLocation": toLocation,
        if (kind == "transfer" && toLocation == "shed" && toChhata != null)
          "toChhataNumber": toChhata,
        if (lot != null) "stockLotId": numOf(lot, ["id"]),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.t("stockMoveSaved"))));
      _reload();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text("$e")));
    }
  }


  String _locLabel(dynamic s, String l) =>
      ["hodi", "shed", "godam", "main"].contains(l) ? s.t("loc_$l") : l;

  List<String> _allLocations(Json board) {
    final totals = sectionOf(board, ["totals"]);
    return <String>{
      "hodi", "shed",
      for (final d in jsonListOf(board["locationDefs"])) strOf(d, ["name"]),
      for (final k in sectionOf(totals, ["locations"]).keys)
        if (k != "main" || numOf(sectionOf(totals, ["locations"]), [k]) != 0) k,
      for (final lot in jsonListOf(board["lots"]))
        for (final k in sectionOf(lot, ["locations"]).keys)
          if (numOf(sectionOf(lot, ["locations"]), [k]) != 0) k,
    }.where((e) => e.isNotEmpty).toList();
  }

  Future<void> _newLocation(Json board) async {
    final s = AppScope.of(context).s;
    final ctl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(s.t("newLocation")),
        content: TextField(controller: ctl,
            decoration: InputDecoration(labelText: s.t("locationName"))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false),
              child: Text(s.t("cancel"))),
          FilledButton(onPressed: () => Navigator.pop(c, true),
              child: Text(s.t("save"))),
        ],
      ),
    );
    if (ok != true || ctl.text.trim().isEmpty || !mounted) return;
    try {
      await Api.instance.create("stocklocations",
          {"name": ctl.text.trim(), "category": "paddy"});
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text("$e")));
      }
    }
  }

  // Crushing page inside paddy stock: entry + date-wise detail.
  List<Widget> _crushingSection(Json board) {
    final s = AppScope.of(context).s;
    final moves = jsonListOf(board["movements"])
        .where((m) => strOf(m, ["kind"]) == "crush").toList();
    return [
      Row(children: [
        Expanded(child: Text(s.t("crushing"),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        FilledButton.icon(
          onPressed: () => _crushDialog(board),
          icon: const Icon(Icons.add, size: 18),
          label: Text(s.t("crushingEntry2"))),
      ]),
      const SizedBox(height: 8),
      if (moves.isEmpty) const EmptyState(),
      for (final m in moves)
        Padding(padding: const EdgeInsets.only(bottom: 10),
          child: Card(child: ListTile(
            leading: const CircleAvatar(backgroundColor: AppColors.paddyBg,
                child: Icon(Icons.precision_manufacturing_outlined,
                    color: AppColors.paddy, size: 20)),
            title: Text("${strOf(m, ["date"])} — ${strOf(m, ["variety"])}",
                style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text([
              "${fmtNum(numOf(m, ["paddyKg"]))} kg",
              "${s.t("bags40big")}: ${fmtNum(numOf(m, ["paddyKg"]) / 40)}",
              "${s.t("bags65small")}: ${fmtNum(numOf(m, ["paddyKg"]) / 65)}",
              if (strOf(m, ["riceType"]).isNotEmpty)
                "${s.t("whichRiceMade")}: ${["sela","steam","brown"].contains(strOf(m, ["riceType"])) ? s.t(strOf(m, ["riceType"])) : strOf(m, ["riceType"])}",
              if (strOf(m, ["contractor"]).isNotEmpty) strOf(m, ["contractor"]),
            ].join("\n")),
          ))),
    ];
  }

  // Location page: every location, + new location = new dashboard.
  List<Widget> _locationSection(Json board) {
    final s = AppScope.of(context).s;
    final totals = sectionOf(board, ["totals"]);
    final totalLocs = sectionOf(totals, ["locations"]);
    final moves = jsonListOf(board["movements"]);
    return [
      Row(children: [
        Expanded(child: Text(s.t("stockLocation2"),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        FilledButton.icon(
          onPressed: () => _newLocation(board),
          icon: const Icon(Icons.add, size: 18),
          label: Text(s.t("newLocation"))),
      ]),
      const SizedBox(height: 8),
      for (final loc in _allLocations(board))
        Padding(padding: const EdgeInsets.only(bottom: 10),
          child: Card(child: ListTile(
            leading: const CircleAvatar(backgroundColor: AppColors.paddyBg,
                child: Icon(Icons.place_outlined, color: AppColors.paddy, size: 20)),
            title: Text(_locLabel(s, loc),
                style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(
                "${s.t("arrivedHere")}: ${fmtNum(jsonListOf(board["lots"]).where((l) => numOf(sectionOf(l, ["locations"]), [loc]) > 0).fold<num>(0, (a, l) => a + numOf(l, ["totalBags"])) + moves.where((m) => strOf(m, ["kind"]) == "transfer" && strOf(m, ["toLocation"]) == loc).fold<num>(0, (a, m) => a + numOf(m, ["bags"])))} ${s.t("bags")}\n"
                "${s.t("lyingHere")}: ${fmtNum(numOf(totalLocs, [loc]))} ${s.t("bags")}"),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () => pushAppPage<void>(context, _locLabel(s, loc),
                _LocationDashboard(board: board, location: loc,
                    onShift: () => _crushDialog(board,
                        presetKind: "transfer", presetFrom: loc),
                    onCrush: () => _crushDialog(board))),
          ))),
    ];
  }

  // Percentage combine: paddy given -> rice + kachra B1/B2... %.
  List<Widget> _percentageSection(Json? percentage) {
    final s = AppScope.of(context).s;
    final varieties = percentage == null
        ? const <Json>[] : jsonListOf(percentage["varieties"]);
    return [
      Row(children: [
        Expanded(child: Text(s.t("percentage"),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        OutlinedButton.icon(
          onPressed: () => pushAppPage<void>(
              context, s.t("percentage"), const PercentageScreen()),
          icon: const Icon(Icons.percent_outlined, size: 18),
          label: Text(s.t("percentage"))),
      ]),
      const SizedBox(height: 8),
      if (varieties.isEmpty) const EmptyState(),
      for (final v in varieties) ...[
        Text(strOf(v, ["variety"], "—"),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900,
                color: AppColors.paddy)),
        const SizedBox(height: 6),
        for (final t in jsonListOf(v["types"]))
          Padding(padding: const EdgeInsets.only(bottom: 10),
            child: Card(child: Padding(padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(["sela","steam","brown"].contains(strOf(t, ["riceType"]))
                      ? s.t(strOf(t, ["riceType"])) : strOf(t, ["riceType"]),
                      style: const TextStyle(fontWeight: FontWeight.w900)),
                  Text("${s.t("paddyGiven")}: ${fmtNum(numOf(t, ["paddyKg"]))} kg"),
                  Text("${s.t("ricePercentage")}: ${t["ricePercentage"] == null ? "—" : "${fmtNum(numOf(t, ["ricePercentage"]))}%"}  •  "
                      "${s.t("kachraPercentage")}: ${t["kachraPercentage"] == null ? "—" : "${fmtNum(numOf(t, ["kachraPercentage"]))}%"}  •  "
                      "${s.t("percentage")}: ${t["totalPercentage"] == null ? "—" : "${fmtNum(numOf(t, ["totalPercentage"]))}%"}",
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  for (final g in jsonListOf(t["grades"]))
                    Text("${strOf(g, ["grade"])}: ${fmtNum(numOf(g, ["totalKg"]))} kg"
                        " • ${g["percentage"] == null ? "—" : "${fmtNum(numOf(g, ["percentage"]))}%"}"),
                ])))),
      ],
    ];
  }

  // Rice stock ONLY: variety/type/grade/place, packing + percentage.
  Widget _riceSection(List<Json> packing, List<Json> items) {
    final s = AppScope.of(context).s;
    final riceItems = items.where((j) => strOf(j, ["category"]) == "rice").toList();
    num sumBags(List<Json> r) => r.fold<num>(0, (a, x) => a + numOf(x, ["bags", "qty"]));
    num sumKg(List<Json> r) => r.fold<num>(0, (a, x) => a + numOf(x, ["totalKg"]));
    final byKey = <String, List<Json>>{};
    for (final r in packing) {
      final k = "${strOf(r, ["variety"], "—")} — "
          "${["sela","steam","brown"].contains(strOf(r, ["riceType"])) ? s.t(strOf(r, ["riceType"], "sela")) : strOf(r, ["riceType"])} — "
          "${gradeLabel(context, strOf(r, ["grade"], "main"))}";
      byKey[k] = [...(byKey[k] ?? []), r];
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const CircleAvatar(backgroundColor: AppColors.riceBg,
            child: Icon(Icons.rice_bowl, color: AppColors.rice)),
        const SizedBox(width: 10),
        Text(s.t("riceStock"),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900,
                color: AppColors.rice)),
      ]),
      const SizedBox(height: 12),
      Card(color: AppColors.riceBg, child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Text("${fmtNum(sumKg(packing) / 40)} ${s.t("maund")}",
              style: const TextStyle(fontSize: 38, height: 1.1,
                  fontWeight: FontWeight.w900, color: AppColors.rice)),
          Text("${fmtNum(sumBags(packing))} ${s.t("bagsPlural")}  •  "
              "${fmtNum(sumKg(packing))} kg",
              style: const TextStyle(fontWeight: FontWeight.w800)),
          if (riceItems.isNotEmpty)
            Text("${s.t("riceStock")}: ${fmtNum(sumBags(riceItems))} ${s.t("bagsPlural")}"),
        ]),
      )),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 10, children: [
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PackingScreen())),
          icon: const Icon(Icons.inventory_2_outlined, size: 18),
          label: Text(s.t("riceAamad"))),
        OutlinedButton.icon(
          onPressed: () => pushAppPage<void>(
              context, s.t("percentage"), const PercentageScreen()),
          icon: const Icon(Icons.percent_outlined, size: 18),
          label: Text(s.t("percentage"))),
      ]),
      const SizedBox(height: 14),
      if (byKey.isEmpty) const EmptyState(),
      for (final e in byKey.entries)
        Padding(padding: const EdgeInsets.only(bottom: 10),
          child: Card(child: ListTile(
            leading: const CircleAvatar(backgroundColor: AppColors.riceBg,
                child: Icon(Icons.rice_bowl, color: AppColors.rice, size: 20)),
            title: Text(e.key,
                style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text([
              "${fmtNum(sumBags(e.value))} ${s.t("bagsPlural")}  •  ${fmtNum(sumKg(e.value))} kg  •  ${fmtNum(sumKg(e.value) / 40)} ${s.t("maund")}",
              for (final r in e.value)
                "${strOf(r, ["date"])} • ${fmtNum(numOf(r, ["bags"]))} x ${fmtNum(numOf(r, ["sizeKg"]))} kg"
                "${strOf(r, ["bagName", "brand"]).isEmpty ? "" : " • ${strOf(r, ["bagName", "brand"])}"}"
                " • ${strOf(r, ["location"], "godam")}"
                "${numOf(r, ["chhataNumber"]) == 0 ? "" : " • ${s.t("chhataNumber")} ${fmtNum(numOf(r, ["chhataNumber"]))}"}",
            ].join("\n")),
          ))),
    ]);
  }

  Widget _boardSection(Json board, Json? percentage) {
    final state = AppScope.of(context);
    final s = state.s;
    final byVariety = jsonListOf(board["byVariety"]);
    final byParty = jsonListOf(board["byParty"]);
    // Numbering-wise: newest date first, gate numbers ascending 1,2,3...
    int gateOrder(Json a, Json b) {
      final d = strOf(b, ["date"]).compareTo(strOf(a, ["date"]));
      if (d != 0) return d;
      return numOf(a, ["gateNo"]).compareTo(numOf(b, ["gateNo"]));
    }

    final gates = jsonListOf(board["gates"])..sort(gateOrder);
    final lots = jsonListOf(board["lots"])..sort(gateOrder);
    // fix81: variety-wise most-arrived on top; gate-wise arrival order.
    byVariety.sort((a, b) =>
        numOf(sectionOf(b, ["kg"]), ["total"])
            .compareTo(numOf(sectionOf(a, ["kg"]), ["total"])));
    int arrivalOrder(Json a, Json b) {
      final d = strOf(a, ["date"]).compareTo(strOf(b, ["date"]));
      if (d != 0) return d;
      return numOf(a, ["gateNo"]).compareTo(numOf(b, ["gateNo"]));
    }
    final lotsArrival = [...lots]..sort(arrivalOrder);
    final totalKgAll = byVariety.fold<num>(
        0, (a, v) => a + numOf(sectionOf(v, ["kg"]), ["total"]));
    final arrivedGates =
        gates.where((g) => strOf(g, ["direction"]) != "out").toList();
    final totals = sectionOf(board, ["totals"]);
    final totalLocs = sectionOf(totals, ["locations"]);
    final crushedKg = numOf(sectionOf(totals, ["crushedBags"]), ["total"]) * 40;
    String locText(Json row) {
      final locs = sectionOf(row, ["locations"]);
      final chhatas = sectionOf(row, ["chhatas"]);
      final parts = <String>[
        for (final l in locs.keys)
          if (numOf(locs, [l]) != 0)
            "${["main","godam","hodi","shed"].contains(l) ? s.t("loc_$l") : l}: ${fmtNum(numOf(locs, [l]))}",
      ];
      final keys = chhatas.keys.where((k) => k.isNotEmpty).toList()
        ..sort((a, b) =>
            (num.tryParse(a) ?? 0).compareTo(num.tryParse(b) ?? 0));
      for (final k in keys) {
        if (numOf(chhatas, [k]) != 0)
          parts.add(
              "${s.t("chhataNumber")} $k: ${fmtNum(numOf(chhatas, [k]))}");
      }
      return parts.join("  •  ");
    }

    Widget summaryCard(String label, num value, IconData icon) => Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: AppColors.green, size: 20),
              Text(fmtNum(value),
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w900)),
              Text("$label (${s.t("bags")})",
                  style: const TextStyle(color: AppColors.muted)),
            ]),
          ),
        );
    String tpt(Json row, String key) {
      final m = sectionOf(row, [key]);
      return "${s.t("today")} ${fmtNum(numOf(m, ["today"]))}  •  "
          "${s.t("previous")} ${fmtNum(numOf(m, ["previous"]))}  •  "
          "${s.t("total")} ${fmtNum(numOf(m, ["total"]))}";
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Shan 2026-12-18: paddy stock ONLY — no rice, no packing here.
      Row(children: [
        const CircleAvatar(backgroundColor: AppColors.paddyBg,
            child: Icon(Icons.grass, color: AppColors.paddy)),
        const SizedBox(width: 10),
        Text(s.t("paddyStock"),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900,
                color: AppColors.paddy)),
      ]),
      const SizedBox(height: 12),
      // fix81 paddy main hisaab: total maund BIG, 40kg bags, 65kg bags,
      // shed / hodi / crushing / remaining.
      Card(color: AppColors.deep, child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Text("${s.t("totalArrived")}  •  ${fmtNum(totalKgAll)} kg  •  "
              "${fmtNum(totalKgAll / 40)} ${s.t("maund")}",
              style: const TextStyle(color: Colors.white70)),
          // 40kg bags BIG, 65kg bags small below (Shan).
          Text("${fmtNum(totalKgAll / 40)}",
              style: const TextStyle(color: Colors.white, fontSize: 44,
                  height: 1.1, fontWeight: FontWeight.w900)),
          Text(s.t("bags40big"),
              style: const TextStyle(color: AppColors.gold,
                  fontWeight: FontWeight.w800)),
          Text("${s.t("bags65small")}: ${fmtNum(totalKgAll / 65)}",
              style: const TextStyle(color: Colors.white70, fontSize: 13)),
          const SizedBox(height: 8),
          Text("${s.t("loc_shed")}: ${fmtNum(numOf(totalLocs, ["shed"]))} ${s.t("bags")}  •  "
              "${s.t("loc_hodi")}: ${fmtNum(numOf(totalLocs, ["hodi"]))} ${s.t("bags")}  •  "
              "${s.t("crushingDone")}: ${fmtNum(crushedKg / 40)} ${s.t("maund")}  •  "
              "${s.t("remainingStock")}: ${fmtNum(numOf(totals, ["remainingBags"]))} ${s.t("bags")}",
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white,
                  fontWeight: FontWeight.w700)),
        ]),
      )),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (v, label) in [
          ("gate", s.t("gateWise")),
          ("variety", s.t("varietyWise")),
          ("crushing", s.t("crushing")),
          ("location", s.t("stockLocation2")),
          ("percentage", s.t("percentage")),
        ])
          ChoiceChip(
            label: Text(label, style: TextStyle(
                color: _boardView == v ? Colors.white : null,
                fontWeight: FontWeight.w800)),
            selected: _boardView == v,
            selectedColor: AppColors.green,
            onSelected: (_) => setState(() => _boardView = v)),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 10, children: [
        summaryCard(s.t("totalStock"),
            numOf(sectionOf(totals, ["inBags"]), ["total"]),
            Icons.inventory_2_outlined),
        summaryCard(s.t("stockRemaining"), numOf(totals, ["remainingBags"]),
            Icons.warehouse_outlined),
        summaryCard(s.t("stockCrushed"),
            numOf(sectionOf(totals, ["crushedBags"]), ["total"]),
            Icons.precision_manufacturing_outlined),
        if (numOf(totalLocs, ["main"]) > 0)
          summaryCard(s.t("loc_main"), numOf(totalLocs, ["main"]),
              Icons.storefront_outlined),
        summaryCard(
            s.t("loc_hodi"), numOf(totalLocs, ["hodi"]), Icons.wb_sunny_outlined),
        for (final k in totalLocs.keys)
          if (!["main", "hodi", "shed"].contains(k) &&
              numOf(totalLocs, [k]) != 0)
            summaryCard(k, numOf(totalLocs, [k]), Icons.place_outlined),
        summaryCard(s.t("loc_shed"), numOf(totalLocs, ["shed"]),
            Icons.roofing_outlined),
        for (final k in (sectionOf(totals, ["chhatas"]).keys
                .where((k) => k.isNotEmpty)
                .toList()
              ..sort((a, b) =>
                  (num.tryParse(a) ?? 0).compareTo(num.tryParse(b) ?? 0))))
          if (numOf(sectionOf(totals, ["chhatas"]), [k]) != 0)
            summaryCard("${s.t("chhataNumber")} $k",
                numOf(sectionOf(totals, ["chhatas"]), [k]),
                Icons.layers_outlined),
      ]),
      const SizedBox(height: 16),
      if (_boardView == "crushing") ..._crushingSection(board),
      if (_boardView == "location") ..._locationSection(board),
      if (_boardView == "percentage") ..._percentageSection(percentage),
      if (_boardView == "variety")
      Row(children: [
        Expanded(
          child: Text(s.t("varietyTotals"),
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        ),
        if (state.user?.can("stock", "add") ?? false)
          FilledButton.icon(
            onPressed: () => _crushDialog(board),
            icon: const Icon(Icons.precision_manufacturing_outlined, size: 18),
            label: Text(s.t("crushEntry")),
          ),
      ]),
      const SizedBox(height: 8),
      if (_boardView == "variety")
      for (final v in byVariety)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () => pushAppPage<void>(
                context,
                strOf(v, ["variety"], s.t("varietyStockDetail")),
                VarietyStockPage(variety: v),
              ),
              child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          state.isUrdu
                              ? strOf(v, ["variety"], "—")
                              : strOf(v, ["nameEn", "variety"], "—"),
                          style: const TextStyle(
                              fontSize: 19, fontWeight: FontWeight.w800)),
                      Text(
                          "${fmtNum(numOf(sectionOf(v, ["bags"]), ["total"]))} ${s.t("bags")}  •  ${fmtNum(numOf(sectionOf(v, ["kg"]), ["total"]))} kg",
                          style: const TextStyle(color: AppColors.muted)),
                      Text("${s.t("maund")}: ${tpt(v, "maund")}",
                          style: const TextStyle(color: AppColors.muted)),
                      const SizedBox(height: 6),
                      Text("${s.t("stockIn")}: ${tpt(v, "inBags")} ${s.t("bags")}"),
                      Text("${s.t("stockCrushed")}: ${tpt(v, "crushedBags")} ${s.t("bags")}"),
                      Text("${s.t("stockOut")}: ${tpt(v, "outBags")} ${s.t("bags")}"),
                      Text(
                          "${s.t("stockRemaining")}: ${fmtNum(numOf(v, ["remainingBags"]))} ${s.t("bags")}",
                          style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              color: AppColors.green)),
                      if (locText(v).isNotEmpty)
                        Text(locText(v),
                            style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: AppColors.gold)),
                    ],
                  ),
                ),
                Column(children: [
                  Text(
                      fmtNum(numOf(sectionOf(v, ["maund"]), ["total"])),
                      style: const TextStyle(
                          fontSize: 34,
                          height: 1.1,
                          fontWeight: FontWeight.w900,
                          color: AppColors.green)),
                  Text(s.t("maund"),
                      style: const TextStyle(color: AppColors.muted)),
                  const Icon(Icons.lock_outline,
                      color: AppColors.gold, size: 18),
                ]),
              ]),
              ),
            ),
          ),
        ),
      if (_boardView == "variety" && byParty.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(s.t("partyTotals"),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        for (final p in byParty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: ListTile(
                title: Text(strOf(p, ["party"], "—"),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                    "${fmtNum(numOf(sectionOf(p, ["bags"]), ["total"]))} ${s.t("bags")}  •  ${fmtNum(numOf(sectionOf(p, ["kg"]), ["total"]))} kg\n${s.t("maund")}: ${tpt(p, "maund")}"),
                trailing: Text(
                    "${fmtNum(numOf(sectionOf(p, ["maund"]), ["total"]))} ${s.t("maund")}",
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: AppColors.green)),
              ),
            ),
          ),
      ],
      if (_boardView == "gate") ...[
      const SizedBox(height: 6),
      Text(s.t("gateWiseStock"),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (final f in [
          "all",
          if (lots.any(
              (lot) => numOf(sectionOf(lot, ["locations"]), ["main"]) > 0))
            "main",
          "hodi",
          "shed",
          "crushed",
          "out",
        ])
          ChoiceChip(
            label: Text(s.t("loc_$f")),
            selected: _lotFilter == f,
            onSelected: (_) => setState(() => _lotFilter = f),
          ),
      ]),
      const SizedBox(height: 8),
      if (lots.isNotEmpty)
        for (final lot in (_boardView == "gate" ? lotsArrival : lots).where((lot) {
          if (_lotFilter == "all") return true;
          if (legacyStockLocations.contains(_lotFilter))
            return numOf(sectionOf(lot, ["locations"]), [_lotFilter]) > 0;
          if (_lotFilter == "crushed") return numOf(lot, ["crushedBags"]) > 0;
          return numOf(lot, ["outBags"]) > 0;
        }))
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: ListTile(
                onTap: (state.user?.can("stock", "add") ?? false) &&
                        numOf(lot, ["remainingBags"]) > 0
                    ? () => _crushDialog(board, lot: lot)
                    : null,
                leading: CircleAvatar(
                  backgroundColor: AppColors.mint,
                  foregroundColor: AppColors.green,
                  child: Text(fmtNum(numOf(lot, ["gateNo"])),
                      style: const TextStyle(fontWeight: FontWeight.w900)),
                ),
                title: Text(
                  [
                    "${s.t("gateNo")} ${fmtNum(numOf(lot, ["gateNo"]))}",
                    if (strOf(lot, ["party"]).isNotEmpty) strOf(lot, ["party"]),
                    strOf(lot, ["variety"], "—"),
                  ].join(" — "),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text([
                  "${s.t("stockRemaining")}: ${fmtNum(numOf(lot, ["remainingBags"]))} / ${fmtNum(numOf(lot, ["totalBags"]))} ${s.t("bags")}",
                  if (locText(lot).isNotEmpty) locText(lot),
                  if (numOf(lot, ["crushedBags"]) > 0)
                    "${s.t("stockCrushed")}: ${fmtNum(numOf(lot, ["crushedBags"]))}",
                  if (numOf(lot, ["outBags"]) > 0)
                    "${s.t("stockOut")}: ${fmtNum(numOf(lot, ["outBags"]))}",
                  strOf(lot, ["date"]),
                ].join("\n")),
                trailing: const Icon(Icons.swap_horiz_outlined,
                    color: AppColors.gold, size: 20),
              ),
            ),
          ),
      if (gates.isEmpty) EmptyState(message: s.t("noGateEntries")),
      for (final g in gates)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            child: ListTile(
              onTap: () => _gateDetail(g),
              leading: CircleAvatar(
                backgroundColor: AppColors.mint,
                foregroundColor: AppColors.green,
                child: Text(fmtNum(numOf(g, ["gateNo"])),
                    style: const TextStyle(fontWeight: FontWeight.w900)),
              ),
              title: Text(
                [
                  if (strOf(g, ["party"]).isNotEmpty) strOf(g, ["party"]),
                  strOf(g, ["variety", "goods"], "—"),
                ].join(" — "),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text([
                "${s.t("gateNo")} ${fmtNum(numOf(g, ["gateNo"]))}",
                strOf(g, ["date"]),
                "${fmtNum(numOf(g, ["bags"]))} ${s.t("bags")}",
                "${fmtNum(numOf(g, ["totalKg"]))} kg",
                "${fmtNum(numOf(g, ["maund"]))} ${s.t("maund")}",
              ].join("  •  ")),
              trailing: const Icon(Icons.lock_outline,
                  color: AppColors.gold, size: 20),
            ),
          ),
        ),
      // ریکارڈ بار — gate totals (arrived gates), sums as data adds.
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: RecordBar(
          gates: arrivedGates.length,
          totalKg: arrivedGates.fold<num>(
              0, (sum, g) => sum + numOf(g, ["totalKg"])),
          totalMaund: arrivedGates.fold<num>(
              0,
              (sum, g) =>
                  sum +
                  (numOf(g, ["maund"]) != 0
                      ? numOf(g, ["maund"])
                      : numOf(g, ["totalKg"]) / 40)),
        ),
      ),
      const SizedBox(height: 10),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    if (_category != null) {
      final category = _category!;
      return Column(children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: TextButton.icon(
              onPressed: () => setState(() {
                _category = null;
                _load = _fetch();
              }),
              icon: const Icon(Icons.arrow_back),
              label: Text(s.t(_isRice ? "riceStock" : "paddyStock")),
            ),
          ),
        ),
        Expanded(
          child: ModuleScreen(
            module: "stock",
            title: "${s.t("stock")} — ${s.t("cat_$category")}",
            fields: _fields(category),
            // Locked gate lots: only admin / gate-edit tick may change them.
            canEditItem: (j) =>
                j["locked"] != true ||
                (state.user?.can("gate", "edit") ?? false),
            filter: (j) =>
                strOf(j, ["category"], "other") == category ||
                strOf(j, ["category"]) == s.t("cat_$category"),
            titleOf: (j) => [
              if (numOf(j, ["gateNo"]) != 0)
                "${s.t("gateNo")} ${fmtNum(numOf(j, ["gateNo"]))}",
              strOf(j, ["name", "variety", "item", "title"], "—"),
            ].join(" — "),
            subtitleOf: (j) => [
              "${fmtNum(numOf(j, ["qty", "quantity"]))} ${strOf(j, ["unit"])}",
              if (numOf(j, ["totalKg"]) != 0)
                "${fmtNum(numOf(j, ["totalKg"]))} kg",
              if (numOf(j, ["maund"]) != 0)
                "${fmtNum(numOf(j, ["maund"]))} ${s.t("maund")}",
              strOf(j, ["party"]),
              if (strOf(j, ["location"]) == "hodi") s.t("loc_hodi"),
              if (strOf(j, ["location"]) == "godam" ||
                  strOf(j, ["location"]) == "main")
                s.t("loc_godam"),
              if (!["hodi", "shed", "godam", "main", ""]
                  .contains(strOf(j, ["location"])))
                strOf(j, ["location"]),
              strOf(j, ["contractor"]),
              strOf(j, ["stockSource"]),
              strOf(j, ["packingType"]),
              if (strOf(j, ["location"]) == "shed")
                numOf(j, ["chhataNumber"]) != 0
                    ? "${s.t("loc_shed")} — ${s.t("chhataNumber")} ${fmtNum(numOf(j, ["chhataNumber"]))}"
                    : s.t("loc_shed"),
              strOf(j, ["warehouse"]),
              strOf(j, ["date"]),
              if (j["locked"] == true) s.t("locked"),
              strOf(j, ["note"]),
            ].where((e) => e.trim().isNotEmpty).join("  •  "),
          ),
        ),
      ]);
    }
    return FutureBuilder(
      future: _load,
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: ErrorRetry(error: snap.error!, onRetry: _reload),
          );
        }
        final items = snap.data?.items ?? const <Json>[];
        final board = snap.data?.board;
        int countFor(String c) =>
            items.where((j) => strOf(j, ["category"], "other") == c).length;
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (_isRice)
              _riceSection(snap.data?.packing ?? const [], items)
            else if (board != null)
              _boardSection(board, snap.data?.percentage),
            const SizedBox(height: 14),
            Text(s.t("chooseCategory"),
                style: const TextStyle(color: AppColors.muted, fontSize: 16)),
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: MediaQuery.of(context).size.width > 1100
                  ? 4
                  : (MediaQuery.of(context).size.width > 700 ? 3 : 2),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.15,
              children: [
                for (final c in [_isRice ? "rice" : "paddy"])
                  StatCard(
                    label: s.t("cat_$c"),
                    value:
                        snap.hasData ? "${countFor(c)} ${s.t("items")}" : "…",
                    onTap: () => setState(() => _category = c),
                  ),
              ],
            ),
          ]),
        );
      },
    );
  }
}


/// Variety -> rice sela/steam -> grades (main/B1/B2/short/B3/discolor).
/// Rows come from packing entries + rice stock items of this variety.
class VarietyStockPage extends StatefulWidget {
  const VarietyStockPage({super.key, required this.variety});
  final Json variety;
  @override
  State<VarietyStockPage> createState() => _VarietyStockPageState();
}

class _VarietyStockPageState extends State<VarietyStockPage> {
  late Future<List<Json>> _load;

  String get _name => strOf(widget.variety, ["variety", "name"]);

  @override
  void initState() {
    super.initState();
    _load = _fetch();
  }

  bool _matches(Json j) {
    final v = strOf(j, ["variety", "name"]).trim().toLowerCase();
    final name = _name.trim().toLowerCase();
    return v.isNotEmpty && (v == name || v.contains(name) || name.contains(v));
  }

  Future<List<Json>> _fetch() async {
    // Paddy variety page: paddy gates only, NO rice here (Shan).
    final rows = <Json>[];
    try {
      for (final r in await Api.instance.list("gate")) {
        if (_matches(r) && strOf(r, ["category"], "paddy") != "rice" &&
            strOf(r, ["direction"]) != "out") {
          rows.add({...r, "_gate": 1});
        }
      }
    } catch (_) {}
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final v = widget.variety;
    return FutureBuilder<List<Json>>(
      future: _load,
      builder: (context, snap) {
        final rows = snap.data ?? const <Json>[];
        num sum(List<Json> list, String key) =>
            list.fold<num>(0, (a, r) => a + numOf(r, [key]));
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text(_name.isEmpty ? "—" : _name, style: urduHeading(22)),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                detailLine(s.t("paddyStock"),
                    "${fmtNum(numOf(sectionOf(v, ["bags"]), ["total"]))} ${s.t("bagsPlural")}  •  ${fmtNum(numOf(sectionOf(v, ["maund"]), ["total"]))} ${s.t("maund")}",
                    bold: true),
                detailLine(s.t("stockRemaining"),
                    "${fmtNum(numOf(v, ["remainingBags"]))} ${s.t("bagsPlural")}"),
                detailLine(s.t("stockCrushed"),
                    "${fmtNum(numOf(sectionOf(v, ["crushedBags"]), ["total"]))} ${s.t("bagsPlural")}"),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          Text(s.t("gateWise"), style: urduHeading(20)),
          const SizedBox(height: 10),
          for (final g in (rows.where((r) => r["_gate"] == 1).toList()
            ..sort((a, b) {
              final d = strOf(a, ["date"]).compareTo(strOf(b, ["date"]));
              return d != 0
                  ? d
                  : numOf(a, ["gateNo"]).compareTo(numOf(b, ["gateNo"]));
            })))
            Card(child: ListTile(
              leading: CircleAvatar(child: Text(fmtNum(numOf(g, ["gateNo"])))),
              title: Text("${s.t("gateNo")} ${fmtNum(numOf(g, ["gateNo"]))} — ${strOf(g, ["party"])}"),
              subtitle: Text("${strOf(g, ["date"])}  •  "
                  "${fmtNum(numOf(g, ["finalWeightKg", "totalKg"]))} kg  •  "
                  "${fmtNum(numOf(g, ["finalWeightMaund", "maund"]))} ${s.t("maund")}"),
            )),
        ]);
      },
    );
  }
}

class _RiceTypeGradesPage extends StatelessWidget {
  const _RiceTypeGradesPage({
    required this.varietyName,
    required this.riceType,
    required this.rows,
  });
  final String varietyName;
  final String riceType;
  final List<Json> rows;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    num sum(List<Json> list, String key) =>
        list.fold<num>(0, (a, r) => a + numOf(r, [key]));
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text("$varietyName — ${s.t(riceType)}", style: urduHeading(22)),
      const SizedBox(height: 6),
      Text(s.t("grade"),
          style: const TextStyle(color: AppColors.muted, fontSize: 16)),
      const SizedBox(height: 12),
      ClosedBoxGrid(boxes: [
        for (final grade in riceGrades)
          ClosedBox(
            label: gradeLabel(context, grade),
            icon: Icons.inventory_2_outlined,
            subtitle:
                "${fmtNum(sum(rows.where((r) => strOf(r, ["grade"], "main") == grade).toList(), "_bags"))} ${s.t("bagsPlural")}  •  ${fmtNum(sum(rows.where((r) => strOf(r, ["grade"], "main") == grade).toList(), "_maund"))} ${s.t("maund")}",
            onTap: () => pushAppPage<void>(
              context,
              "$varietyName — ${s.t(riceType)} — ${gradeLabel(context, grade)}",
              _GradeEntriesPage(
                rows: rows
                    .where((r) => strOf(r, ["grade"], "main") == grade)
                    .toList(),
              ),
            ),
          ),
      ]),
    ]);
  }
}

class _GradeEntriesPage extends StatelessWidget {
  const _GradeEntriesPage({required this.rows});
  final List<Json> rows;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    if (rows.isEmpty) {
      return ListView(
          padding: const EdgeInsets.all(16), children: const [EmptyState()]);
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      for (final r in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: AppColors.mint,
                foregroundColor: AppColors.green,
                child: const Icon(Icons.rice_bowl, size: 20),
              ),
              title: Text(
                [
                  strOf(r, ["variety", "name"], "—"),
                  if (strOf(r, ["brand"]).isNotEmpty) strOf(r, ["brand"]),
                ].join(" — "),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              subtitle: Text([
                strOf(r, ["date"]),
                "${fmtNum(numOf(r, ["_bags"]))} ${s.t("bagsPlural")}",
                "${fmtNum(numOf(r, ["_kg"]))} kg",
                "${fmtNum(numOf(r, ["_maund"]))} ${s.t("maund")}",
                strOf(r, ["bardanaType"]),
                strOf(r, ["party"]),
              ].where((e) => e.trim().isNotEmpty).join("  •  ")),
            ),
          ),
        ),
    ]);
  }
}

/// One location's own dashboard (hodi / shed / any new location):
/// which gates came here, shifting in/out, crushing (hodi), lying now.
class _LocationDashboard extends StatelessWidget {
  const _LocationDashboard({required this.board, required this.location,
      required this.onShift, required this.onCrush});
  final Json board;
  final String location;
  final VoidCallback onShift;
  final VoidCallback onCrush;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final lots = jsonListOf(board["lots"])
        .where((l) => numOf(sectionOf(l, ["locations"]), [location]) > 0)
        .toList();
    final moves = jsonListOf(board["movements"]).where((m) =>
        strOf(m, ["fromLocation"]) == location ||
        strOf(m, ["toLocation"]) == location).toList();
    final lying = numOf(
        sectionOf(sectionOf(board, ["totals"]), ["locations"]), [location]);
    final label = ["hodi", "shed", "godam", "main"].contains(location)
        ? s.t("loc_$location") : location;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        const CircleAvatar(backgroundColor: AppColors.paddyBg,
            child: Icon(Icons.place_outlined, color: AppColors.paddy)),
        const SizedBox(width: 10),
        Text(label, style: const TextStyle(fontSize: 22,
            fontWeight: FontWeight.w900, color: AppColors.paddy)),
      ]),
      const SizedBox(height: 12),
      Card(color: AppColors.paddyBg, child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Text("${fmtNum(lying)} ${s.t("bags")}",
              style: const TextStyle(fontSize: 36, height: 1.1,
                  fontWeight: FontWeight.w900, color: AppColors.paddy)),
          Text(s.t("lyingHere"),
              style: const TextStyle(fontWeight: FontWeight.w800)),
        ]),
      )),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 10, children: [
        FilledButton.icon(onPressed: onShift,
            icon: const Icon(Icons.swap_horiz_outlined, size: 18),
            label: Text(s.t("shiftingEntry"))),
        if (location == "hodi")
          OutlinedButton.icon(onPressed: onCrush,
              icon: const Icon(Icons.precision_manufacturing_outlined, size: 18),
              label: Text(s.t("crushingEntry2"))),
      ]),
      const SizedBox(height: 16),
      Text(s.t("gateWise"), style: urduHeading(20)),
      const SizedBox(height: 8),
      if (lots.isEmpty) const EmptyState(),
      for (final l in lots)
        Padding(padding: const EdgeInsets.only(bottom: 10),
          child: Card(child: ListTile(
            leading: CircleAvatar(backgroundColor: AppColors.paddyBg,
                foregroundColor: AppColors.paddy,
                child: Text(fmtNum(numOf(l, ["gateNo"])),
                    style: const TextStyle(fontWeight: FontWeight.w900))),
            title: Text("${s.t("gateNo")} ${fmtNum(numOf(l, ["gateNo"]))} — "
                "${strOf(l, ["party"])} — ${strOf(l, ["variety"])}",
                style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text("${strOf(l, ["date"])}  •  "
                "${s.t("lyingHere")}: ${fmtNum(numOf(sectionOf(l, ["locations"]), [location]))} ${s.t("bags")}  •  "
                "${s.t("stockCrushed")}: ${fmtNum(numOf(l, ["crushedBags"]))}"),
          ))),
      const SizedBox(height: 8),
      Text("${s.t("shiftingEntry")} / ${s.t("crushing")}",
          style: urduHeading(20)),
      const SizedBox(height: 8),
      if (moves.isEmpty) const EmptyState(),
      for (final m in moves)
        Padding(padding: const EdgeInsets.only(bottom: 10),
          child: Card(child: ListTile(
            title: Text("${strOf(m, ["date"])} — ${strOf(m, ["variety"])} — "
                "${strOf(m, ["kind"]) == "crush" ? s.t("crushing") : s.t("shiftingEntry")}",
                style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text([
              "${fmtNum(numOf(m, ["bags"]))} ${s.t("bags")}",
              if (strOf(m, ["fromLocation"]).isNotEmpty)
                "${strOf(m, ["fromLocation"])} ← ${strOf(m, ["toLocation"])}",
              if (strOf(m, ["workType"]).isNotEmpty) strOf(m, ["workType"]),
              if (strOf(m, ["contractor"]).isNotEmpty) strOf(m, ["contractor"]),
            ].join("\n")),
          ))),
    ]);
  }
}
