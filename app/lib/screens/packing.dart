import "package:flutter/material.dart";

import "../api.dart";
import "../app_config.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "demo_common.dart";

/// Packing + crushing (پیکنگ / کرشنگ): date-wise packing entries
/// (variety, sela/steam, grade, 25/50/custom kg, bags, bardana type,
/// brand Lazzat/Mezan/custom, picture) in the generic `packing`
/// collection, plus a crushing entry that sends paddy from the hodi
/// (existing stock movement). Closed boxes open detail pages.
const riceGrades = ["main", "B1", "B2", "B3", "short", "nakko", "discolor"];
const riceTypes = ["sela", "steam", "brown"]; // fix79
const packingBrands = ["Lazzat", "Mezan"];
const bardanaTypes = ["plastic", "jute", "pp", "cloth"];

String gradeLabel(BuildContext context, String grade) {
  final s = AppScope.of(context).s;
  return switch (grade) {
    "main" => s.t("gradeMain"),
    "short" => s.t("gradeShort"),
    "discolor" => s.t("gradeDiscolor"),
    "nakko" => s.t("gradeNakko"),
    _ => grade,
  };
}

class PackingScreen extends StatefulWidget {
  const PackingScreen({super.key});
  @override
  State<PackingScreen> createState() => _PackingScreenState();
}

class _PackingScreenState extends State<PackingScreen> {
  late Future<({List<Json> rows, List<Json> varieties})> _load;

  @override
  void initState() {
    super.initState();
    _load = _fetch();
  }

  Future<({List<Json> rows, List<Json> varieties})> _fetch() async {
    await AppConfigCache.load();
    final rows = await Api.instance.list("packing")
      ..sort((a, b) => strOf(b, ["date"]).compareTo(strOf(a, ["date"])));
    var varieties = const <Json>[];
    try {
      varieties = await Api.instance.varieties();
    } catch (_) {}
    return (rows: rows, varieties: varieties);
  }

  void _reload() => setState(() => _load = _fetch());

  Future<void> _openForm(List<Json> varieties, {Json? initial}) async {
    final s = AppScope.of(context).s;
    final saved = await pushAppPage<Json>(
      context,
      initial == null ? s.t("addPacking") : s.t("packingDetail"),
      PackingForm(varieties: varieties, initial: initial),
    );
    if (saved != null && mounted) {
      showSnack(context, s.t("saved"));
      _reload();
    }
  }

  Future<void> _crushDialog(List<Json> varieties) async {
    final s = AppScope.of(context).s;
    final names = [
      for (final v in varieties) strOf(v, ["name"]),
    ].where((e) => e.isNotEmpty).toList();
    var variety = names.isEmpty ? "" : names.first;
    var location = "hodi";
    final bagsCtl = TextEditingController();
    final chhataCtl = TextEditingController();
    final varietyCtl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setSt) => AlertDialog(
          title: Text("${s.t("crushing")} — ${s.t("hodiEntry")}"),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (names.isNotEmpty)
                DropdownButtonFormField<String>(
                  initialValue: variety,
                  decoration: InputDecoration(labelText: s.t("variety")),
                  items: [
                    for (final n in names)
                      DropdownMenuItem(value: n, child: Text(n)),
                  ],
                  onChanged: (v) => setSt(() => variety = v ?? variety),
                )
              else
                TextField(
                  controller: varietyCtl,
                  decoration: InputDecoration(labelText: s.t("variety")),
                ),
              const SizedBox(height: 10),
              Wrap(spacing: 8, children: [
                for (final l in ["hodi", "shed"])
                  ChoiceChip(
                    label: Text(s.t("loc_$l")),
                    selected: location == l,
                    onSelected: (_) => setSt(() => location = l),
                  ),
              ]),
              if (location == "shed") ...[
                const SizedBox(height: 10),
                TextField(
                  controller: chhataCtl,
                  keyboardType: TextInputType.number,
                  decoration:
                      InputDecoration(labelText: s.t("chhataNumber")),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                controller: bagsCtl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: s.t("crushBags")),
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
    final bags = num.tryParse(bagsCtl.text.trim()) ?? 0;
    final name = names.isNotEmpty ? variety : varietyCtl.text.trim();
    if (bags <= 0 || name.isEmpty) return;
    if (location == "shed" && chhataCtl.text.trim().isEmpty) {
      showSnack(context, s.t("chhataRequired"));
      return;
    }
    try {
      await Api.instance.stockMovement({
        "kind": "crush",
        "variety": name,
        "bags": bags,
        "date": todayIso(),
        "fromLocation": location,
        if (location == "shed")
          "fromChhataNumber": num.tryParse(chhataCtl.text.trim()),
      });
      if (mounted) {
        showSnack(context, s.t("stockMoveSaved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  void _detail(Json row, List<Json> varieties) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user;
    final canEdit = (user?.can("packing", "edit") ?? false) ||
        (user?.can("stock", "edit") ?? false);
    final canDelete = (user?.can("packing", "delete") ?? false) ||
        (user?.can("stock", "delete") ?? false);
    pushAppPage<void>(
      context,
      s.t("packingDetail"),
      ListView(padding: const EdgeInsets.all(16), children: [
        Text(
            "${strOf(row, ["variety"], "—")} — ${s.t(strOf(row, ["riceType"], "sela"))} — ${gradeLabel(context, strOf(row, ["grade"], "main"))}",
            style: urduHeading(22)),
        const SizedBox(height: 10),
        if (strOf(row, ["image", "photo"]).isNotEmpty) ...[
          dataUriImage(strOf(row, ["image", "photo"]), height: 220),
          const SizedBox(height: 12),
        ],
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              detailLine(s.t("date"), strOf(row, ["date"])),
              detailLine(s.t("brand"), strOf(row, ["brand"])),
              detailLine(s.t("bardanaType"), strOf(row, ["bardanaType"])),
              detailLine("${s.t("bagSize")} (kg)",
                  fmtNum(numOf(row, ["sizeKg", "bagSizeKg"]))),
              detailLine(s.t("bagsPlural"), fmtNum(numOf(row, ["bags"]))),
              detailLine(s.t("totalKg"), fmtNum(numOf(row, ["totalKg"]))),
              detailLine(s.t("totalMaund"),
                  fmtNum(numOf(row, ["totalMaund"])), bold: true),
              detailLine(s.t("note"), strOf(row, ["note"])),
            ]),
          ),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: () => sharePlainText(
                "Al Ittefaq Rice Mill — ${s.t("packing")}\n"
                "${s.t("date")}: ${strOf(row, ["date"])}\n"
                "${s.t("variety")}: ${strOf(row, ["variety"])} — ${s.t(strOf(row, ["riceType"], "sela"))} — ${gradeLabel(context, strOf(row, ["grade"], "main"))}\n"
                "${s.t("brand")}: ${strOf(row, ["brand"])}  •  ${s.t("bardanaType")}: ${strOf(row, ["bardanaType"])}\n"
                "${fmtNum(numOf(row, ["bags"]))} x ${fmtNum(numOf(row, ["sizeKg"]))} kg = ${fmtNum(numOf(row, ["totalKg"]))} kg = ${fmtNum(numOf(row, ["totalMaund"]))} ${s.t("maund")}"),
            icon: const Icon(Icons.share_outlined, size: 18),
            label: Text(s.t("shareText")),
          ),
          if (canEdit)
            OutlinedButton.icon(
              onPressed: () async {
                Navigator.pop(context);
                await _openForm(varieties, initial: row);
              },
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: Text(s.t("edit")),
            ),
          if (canDelete)
            OutlinedButton.icon(
              onPressed: () async {
                if (!await confirmDialog(context, s.t("confirmDelete")) ||
                    !context.mounted) {
                  return;
                }
                try {
                  await Api.instance.remove("packing", "${row["id"]}");
                  if (context.mounted) {
                    Navigator.pop(context);
                    _reload();
                  }
                } catch (e) {
                  if (context.mounted) showSnack(context, "$e");
                }
              },
              icon: const Icon(Icons.delete_outline,
                  size: 18, color: AppColors.red),
              label: Text(s.t("delete"),
                  style: const TextStyle(color: AppColors.red)),
            ),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user;
    final canAdd = (user?.can("packing", "add") ?? false) ||
        (user?.can("stock", "add") ?? false);
    return FutureBuilder(
      future: _load,
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: ErrorRetry(error: snap.error!, onRetry: _reload),
          );
        }
        final rows = snap.data?.rows ?? const <Json>[];
        final varieties = snap.data?.varieties ?? const <Json>[];
        final todayRows =
            rows.where((r) => strOf(r, ["date"]) == todayIso()).toList();
        num sum(List<Json> list, String key) =>
            list.fold<num>(0, (a, r) => a + numOf(r, [key]));
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(s.t("crushingPacking"), style: urduHeading(22)),
            const SizedBox(height: 10),
            StatGrid(stats: [
              ("${s.t("today")} ${s.t("bagsPlural")}",
                  fmtNum(sum(todayRows, "bags"))),
              ("${s.t("today")} ${s.t("totalMaund")}",
                  fmtNum(sum(todayRows, "totalMaund"))),
              (s.t("totalBags"), fmtNum(sum(rows, "bags"))),
              (s.t("totalMaund"), fmtNum(sum(rows, "totalMaund"))),
            ]),
            const SizedBox(height: 12),
            if (canAdd)
              Wrap(spacing: 10, runSpacing: 10, children: [
                NewEntryButton(
                  label: "+ ${s.t("addPacking")}",
                  onPressed: () => _openForm(varieties),
                ),
                OutlinedButton.icon(
                  onPressed: () => pushAppPage<void>(context,
                      s.t("hodiCrushing"), const HodiCrushingScreen()),
                  icon: const Icon(Icons.precision_manufacturing_outlined,
                      size: 18),
                  label: Text(s.t("hodiCrushing")),
                ),
                OutlinedButton.icon(
                  onPressed: () => pushAppPage<void>(context,
                      s.t("percentage"), const PercentageScreen()),
                  icon: const Icon(Icons.percent_outlined, size: 18),
                  label: Text(s.t("percentage")),
                ),
              ]),
            const SizedBox(height: 16),
            if (snap.hasData && rows.isEmpty) const EmptyState(),
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    onTap: () => _detail(r, varieties),
                    leading: CircleAvatar(
                      backgroundColor: AppColors.mint,
                      foregroundColor: AppColors.green,
                      child: const Icon(Icons.inventory_2_outlined, size: 20),
                    ),
                    title: Text(
                      "${strOf(r, ["variety"], "—")} — ${s.t(strOf(r, ["riceType"], "sela"))} — ${gradeLabel(context, strOf(r, ["grade"], "main"))}",
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text([
                      strOf(r, ["date"]),
                      strOf(r, ["brand"]),
                      "${fmtNum(numOf(r, ["bags"]))} x ${fmtNum(numOf(r, ["sizeKg"]))} kg",
                      "${fmtNum(numOf(r, ["totalKg"]))} kg",
                      "${fmtNum(numOf(r, ["totalMaund"]))} ${s.t("maund")}",
                    ].where((e) => e.trim().isNotEmpty).join("  •  ")),
                    trailing: const Icon(Icons.lock_outline,
                        color: AppColors.gold, size: 20),
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }
}

/// Packing entry form: 25 / 50 / custom kg, brand Lazzat / Mezan /
/// custom, bardana type, picture. Totals auto: bags x size, /40 maund.
class PackingForm extends StatefulWidget {
  const PackingForm({super.key, required this.varieties, this.initial});
  final List<Json> varieties;
  final Json? initial;
  @override
  State<PackingForm> createState() => _PackingFormState();
}

class _PackingFormState extends State<PackingForm> {
  final _variety = TextEditingController();
  final _customSize = TextEditingController();
  final _bags = TextEditingController();
  final _customBrand = TextEditingController();
  final _note = TextEditingController();
  final _labourRate = TextEditingController();
  final _customGrade = TextEditingController();
  final _customRiceType = TextEditingController();
  final _chhata = TextEditingController();
  final _bagName = TextEditingController();
  final _contractor = TextEditingController(text: "خان محمود");
  final _customPlace = TextEditingController();
  String _location = "godam";
  String _date = todayIso();
  String _riceType = "sela";
  String _grade = "main";
  num _sizeKg = 25;
  bool _customSizeOn = false;
  String _brand = "Lazzat";
  bool _customBrandOn = false;
  String _bardanaType = "plastic";
  String? _image;
  bool _saving = false;

  // Admin-editable lists from the server (ترتیب hub), no new APK.
  List<String> get _grades => [
        for (final g in AppConfigCache.rateList("riceGrades", const [
          ("مین چاول", 30), ("B1", 30), ("B2", 28), ("B3", 26),
          ("شارٹ گرین", 24), ("نکو", 20), ("داغی چاول", 22),
        ]))
          g.$1,
      ];
  List<String> get _brands =>
      AppConfigCache.nameList("brands", packingBrands);
  List<String> get _bardana =>
      AppConfigCache.nameList("bardanaTypes", bardanaTypes);
  List<num> get _sizes => AppConfigCache.packSizes(const [25, 50, 100]);

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    if (init != null) {
      _date = strOf(init, ["date"], todayIso());
      _variety.text = strOf(init, ["variety"]);
      _riceType = riceTypes.contains(strOf(init, ["riceType"]))
          ? strOf(init, ["riceType"])
          : "sela";
      if (!riceTypes.contains(strOf(init, ["riceType"])) && strOf(init, ["riceType"]).isNotEmpty) {
        _customRiceType.text = strOf(init, ["riceType"]);
      }
      _grade = _grades.contains(strOf(init, ["grade"]))
          ? strOf(init, ["grade"])
          : (_grades.isEmpty ? "main" : _grades.first);
      if (!_grades.contains(strOf(init, ["grade"])) &&
          strOf(init, ["grade"]).isNotEmpty) {
        _customGrade.text = strOf(init, ["grade"]);
      }
      _labourRate.text = numOf(init, ["labourRate"]) == 0
          ? ""
          : fmtNum(numOf(init, ["labourRate"]));
      _sizeKg = numOf(init, ["sizeKg", "bagSizeKg"]);
      if (!_sizes.contains(_sizeKg)) {
        _customSizeOn = true;
        _customSize.text = _sizeKg == 0 ? "" : fmtNum(_sizeKg);
        _sizeKg = _sizes.isEmpty ? 25 : _sizes.first;
      }
      _bags.text =
          numOf(init, ["bags"]) == 0 ? "" : fmtNum(numOf(init, ["bags"]));
      final brand = strOf(init, ["brand"]);
      if (_brands.contains(brand)) {
        _brand = brand;
      } else if (brand.isNotEmpty) {
        _customBrandOn = true;
        _customBrand.text = brand;
      }
      _bardanaType = _bardana.contains(strOf(init, ["bardanaType"]))
          ? strOf(init, ["bardanaType"])
          : (_bardana.isEmpty ? "plastic" : _bardana.first);
      _image = strOf(init, ["image", "photo"]).isEmpty
          ? null
          : strOf(init, ["image", "photo"]);
      _note.text = strOf(init, ["note"]);
      _location = strOf(init, ["location"], "godam");
      if (numOf(init, ["chhataNumber"]) != 0) {
        _chhata.text = fmtNum(numOf(init, ["chhataNumber"]));
      }
      _bagName.text = strOf(init, ["bagName", "brand"]);
      _contractor.text = strOf(init, ["contractor"], "خان محمود");
    } else if (widget.varieties.isNotEmpty) {
      _variety.text = strOf(widget.varieties.first, ["name"]);
    }
    if (init == null) {
      if (_grades.isNotEmpty) _grade = _grades.first;
      if (_brands.isNotEmpty) _brand = _brands.first;
      if (_bardana.isNotEmpty) _bardanaType = _bardana.first;
      if (_sizes.isNotEmpty) _sizeKg = _sizes.first;
    }
  }

  @override
  void dispose() {
    _variety.dispose();
    _customSize.dispose();
    _bags.dispose();
    _customBrand.dispose();
    _note.dispose();
    _labourRate.dispose();
    _customGrade.dispose();
    _customRiceType.dispose();
    _chhata.dispose(); _bagName.dispose();
    _contractor.dispose(); _customPlace.dispose();
    super.dispose();
  }

  num get _size =>
      _customSizeOn ? (num.tryParse(_customSize.text.trim()) ?? 0) : _sizeKg;
  num get _bagCount => num.tryParse(_bags.text.trim()) ?? 0;
  num get _totalKg => _bagCount * _size;

  Future<void> _save() async {
    final s = AppScope.of(context).s;
    if (_variety.text.trim().isEmpty || _bagCount <= 0 || _size <= 0) {
      showSnack(context, s.t("required"));
      return;
    }
    setState(() => _saving = true);
    try {
      final payload = <String, dynamic>{
        "date": _date,
        "variety": _variety.text.trim(),
        "riceType": _customRiceType.text.trim().isNotEmpty ? _customRiceType.text.trim() : _riceType,
        "grade": _customGrade.text.trim().isNotEmpty
            ? _customGrade.text.trim()
            : _grade,
        "labourRate": num.tryParse(_labourRate.text.trim()) ?? 0,
        "sizeKg": _size,
        "bags": _bagCount,
        "totalKg": _totalKg,
        "totalMaund": _totalKg / 40,
        "bardanaType": _bardanaType,
        "bagName": _bagName.text.trim().isNotEmpty
            ? _bagName.text.trim()
            : (_customBrandOn ? _customBrand.text.trim() : _brand),
        "location": _customPlace.text.trim().isNotEmpty
            ? _customPlace.text.trim() : _location,
        "chhataNumber": num.tryParse(_chhata.text.trim()),
        "contractor": _contractor.text.trim(),
        "brand": _customBrandOn ? _customBrand.text.trim() : _brand,
        "image": _image,
        "bardanaPhoto": _image,
        "note": _note.text.trim(),
      };
      final res = widget.initial == null
          ? await Api.instance.create("packing", payload)
          : await Api.instance
              .update("packing", "${widget.initial!["id"]}", payload);
      if (mounted) Navigator.pop(context, res);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final names = [
      for (final v in widget.varieties) strOf(v, ["name"]),
    ].where((e) => e.isNotEmpty).toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      OutlinedButton.icon(
        onPressed: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: DateTime.tryParse(_date) ?? DateTime.now(),
            firstDate: DateTime(2020),
            lastDate: DateTime(2100),
          );
          if (picked != null) setState(() => _date = isoOf(picked));
        },
        icon: const Icon(Icons.calendar_month_outlined, size: 20),
        label: Text("${s.t("date")}: $_date",
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      ),
      const SizedBox(height: 12),
      if (names.isNotEmpty)
        DropdownButtonFormField<String>(
          initialValue: names.contains(_variety.text) ? _variety.text : null,
          decoration: InputDecoration(labelText: s.t("variety")),
          items: [
            for (final n in names) DropdownMenuItem(value: n, child: Text(n)),
          ],
          onChanged: (v) => setState(() => _variety.text = v ?? ""),
        )
      else
        TextField(
          controller: _variety,
          decoration: InputDecoration(labelText: s.t("variety")),
        ),
      const SizedBox(height: 14),
      Text(s.t("riceType"),
          style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        for (final t in riceTypes)
          ChoiceChip(
            label: Text(s.t(t)),
            selected: _customRiceType.text.trim().isEmpty && _riceType == t,
            onSelected: (_) => setState(() { _riceType = t; _customRiceType.clear(); }),
          ),
      ]),
      const SizedBox(height: 10),
      TextField(controller: _customRiceType, decoration: InputDecoration(labelText: s.t("addRiceType")), onChanged: (_) => setState(() {})),
      const SizedBox(height: 14),
      Text(s.t("grade"), style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final g in _grades)
          ChoiceChip(
            label: Text(gradeLabel(context, g)),
            selected: _grade == g,
            onSelected: (_) => setState(() => _grade = g),
          ),
      ]),
      const SizedBox(height: 10),
      TextField(
        controller: _customGrade,
        decoration: InputDecoration(labelText: s.t("customGrade")),
      ),
      const SizedBox(height: 14),
      Text("${s.t("bagSize")} (kg)",
          style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        for (final size in _sizes)
          ChoiceChip(
            label: Text("${fmtNum(size)} kg"),
            selected: !_customSizeOn && _sizeKg == size,
            onSelected: (_) => setState(() {
              _customSizeOn = false;
              _sizeKg = size;
            }),
          ),
        ChoiceChip(
          label: Text(s.t("customSize")),
          selected: _customSizeOn,
          onSelected: (_) => setState(() => _customSizeOn = true),
        ),
      ]),
      if (_customSizeOn) ...[
        const SizedBox(height: 10),
        TextField(
          controller: _customSize,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: s.t("customKg")),
          onChanged: (_) => setState(() {}),
        ),
      ],
      const SizedBox(height: 12),
      TextField(
        controller: _labourRate,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: s.t("khanBharaiRate")),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _bags,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: s.t("bagsPlural")),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 12),
      Card(
        color: AppColors.mint,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text(
            "${fmtNum(_bagCount)} x ${fmtNum(_size)} kg = ${fmtNum(_totalKg)} kg  •  ${fmtNum(_totalKg / 40)} ${s.t("maund")}",
            style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: AppColors.green),
          ),
        ),
      ),
      const SizedBox(height: 14),
      Text(s.t("brand"), style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        for (final b in _brands)
          ChoiceChip(
            label: Text(b),
            selected: !_customBrandOn && _brand == b,
            onSelected: (_) => setState(() {
              _customBrandOn = false;
              _brand = b;
            }),
          ),
        ChoiceChip(
          label: Text(s.t("customSize")),
          selected: _customBrandOn,
          onSelected: (_) => setState(() => _customBrandOn = true),
        ),
      ]),
      if (_customBrandOn) ...[
        const SizedBox(height: 10),
        TextField(
          controller: _customBrand,
          decoration: InputDecoration(labelText: s.t("customBrand")),
        ),
      ],
      const SizedBox(height: 12),
      Text(s.t("bardanaSelect"),
          style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final b in _bardana)
          ChoiceChip(
            label: Text(
                "${fmtNum(_size)} ${s.t("kg")} ${s.t("bardana_$b") == "bardana_$b" ? b : s.t("bardana_$b")}"),
            selected: _bardanaType == b,
            onSelected: (_) => setState(() => _bardanaType = b),
          ),
      ]),
      const SizedBox(height: 14),
      if (_image != null && _image!.isNotEmpty) ...[
        dataUriImage(_image, height: 200),
        const SizedBox(height: 10),
      ],
      OutlinedButton.icon(
        onPressed: () async {
          final uri = await pickImageDataUri(context);
          if (uri != null && mounted) setState(() => _image = uri);
        },
        icon: const Icon(Icons.add_a_photo_outlined),
        label: Text(s.t("bardanaPhoto")),
      ),
      const SizedBox(height: 12),
      const SizedBox(height: 14),
      Text(s.t("riceLocation"),
          style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        for (final (v, label) in [
          ("godam", s.t("loc_godam")), ("shed", s.t("loc_shed"))])
          ChoiceChip(label: Text(label), selected: _location == v,
              onSelected: (_) => setState(() => _location = v)),
      ]),
      const SizedBox(height: 10),
      TextField(controller: _customPlace,
          decoration: InputDecoration(labelText: s.t("newUnloadingPlace"))),
      const SizedBox(height: 12),
      TextField(controller: _chhata, keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: s.t("chhataNumber"))),
      const SizedBox(height: 12),
      TextField(controller: _bagName,
          decoration: InputDecoration(labelText: s.t("bagName"))),
      const SizedBox(height: 12),
      TextField(controller: _contractor,
          decoration: InputDecoration(labelText: s.t("contractor"))),
      const SizedBox(height: 12),
      TextField(
        controller: _note,
        maxLines: 2,
        decoration: InputDecoration(labelText: s.t("note")),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? "…" : s.t("save")),
      ),
      const SizedBox(height: 24),
    ]);
  }
}

/// fix82: ہودی کرشنگ — date, variety, what is being made
/// (sela/steam/brown/add), paddy given, then rice + kachra outputs
/// (main/B1/B2/B3/discolor/short/add), each with bags, size, place
/// and chhata. Saving deducts paddy and auto-feeds فیصد + stock gates.
class HodiCrushingScreen extends StatefulWidget {
  const HodiCrushingScreen({super.key});
  @override
  State<HodiCrushingScreen> createState() => _HodiCrushingScreenState();
}

class _OutputRow {
  String grade = "مین چاول";
  final custom = TextEditingController();
  final bags = TextEditingController();
  final size = TextEditingController(text: "50");
  final place = TextEditingController(text: "godam");
  final chhata = TextEditingController();
  void dispose() { custom.dispose(); bags.dispose(); size.dispose(); place.dispose(); chhata.dispose(); }
}

class _HodiCrushingScreenState extends State<HodiCrushingScreen> {
  String _date = todayIso();
  String _variety = "";
  String _riceType = "sela";
  final _customVariety = TextEditingController();
  final _customType = TextEditingController();
  final _paddyBags = TextEditingController();
  final _paddyKg = TextEditingController();
  final _rows = <_OutputRow>[_OutputRow()];
  List<String> _names = const [];
  bool _saving = false;
  static const _grades = ["مین چاول", "B1", "B2", "B3", "داغی چاول", "شارٹ گرین"];

  @override
  void initState() {
    super.initState();
    Api.instance.varieties().then((v) {
      if (!mounted) return;
      setState(() {
        _names = [for (final x in v) strOf(x, ["name"])].where((e) => e.isNotEmpty).toList();
        if (_names.isNotEmpty) _variety = _names.first;
      });
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _customVariety.dispose(); _customType.dispose();
    _paddyBags.dispose(); _paddyKg.dispose();
    for (final r in _rows) r.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final s = AppScope.of(context).s;
    final variety = _customVariety.text.trim().isNotEmpty ? _customVariety.text.trim() : _variety;
    final bags = num.tryParse(_paddyBags.text.trim()) ?? 0;
    final paddyKg = num.tryParse(_paddyKg.text.trim()) ?? bags * 65;
    final outputs = <Json>[];
    for (final r in _rows) {
      final grade = r.custom.text.trim().isNotEmpty ? r.custom.text.trim() : r.grade;
      final b = num.tryParse(r.bags.text.trim()) ?? 0;
      final size = num.tryParse(r.size.text.trim()) ?? 0;
      if (b <= 0 || size <= 0) continue;
      outputs.add({"grade": grade, "bags": b, "sizeKg": size,
        "totalKg": b * size, "location": r.place.text.trim().isEmpty ? "godam" : r.place.text.trim(),
        "chhataNumber": num.tryParse(r.chhata.text.trim()),
        "outputKind": grade == "مین چاول" ? "rice" : "kachra"});
    }
    if (variety.isEmpty || bags <= 0 || paddyKg <= 0) {
      showSnack(context, s.t("required")); return;
    }
    setState(() => _saving = true);
    try {
      await Api.instance.stockMovement({"kind": "crush", "date": _date,
        "variety": variety, "bags": bags, "bagSizeKg": 65,
        "paddyKg": paddyKg, "fromLocation": "hodi",
        "riceType": _customType.text.trim().isNotEmpty ? _customType.text.trim() : _riceType,
        "outputs": outputs});
      if (mounted) {
        showSnack(context, s.t("saved"));
        await pushAppPage<void>(context, s.t("percentage"), const PercentageScreen());
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(s.t("hodiCrushing"), style: urduHeading(22)),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () async {
          final picked = await showDatePicker(context: context,
            initialDate: DateTime.tryParse(_date) ?? DateTime.now(),
            firstDate: DateTime(2020), lastDate: DateTime(2100));
          if (picked != null) setState(() => _date = isoOf(picked));
        },
        icon: const Icon(Icons.calendar_month_outlined),
        label: Text("${s.t("date")}: $_date")),
      const SizedBox(height: 12),
      if (_names.isNotEmpty)
        DropdownButtonFormField<String>(
          initialValue: _names.contains(_variety) ? _variety : null,
          decoration: InputDecoration(labelText: s.t("variety")),
          items: [for (final n in _names) DropdownMenuItem(value: n, child: Text(n))],
          onChanged: (v) => setState(() => _variety = v ?? ""))
      else
        TextField(controller: _customVariety,
          decoration: InputDecoration(labelText: s.t("variety"))),
      if (_names.isNotEmpty) ...[
        const SizedBox(height: 10),
        TextField(controller: _customVariety,
          decoration: InputDecoration(labelText: s.t("customOutput"))),
      ],
      const SizedBox(height: 14),
      Text(s.t("riceType"), style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        for (final t in riceTypes)
          ChoiceChip(label: Text(s.t(t)),
            selected: _customType.text.trim().isEmpty && _riceType == t,
            onSelected: (_) => setState(() { _riceType = t; _customType.clear(); })),
      ]),
      const SizedBox(height: 10),
      TextField(controller: _customType,
        decoration: InputDecoration(labelText: s.t("addRiceType")),
        onChanged: (_) => setState(() {})),
      const SizedBox(height: 12),
      TextField(controller: _paddyBags,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: "${s.t("bagsPlural")} (65 kg)"),
        onChanged: (v) => setState(() {
          final b = num.tryParse(v.trim()) ?? 0;
          _paddyKg.text = b > 0 ? fmtNum(b * 65) : "";
        })),
      const SizedBox(height: 12),
      TextField(controller: _paddyKg,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: s.t("paddyGiven"))),
      const SizedBox(height: 18),
      Text("${s.t("gradeStock")} / ${s.t("kachraStock")}",
        style: urduHeading(20)),
      for (var i = 0; i < _rows.length; i++) ...[
        const SizedBox(height: 12),
        Card(child: Padding(padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final g in _grades)
                ChoiceChip(label: Text(g), selected: _rows[i].grade == g,
                  onSelected: (_) => setState(() => _rows[i].grade = g)),
            ]),
            const SizedBox(height: 10),
            TextField(controller: _rows[i].custom,
              decoration: InputDecoration(labelText: s.t("customOutput"))),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(controller: _rows[i].bags,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: s.t("bagsPlural")))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: _rows[i].size,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: "${s.t("bagSize")} (kg)"))),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 8, children: [
              for (final (v, label) in [("godam", s.t("loc_godam")), ("shed", s.t("loc_shed"))])
                ChoiceChip(label: Text(label), selected: _rows[i].place.text == v,
                  onSelected: (_) => setState(() => _rows[i].place.text = v)),
            ]),
            const SizedBox(height: 10),
            TextField(controller: _rows[i].place,
              decoration: InputDecoration(labelText: s.t("outputPlace"))),
            const SizedBox(height: 10),
            TextField(controller: _rows[i].chhata,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: s.t("chhataNumber"))),
          ]))),
      ],
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () => setState(() => _rows.add(_OutputRow())),
        icon: const Icon(Icons.add), label: Text(s.t("addOutput"))),
      const SizedBox(height: 16),
      FilledButton(onPressed: _saving ? null : _save,
        child: Text(_saving ? "…" : s.t("save"))),
      const SizedBox(height: 24),
    ]);
  }
}

/// fix82 فیصد: variety -> sela/steam/brown/add -> paddy given,
/// rice/kachra kg and percentage, grade gates and stock places.
class PercentageScreen extends StatefulWidget {
  const PercentageScreen({super.key});
  @override
  State<PercentageScreen> createState() => _PercentageScreenState();
}

class _PercentageScreenState extends State<PercentageScreen> {
  late Future<Json> _load;
  @override
  void initState() { super.initState(); _load = Api.instance.percentage(); }
  void _reload() => setState(() => _load = Api.instance.percentage());

  List<Json> _list(dynamic v) => v is List
      ? [for (final x in v) if (x is Map) x.cast<String, dynamic>()] : const [];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FutureBuilder<Json>(
      future: _load,
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(padding: const EdgeInsets.all(16),
            child: ErrorRetry(error: snap.error!, onRetry: _reload));
        }
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final varieties = _list(snap.data!["varieties"]);
        final kachra = _list(snap.data!["kachraStock"]);
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(s.t("percentage"), style: urduHeading(22)),
            const SizedBox(height: 12),
            if (varieties.isEmpty) const EmptyState(),
            for (final v in varieties) ...[
              Text(strOf(v, ["variety"], "—"), style: urduHeading(20)),
              const SizedBox(height: 8),
              for (final t in _list(v["types"]))
                Card(child: Padding(padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(riceTypes.contains(strOf(t, ["riceType"]))
                        ? s.t(strOf(t, ["riceType"])) : strOf(t, ["riceType"]),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 8),
                    detailLine(s.t("paddyGiven"), "${fmtNum(numOf(t, ["paddyKg"]))} kg"),
                    detailLine(s.t("totalMaund"), fmtNum(numOf(t, ["paddyMaund"]))),
                    detailLine(s.t("ricePercentage"),
                      t["ricePercentage"] == null ? "—" : "${fmtNum(numOf(t, ["ricePercentage"]))}%", bold: true),
                    detailLine(s.t("kachraPercentage"),
                      t["kachraPercentage"] == null ? "—" : "${fmtNum(numOf(t, ["kachraPercentage"]))}%"),
                    detailLine(s.t("percentage"),
                      t["totalPercentage"] == null ? "—" : "${fmtNum(numOf(t, ["totalPercentage"]))}%", bold: true),
                    const Divider(),
                    for (final g in _list(t["grades"])) ...[
                      Text("${strOf(g, ["grade"])} — ${fmtNum(numOf(g, ["bags"]))} ${s.t("bagsPlural")} • "
                          "${fmtNum(numOf(g, ["totalKg"]))} kg • "
                          "${g["percentage"] == null ? "—" : "${fmtNum(numOf(g, ["percentage"]))}%"}",
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                      if (g["places"] is Map && (g["places"] as Map).isNotEmpty)
                        Text("${s.t("outputPlace")}: ${(g["places"] as Map).entries.map((e) => "${e.key}: ${fmtNum(e.value is num ? e.value : 0)}").join(" • ")}"),
                      for (final gate in _list(g["gates"]))
                        Text("${s.t("gateNo")} ${fmtNum(numOf(gate, ["gateNo"]))} — ${strOf(gate, ["date"])} — "
                            "${strOf(gate, ["location"])}${numOf(gate, ["chhataNumber"]) == 0 ? "" : " — ${s.t("chhataNumber")} ${fmtNum(numOf(gate, ["chhataNumber"]))}"}"),
                      const SizedBox(height: 8),
                    ],
                  ]))),
              const SizedBox(height: 14),
            ],
            Text(s.t("kachraStock"), style: urduHeading(20)),
            const SizedBox(height: 8),
            if (kachra.isEmpty) const EmptyState(),
            for (final k in kachra)
              Card(child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.delete_sweep_outlined, size: 20)),
                title: Text("${strOf(k, ["variety"])} — ${strOf(k, ["riceType"])} — ${strOf(k, ["grade"])}",
                  style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text("${fmtNum(numOf(k, ["remainingBags"]))} ${s.t("bagsPlural")} • "
                    "${fmtNum(numOf(k, ["remainingKg"]))} kg"
                    "${k["places"] is Map && (k["places"] as Map).isNotEmpty ? "\n${s.t("outputPlace")}: ${(k["places"] as Map).entries.map((e) => "${e.key}: ${fmtNum(e.value is num ? e.value : 0)}").join(" • ")}" : ""}"),
              )),
          ]),
        );
      },
    );
  }
}
