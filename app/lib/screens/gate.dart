import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../app_config.dart";
import "../widgets.dart";

/// Phase 3 gate register: every entry gets the next automatic Gate Number
/// for the day (Gate No. 1, 2, 3, ...). Saved entries are LOCKED — the
/// gatekeeper/guard who wrote one cannot edit or delete it afterwards;
/// only the main admin or a user with the gate:edit / gate:delete tick can.
class GateScreen extends StatefulWidget {
  const GateScreen({super.key, this.preset});

  /// Dashboard boxes: arrival = paddy in, nikas = rice out,
  /// saman = goods/tool. Null = full gate register (existing tab).
  final String? preset;
  @override
  State<GateScreen> createState() => _GateScreenState();
}

class _GateScreenState extends State<GateScreen> {
  late Future<({Json next, List<Json> entries, List<Json> varieties})> _load;
  // Record bar + list scope: today (daily record) or all gates.
  bool _todayOnly = true;
  String _varietyQuery = "";

  @override
  void initState() {
    super.initState();
    _load = _fetch();
  }

  Future<({Json next, List<Json> entries, List<Json> varieties})> _fetch() async {
    final api = Api.instance;
    final next = await api.gateNext(todayIso());
    final entries = await api.list("gate");
    var varieties = const <Json>[];
    try {
      varieties = await api.varieties();
    } catch (_) {
      // Variety dropdown simply stays empty without stock/gate permission.
    }
    entries.sort((a, b) {
      final d = strOf(b, ["date"]).compareTo(strOf(a, ["date"]));
      if (d != 0) return d;
      return numOf(a, ["gateNo"]).compareTo(numOf(b, ["gateNo"]));
    });
    return (next: next, entries: entries, varieties: varieties);
  }

  void _reload() => setState(() => _load = _fetch());

  Future<void> _openForm(List<Json> varieties, {Json? initial}) async {
    final s = AppScope.of(context).s;
    final saved = await pushAppPage<Json>(
      context,
      initial == null
          ? s.t("gate")
          : "${s.t("gateNo")} ${fmtNum(numOf(initial, ["gateNo"]))}",
      GateEntryForm(
        varieties: varieties,
        initial: initial,
        initialDirection:
            (widget.preset == "nikas" || widget.preset == "paddyNikasi")
                ? "out" : "in",
        initialCategory: widget.preset == "nikas" ? "rice" : "paddy",
        initialKind: widget.preset == "saman" ? "goods" : "stock",
      ),
    );
    if (saved != null && mounted) {
      showSnack(context,
          "${s.t("gateEntrySaved")} — ${s.t("gateNo")} ${fmtNum(numOf(saved, ["gateNo"]))}");
      _reload();
    }
  }

  Future<void> _detail(Json entry, List<Json> varieties) async {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user;
    final canEdit = user?.can("gate", "edit") ?? false;
    final canDelete = user?.can("gate", "delete") ?? false;
    final vehicles = jsonListOf(entry["vehicles"]);
    final action = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
            "${s.t("gateNo")} ${fmtNum(numOf(entry, ["gateNo"]))}  •  ${strOf(entry, ["date"])}"),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (strOf(entry, ["party"]).isNotEmpty)
                Text("${s.t("party")}: ${strOf(entry, ["party"])}",
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700)),
              Text(
                  "${strOf(entry, ["direction"]) == "out" ? s.t("goodsOut") : s.t("goodsIn")} — ${strOf(entry, ["goods"], "—")}"),
              if (strOf(entry, ["variety"]).isNotEmpty)
                Text("${s.t("variety")}: ${strOf(entry, ["variety"])}"),
              Text("${s.t("goodsDate")}: ${strOf(entry, ["goodsDate", "date"])}  •  ${s.t("entryDate")}: ${strOf(entry, ["entryDate", "date"])}"),
              if (strOf(entry, ["contractor"]).isNotEmpty)
                Text("${s.t("contractor")}: ${strOf(entry, ["contractor"])}"),
              if (strOf(entry, ["unloadingPlace"]).isNotEmpty)
                Text("${s.t("unloadingPlace")}: ${strOf(entry, ["unloadingPlace"])}"),
              if (numOf(entry, ["finalWeightKg"]) != 0)
                Text("${s.t("cutAmount")}: ${fmtNum(numOf(entry, ["cutTotalKg"]))} kg\n${s.t("finalWeight")}: ${fmtNum(numOf(entry, ["finalWeightMaund"]))} ${s.t("maund")} (${fmtNum(numOf(entry, ["finalWeightKg"]))} kg)",
                    style: const TextStyle(fontWeight: FontWeight.w900)),
              if (strOf(entry, ["editedLabelUr"]).isNotEmpty)
                Text(strOf(entry, ["editedLabelUr"]),
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: AppColors.gold)),
              if (strOf(entry, ["location"]) == "hodi")
                Text(s.t("loc_hodi")),
              if (strOf(entry, ["location"]) == "shed")
                Text(numOf(entry, ["chhataNumber"]) != 0
                    ? "${s.t("loc_shed")} — ${s.t("chhataNumber")} ${fmtNum(numOf(entry, ["chhataNumber"]))}"
                    : s.t("loc_shed")),
              const SizedBox(height: 8),
              for (final v in vehicles)
                Text(
                    "• ${strOf(v, ["vehicle"], "—")} — ${fmtNum(numOf(v, ["bags"]))} ${s.t("bags")} • ${fmtNum(numOf(v, ["kg"]))} kg"),
              const SizedBox(height: 8),
              Text(
                  "${s.t("bags")}: ${fmtNum(numOf(entry, ["bags", "qty"]))}  •  ${s.t("totalKg")}: ${fmtNum(numOf(entry, ["totalKg"]))}  •  ${fmtNum(numOf(entry, ["maund"]))} ${s.t("maund")}",
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(s.t("kgPerMaund"),
                  style: const TextStyle(color: AppColors.muted)),
              if (numOf(entry, ["sampleMoisture", "moisture"]) != 0)
                Text("${s.t("moisture")}: ${fmtNum(numOf(entry, ["sampleMoisture", "moisture"]))}"),
              if (numOf(entry, ["sampleCut", "cut"]) != 0)
                Text("${s.t("cutPercent")}: ${fmtNum(numOf(entry, ["sampleCut", "cut"]))}"),
              if (strOf(entry, ["kantaParchi"]).isNotEmpty)
                Text("${s.t("kantaParchi")}: ${strOf(entry, ["kantaParchi"])}"),
              if (numOf(entry, ["kantaWeightKg", "kantaWeight"]) != 0)
                Text("${s.t("kantaWeight")}: ${fmtNum(numOf(entry, ["kantaWeightKg", "kantaWeight"]))}"),
              if (strOf(entry, ["company"]).isNotEmpty)
                Text("${s.t("company")}: ${strOf(entry, ["company"])}"),
              if (numOf(entry, ["partyCutKg", "partyCutWeight"]) != 0)
                Text("${s.t("partyCutWeight")}: ${fmtNum(numOf(entry, ["partyCutKg", "partyCutWeight"]))}"),
              if (numOf(entry, ["companyCutKg", "companyCutWeight"]) != 0)
                Text("${s.t("companyCutWeight")}: ${fmtNum(numOf(entry, ["companyCutKg", "companyCutWeight"]))}"),
              if (strOf(entry, ["createdByName", "createdBy"]).isNotEmpty)
                Text(
                    "${s.t("createdBy")}: ${strOf(entry, ["createdByName", "createdBy"])}"),
              if (strOf(entry, ["note"]).isNotEmpty)
                Text("${s.t("note")}: ${strOf(entry, ["note"])}"),
              const SizedBox(height: 10),
              dataUriImage(entry["photo"]?.toString()),
              if (strOf(entry, ["samplePhoto"]).isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(s.t("samplePhoto"),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                dataUriImage(strOf(entry, ["samplePhoto"])),
              ],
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
          if (canDelete)
            TextButton(
                onPressed: () => Navigator.pop(c, "delete"),
                child: Text(s.t("delete"),
                    style: const TextStyle(color: AppColors.red))),
          if (canEdit)
            FilledButton(
                onPressed: () => Navigator.pop(c, "edit"),
                child: Text(s.t("edit"))),
          TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(s.t("close"))),
        ],
      ),
    );
    if (!mounted) return;
    if (action == "edit") {
      await _openForm(varieties, initial: entry);
    } else if (action == "delete") {
      final ok = await confirmDialog(context, s.t("confirmDelete"));
      if (!ok || !mounted) return;
      try {
        await Api.instance.remove("gate", "${entry["id"]}");
        if (mounted) _reload();
      } catch (e) {
        if (mounted) showSnack(context, "$e");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final canAdd = state.user?.can("gate", "add") ?? false;
    return FutureBuilder(
      future: _load,
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: ErrorRetry(error: snap.error!, onRetry: _reload),
          );
        }
        final data = snap.data;
        final allEntries = data?.entries ?? const <Json>[];
        bool presetMatch(Json e) => switch (widget.preset) {
              "arrival" => strOf(e, ["direction"]) != "out" &&
                  strOf(e, ["kind"], "stock") == "stock",
              "nikas" => strOf(e, ["direction"]) == "out" &&
                  strOf(e, ["category"], "paddy") == "rice",
              "paddyNikasi" => strOf(e, ["direction"]) == "out" &&
                  strOf(e, ["category"], "paddy") != "rice",
              "saman" => strOf(e, ["kind"]) == "goods" ||
                  strOf(e, ["kind"]) == "tool",
              _ => true,
            };
        final scoped = allEntries.where(presetMatch).where((e) =>
            _varietyQuery.isEmpty ||
            strOf(e, ["variety"]).toLowerCase().contains(_varietyQuery) ||
            strOf(e, ["party"]).toLowerCase().contains(_varietyQuery)).toList();
        final entries = _todayOnly
            ? scoped.where((e) => strOf(e, ["date"]) == todayIso()).toList()
            : scoped;
        final varieties = data?.varieties ?? const <Json>[];
        // ریکارڈ بار totals over the shown scope (arrived gates only).
        final arrived =
            entries.where((e) => strOf(e, ["direction"]) != "out").toList();
        final recordKg =
            arrived.fold<num>(0, (sum, e) => sum + numOf(e, ["totalKg"]));
        final recordMaund = arrived.fold<num>(
            0,
            (sum, e) =>
                sum +
                (numOf(e, ["maund"]) != 0
                    ? numOf(e, ["maund"])
                    : numOf(e, ["totalKg"]) / 40));
        return Column(children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView(padding: const EdgeInsets.all(16), children: [
            // Big automatic gate number for the next entry.
            Card(
              color: AppColors.deep,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.t("nextGateNo"),
                            style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 15,
                                fontWeight: FontWeight.w600)),
                        Text(
                            data == null
                                ? "…"
                                : fmtNum(numOf(data.next, ["gateNo"])),
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 56,
                                height: 1.1,
                                fontWeight: FontWeight.w900)),
                        Text("${todayIso()}  •  ${s.t("gateNumberAuto")}",
                            style: const TextStyle(color: Colors.white70)),
                      ],
                    ),
                  ),
                  const Icon(Icons.door_front_door_outlined,
                      color: AppColors.gold, size: 54),
                ]),
              ),
            ),
            const SizedBox(height: 14),
            if (canAdd)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: NewEntryButton(
                    onPressed: () => _openForm(varieties)),
              ),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: Text(s.t("gateRegister"),
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w800)),
              ),
              ChoiceChip(
                label: Text(s.t("today")),
                selected: _todayOnly,
                onSelected: (_) => setState(() => _todayOnly = true),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: Text(s.t("loc_all")),
                selected: !_todayOnly,
                onSelected: (_) => setState(() => _todayOnly = false),
              ),
            ]),
            const SizedBox(height: 10),
            TextField(
              decoration: InputDecoration(
                  hintText: "${s.t("variety")} / 1509",
                  prefixIcon: const Icon(Icons.search)),
              onChanged: (v) =>
                  setState(() => _varietyQuery = v.trim().toLowerCase()),
            ),
            if (_varietyQuery.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                "${s.t("variety")}: ${scoped.length} ${s.t("gateNo")} • ${fmtNum(scoped.fold<num>(0, (a, e) => a + numOf(e, ["bags", "qty"])))} ${s.t("bags")} • ${fmtNum(scoped.fold<num>(0, (a, e) => a + (numOf(e, ["finalWeightKg"]) != 0 ? numOf(e, ["finalWeightKg"]) : numOf(e, ["totalKg"]))))} kg",
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ],
            const SizedBox(height: 10),
            if (data != null && entries.isEmpty)
              EmptyState(message: s.t("noGateEntries")),
            for (final e in entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    onTap: () => _detail(e, varieties),
                    leading: CircleAvatar(
                      backgroundColor: AppColors.mint,
                      foregroundColor: AppColors.green,
                      child: Text(fmtNum(numOf(e, ["gateNo"])),
                          style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                    title: Text(
                      [
                        if (strOf(e, ["party"]).isNotEmpty)
                          strOf(e, ["party"]),
                        strOf(e, ["variety", "goods"], "—"),
                      ].join(" — "),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text([
                      "${s.t("gateNo")} ${fmtNum(numOf(e, ["gateNo"]))}",
                      strOf(e, ["date"]),
                      strOf(e, ["direction"]) == "out"
                          ? s.t("goodsOut")
                          : s.t("goodsIn"),
                      if (numOf(e, ["bags", "qty"]) != 0)
                        "${fmtNum(numOf(e, ["bags", "qty"]))} ${s.t("bags")}",
                      if (numOf(e, ["totalKg"]) != 0)
                        "${fmtNum(numOf(e, ["totalKg"]))} kg",
                      if (numOf(e, ["maund"]) != 0)
                        "${fmtNum(numOf(e, ["maund"]))} ${s.t("maund")}",
                      strOf(e, ["vehicle"]),
                      if (strOf(e, ["location"]) == "hodi") s.t("loc_hodi"),
                      if (strOf(e, ["location"]) == "shed")
                        numOf(e, ["chhataNumber"]) != 0
                            ? "${s.t("loc_shed")} — ${s.t("chhataNumber")} ${fmtNum(numOf(e, ["chhataNumber"]))}"
                            : s.t("loc_shed"),
                    ].where((x) => x.trim().isNotEmpty).join("  •  ")),
                    trailing: const Icon(Icons.lock_outline,
                        color: AppColors.gold, size: 20),
                  ),
                ),
              ),
              ]),
            ),
          ),
          // ریکارڈ بار — sticky bottom totals, sums as daily data adds.
          RecordBar(
              gates: arrived.length,
              totalKg: recordKg,
              totalMaund: recordMaund),
        ]);
      },
    );
  }
}

/// One repeatable vehicle row in the gate form.
class _VehicleRow {
  _VehicleRow({String vehicle = "", String bags = "", String kg = ""})
      : vehicle = TextEditingController(text: vehicle),
        bags = TextEditingController(text: bags),
        kg = TextEditingController(text: kg);
  final TextEditingController vehicle;
  final TextEditingController bags;
  final TextEditingController kg;
  void dispose() {
    vehicle.dispose();
    bags.dispose();
    kg.dispose();
  }
}

/// One extra rice-nikasi item in the SAME gate (variety/grade/B1...).
class _RiceItemRow {
  final variety = TextEditingController();
  final grade = TextEditingController(text: "مین چاول");
  final bags = TextEditingController();
  final sizeKg = TextEditingController(text: "50");
  final chhata = TextEditingController();
  final bagName = TextEditingController();
  String riceType = "sela";
  void dispose() {
    variety.dispose(); grade.dispose(); bags.dispose();
    sizeKg.dispose(); chhata.dispose(); bagName.dispose();
  }
}

/// Gate entry form — ONE row/entry, in Shan's exact field order
/// (2026-12-15): date, gate number (auto), party NAME only (no party
/// number), variety, vehicle number, location tap choice (ہودی پر /
/// شیڈ کے نیچے), چھٹہ نمبر (only when shed), bags, weight kg with live
/// maund (kg / 40). Bags suggest kg at 40 kg/bag until weight is typed
/// manually; both stay editable. Extra vehicles / goods / tool / photo /
/// note live below the main row. Gate number is assigned by the server.
class GateEntryForm extends StatefulWidget {
  const GateEntryForm({
    super.key,
    required this.varieties,
    this.initial,
    this.initialDirection = "in",
    this.initialKind = "stock",
    this.initialCategory = "paddy",
  });
  final List<Json> varieties;
  final Json? initial;
  final String initialDirection;
  final String initialKind;
  final String initialCategory;
  @override
  State<GateEntryForm> createState() => _GateEntryFormState();
}

class _GateEntryFormState extends State<GateEntryForm> {
  final _party = TextEditingController();
  final _goods = TextEditingController();
  final _newVariety = TextEditingController();
  final _bagSize = TextEditingController();
  final _note = TextEditingController();
  final _chhata = TextEditingController();
  final _vehicle = TextEditingController();
  final _moisture = TextEditingController();
  final _cut = TextEditingController();
  final _kantaParchi = TextEditingController();
  final _kantaWeight = TextEditingController();
  final _company = TextEditingController();
  final _partyCut = TextEditingController();
  final _companyCut = TextEditingController();
  final _bags = TextEditingController();
  final _rate = TextEditingController();
  final _paid = TextEditingController();
  final _payAccount = TextEditingController(text: "نقد");
  final _nikasiType = TextEditingController();
  final _contractor = TextEditingController();
  final _customPlace = TextEditingController();
  final _cutPerUnit = TextEditingController();
  final _cutReason = TextEditingController();
  final _supervisor = TextEditingController();
  final _customWork = TextEditingController();
  final _bagName = TextEditingController();
  final _riceTypeCustom = TextEditingController();
  final _sampleChilka = TextEditingController();
  final _sampleDagi = TextEditingController();
  final _sampleChawal = TextEditingController();
  final _sampleKamzor = TextEditingController();
  final _sampleChoba = TextEditingController();
  final _sampleSabz = TextEditingController();
  final _sampleExtraName = TextEditingController();
  final _sampleExtraValue = TextEditingController();
  String _selectedWeight = "company";
  String _labourWork = "ان لوڈنگ";
  String _category = "paddy";
  String _riceType = "sela";
  String _bardanaType = "plastic";
  List<String> _samplePhotos = [];
  List<Json> _packingRows = [];
  String _goodsDate = todayIso();
  int _cutUnit = 60;
  List<String> _contractorNames = const ["خان محمود"];
  final _kg = TextEditingController();
  final List<_VehicleRow> _extraVehicles = [];
  final List<_RiceItemRow> _riceItems = [];
  String _date = todayIso();
  String _direction = "in";
  String _location = "hodi";
  String _kind = "stock";
  String? _variety;
  bool _addingVariety = false;
  bool _kgManual = false;
  String? _photo;
  String? _samplePhoto;
  bool _saving = false;
  num? _nextGateNo;

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _direction = widget.initialDirection;
    _kind = widget.initialKind;
    _category = widget.initialCategory;
    if (_direction == "out") _labourWork = "لوڈنگ";
    if (init != null) {
      _date = strOf(init, ["date"], todayIso());
      _direction = strOf(init, ["direction"], "in");
      _kind = strOf(init, ["kind"],
          strOf(init, ["variety"]).isNotEmpty ? "stock" : "goods");
      _location = strOf(init, ["location"]).isEmpty
          ? "hodi"
          : strOf(init, ["location"]);
      if (numOf(init, ["chhataNumber"]) != 0) {
        _chhata.text = fmtNum(numOf(init, ["chhataNumber"]));
      }
      _party.text = strOf(init, ["party"]);
      _category = strOf(init, ["category"], _category);
      _selectedWeight = strOf(init, ["selectedWeight"], "company");
      _cutReason.text = strOf(init, ["cutReason"]);
      _supervisor.text = strOf(init, ["supervisor"]);
      _labourWork = strOf(init, ["labourWork"], _labourWork);
      _bagName.text = strOf(init, ["bagName", "brand"]);
      _bardanaType = strOf(init, ["bardanaType"], "plastic");
      _riceType = strOf(init, ["riceType"], "sela");
      _samplePhotos = [
        for (final x in (init["samplePhotos"] as List? ?? const [])) "$x",
        if (strOf(init, ["samplePhoto"]).isNotEmpty &&
            !(init["samplePhotos"] as List? ?? const [])
                .contains(strOf(init, ["samplePhoto"])))
          strOf(init, ["samplePhoto"]),
      ];
      final smp = sectionOf(init, ["sample"]);
      void setCtl(TextEditingController c, String k) {
        if (numOf(smp, [k]) != 0) c.text = fmtNum(numOf(smp, [k]));
      }
      setCtl(_sampleChilka, "chilka"); setCtl(_sampleDagi, "dagiDhan");
      setCtl(_sampleChawal, "chawal"); setCtl(_sampleKamzor, "kamzorDane");
      setCtl(_sampleChoba, "choba"); setCtl(_sampleSabz, "sabzDane");
      _contractor.text = strOf(init, ["contractor"]);
      _goodsDate = strOf(init, ["goodsDate", "date"], todayIso());
      _customPlace.text = strOf(init, ["unloadingPlace"]);
      if (numOf(init, ["cutKgPerUnit"]) != 0) {
        _cutPerUnit.text = fmtNum(numOf(init, ["cutKgPerUnit"]));
      }
      if (numOf(init, ["cutPerKg"]) == 40) _cutUnit = 40;
      if (numOf(init, ["ratePerMaund"]) != 0) _rate.text = fmtNum(numOf(init, ["ratePerMaund"]));
      _goods.text = strOf(init, ["goods"]);
      _nikasiType.text = strOf(init, ["nikasiType"]);
      _variety = strOf(init, ["variety"]).isEmpty
          ? null
          : strOf(init, ["variety"]);
      if (numOf(init, ["bagSizeKg"]) != 0) {
        _bagSize.text = fmtNum(numOf(init, ["bagSizeKg"]));
      }
      _note.text = strOf(init, ["note"]);
      _photo = init["photo"]?.toString();
      _samplePhoto = strOf(init, ["samplePhoto"]).isEmpty
          ? null
          : strOf(init, ["samplePhoto"]);
      if (numOf(init, ["sampleMoisture", "moisture"]) != 0) {
        _moisture.text = fmtNum(numOf(init, ["sampleMoisture", "moisture"]));
      }
      if (numOf(init, ["sampleCut", "cut"]) != 0) {
        _cut.text = fmtNum(numOf(init, ["sampleCut", "cut"]));
      }
      _kantaParchi.text = strOf(init, ["kantaParchiNo", "kantaParchi"]);
      if (numOf(init, ["kantaWeightKg", "kantaWeight"]) != 0) {
        _kantaWeight.text =
            fmtNum(numOf(init, ["kantaWeightKg", "kantaWeight"]));
      }
      _company.text = strOf(init, ["company"]);
      if (numOf(init, ["partyCutKg", "partyCutWeight"]) != 0) {
        _partyCut.text = fmtNum(numOf(init, ["partyCutKg", "partyCutWeight"]));
      }
      if (numOf(init, ["companyCutKg", "companyCutWeight"]) != 0) {
        _companyCut.text =
            fmtNum(numOf(init, ["companyCutKg", "companyCutWeight"]));
      }
      final vehicles = jsonListOf(init["vehicles"]);
      if (vehicles.isNotEmpty) {
        final first = vehicles.first;
        _vehicle.text = strOf(first, ["vehicle"]);
        if (numOf(first, ["bags"]) != 0) {
          _bags.text = fmtNum(numOf(first, ["bags"]));
        }
        if (numOf(first, ["kg"]) != 0) {
          _kg.text = fmtNum(numOf(first, ["kg"]));
          _kgManual = true;
        }
        for (final v in vehicles.skip(1)) {
          _extraVehicles.add(_VehicleRow(
            vehicle: strOf(v, ["vehicle"]),
            bags: numOf(v, ["bags"]) == 0 ? "" : fmtNum(numOf(v, ["bags"])),
            kg: numOf(v, ["kg"]) == 0 ? "" : fmtNum(numOf(v, ["kg"])),
          ));
        }
      } else {
        _vehicle.text = strOf(init, ["vehicle"]);
        if (numOf(init, ["bags", "qty"]) != 0) {
          _bags.text = fmtNum(numOf(init, ["bags", "qty"]));
        }
        if (numOf(init, ["totalKg"]) != 0) {
          _kg.text = fmtNum(numOf(init, ["totalKg"]));
          _kgManual = true;
        }
      }
    }
    if (init != null) {
      for (final it in jsonListOf(init["riceItems"]).skip(1)) {
        final r = _RiceItemRow();
        r.variety.text = strOf(it, ["variety"]);
        r.grade.text = strOf(it, ["grade"], "مین چاول");
        r.bags.text = numOf(it, ["bags"]) == 0 ? "" : fmtNum(numOf(it, ["bags"]));
        r.sizeKg.text = numOf(it, ["sizeKg"]) == 0 ? "50" : fmtNum(numOf(it, ["sizeKg"]));
        r.chhata.text = numOf(it, ["chhataNumber"]) == 0 ? "" : fmtNum(numOf(it, ["chhataNumber"]));
        r.bagName.text = strOf(it, ["bagName"]);
        r.riceType = strOf(it, ["riceType"], "sela");
        _riceItems.add(r);
      }
    }
    if (init == null) _refreshNext();
    _loadContractors();
    _loadPacking();
    _bagSize.addListener(() => setState(() {}));
  }

  Future<void> _loadContractors() async {
    try {
      final rows = await Api.instance.list("contractors");
      final names = <String>{
        "خان محمود",
        for (final r in rows)
          if (strOf(r, ["name"]).isNotEmpty) strOf(r, ["name"]),
        if (_contractor.text.trim().isNotEmpty) _contractor.text.trim(),
      }.toList();
      if (mounted) setState(() => _contractorNames = names);
    } catch (_) {}
  }

  Future<void> _loadPacking() async {
    try {
      final rows = await Api.instance.list("packing");
      if (mounted) setState(() => _packingRows = rows);
    } catch (_) {}
  }

  Future<void> _refreshNext() async {
    try {
      final next = await Api.instance.gateNext(_date);
      if (mounted) setState(() => _nextGateNo = numOf(next, ["gateNo"]));
    } catch (_) {
      // Preview only; the server still assigns the number on save.
    }
  }

  @override
  void dispose() {
    _party.dispose();
    _goods.dispose();
    _newVariety.dispose();
    _bagSize.dispose();
    _note.dispose();
    _chhata.dispose();
    _vehicle.dispose();
    _moisture.dispose();
    _cut.dispose();
    _kantaParchi.dispose();
    _kantaWeight.dispose();
    _company.dispose();
    _partyCut.dispose();
    _companyCut.dispose();
    _bags.dispose();
    _rate.dispose();
    _paid.dispose();
    _payAccount.dispose();
    _nikasiType.dispose();
    _contractor.dispose();
    _customPlace.dispose();
    _cutPerUnit.dispose();
    _cutReason.dispose(); _supervisor.dispose(); _customWork.dispose();
    _bagName.dispose(); _riceTypeCustom.dispose();
    _sampleChilka.dispose(); _sampleDagi.dispose(); _sampleChawal.dispose();
    _sampleKamzor.dispose(); _sampleChoba.dispose(); _sampleSabz.dispose();
    _sampleExtraName.dispose(); _sampleExtraValue.dispose();
    _kg.dispose();
    for (final v in _extraVehicles) {
      v.dispose();
    }
    for (final r in _riceItems) {
      r.dispose();
    }
    super.dispose();
  }

  num _num(TextEditingController c) => num.tryParse(c.text.trim()) ?? 0;

  /// Bags typed -> suggest weight at 40 kg per bag, until the weight is
  /// typed by hand. Maund is always kg / 40, shown live.
  void _onBagsChanged(String _) => setState(() {}); // fix80 bags estimate only

  ({num bags, num kg, num maund}) get _totals {
    var bags = _num(_bags);
    var kg = _num(_kg);
    final size = _num(_bagSize);
    for (final v in _extraVehicles) {
      final b = _num(v.bags);
      bags += b;
      kg += _num(v.kg) != 0 ? _num(v.kg) : b * size;
    }
    return (bags: bags, kg: kg, maund: kg / 40);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date) ?? now,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 1),
    );
    if (picked != null) {
      setState(() => _date = isoOf(picked));
      if (widget.initial == null) _refreshNext();
    }
  }

  Future<void> _save() async {
    final s = AppScope.of(context).s;
    final variety = _addingVariety
        ? _newVariety.text.trim()
        : (_kind == "stock" ? (_variety ?? "") : "");
    if (_kind == "stock" && variety.isEmpty) {
      showSnack(context, s.t("selectVariety"));
      return;
    }
    if (_kind == "stock" && _party.text.trim().isEmpty) {
      showSnack(context, s.t("partyName"));
      return;
    }
    if (_kind == "stock" &&
        _location == "shed" &&
        _chhata.text.trim().isEmpty) {
      showSnack(context, s.t("chhataRequired"));
      return;
    }
    if (_kind != "stock" && _goods.text.trim().isEmpty) {
      showSnack(context, s.t("goods"));
      return;
    }
    setState(() => _saving = true);
    try {
      final typedSize = _num(_bagSize);
      // Weight suggested from bags means 40 kg per bag.
      final size = typedSize != 0
          ? typedSize
          : (!_kgManual && _num(_bags) != 0 ? 40 : 0);
      final cutPerUnit = _num(_cutPerUnit);
      // fix81: selected weight - cut = final; that is the stock kg.
      final selKg = _selectedWeight == "party" && _num(_partyCut) > 0
          ? _num(_partyCut) : _num(_companyCut);
      final cutKg = selKg > 0 && cutPerUnit > 0
          ? selKg / _cutUnit * cutPerUnit : 0;
      if (selKg > 0) _kg.text = fmtNum(selKg - cutKg);
      final payload = <String, dynamic>{
        "date": _date,
        "goodsDate": _goodsDate,
        "entryDate": widget.initial == null
            ? todayIso()
            : strOf(widget.initial!, ["entryDate", "date"], todayIso()),
        "contractor": _contractor.text.trim(),
        "unloadingPlace": _location == "shed"
            ? "شیڈ کے نیچے"
            : _location == "hodi"
                ? "ہودی پر"
                : _customPlace.text.trim(),
        "cutPerKg": cutPerUnit > 0 ? _cutUnit : null,
        "cutKgPerUnit": cutPerUnit > 0 ? cutPerUnit : null,
        "forwardWeight": cutPerUnit > 0 ? "afterCut" : _selectedWeight,
        "selectedWeight": _selectedWeight,
        "cutReason": _cutReason.text.trim(),
        "supervisor": _supervisor.text.trim(),
        "labourWork": _customWork.text.trim().isNotEmpty
            ? _customWork.text.trim() : _labourWork,
        "category": _category,
        "riceType": _category == "rice"
            ? (_riceTypeCustom.text.trim().isNotEmpty
                ? _riceTypeCustom.text.trim() : _riceType) : "",
        "bagName": _bagName.text.trim(),
        "brand": _bagName.text.trim(),
        "bardanaType": _bardanaType,
        "samplePhotos": _samplePhotos,
        "direction": _direction,
        "kind": _kind,
        "party": _party.text.trim(),
        "goods": _goods.text.trim().isEmpty ? variety : _goods.text.trim(),
        "variety": variety,
        "nikasiType": _nikasiType.text.trim(),
        // One gate, many rice items; totals separate by packing below.
        if (_category == "rice" && _direction == "out")
          "riceItems": [
            {
              "variety": variety,
              "riceType": _riceTypeCustom.text.trim().isNotEmpty
                  ? _riceTypeCustom.text.trim() : _riceType,
              "grade": "مین چاول",
              "bags": _num(_bags),
              "sizeKg": size == 0 ? null : size,
              "totalKg": _num(_kg) != 0 ? _num(_kg) : _num(_bags) * size,
              "bagName": _bagName.text.trim(),
              "bardanaType": _bardanaType,
              "location": _location,
              "chhataNumber": num.tryParse(_chhata.text.trim()),
            },
            for (final r in _riceItems)
              if (r.variety.text.trim().isNotEmpty && _num(r.bags) > 0)
                {
                  "variety": r.variety.text.trim(),
                  "riceType": r.riceType,
                  "grade": r.grade.text.trim(),
                  "bags": _num(r.bags),
                  "sizeKg": _num(r.sizeKg),
                  "totalKg": _num(r.bags) * _num(r.sizeKg),
                  "bagName": r.bagName.text.trim(),
                  "bardanaType": _bardanaType,
                  "location": _location,
                  "chhataNumber": num.tryParse(r.chhata.text.trim()),
                },
          ],
        "bagSizeKg": size == 0 ? null : size,
        "vehicles": [
          if (_vehicle.text.trim().isNotEmpty ||
              _num(_bags) != 0 ||
              _num(_kg) != 0)
            {
              "vehicle": _vehicle.text.trim(),
              "bags": _num(_bags),
              "bagSizeKg": size == 0 ? null : size,
              "kg": _num(_kg) == 0 ? null : _num(_kg),
            },
          for (final v in _extraVehicles)
            if (v.vehicle.text.trim().isNotEmpty ||
                _num(v.bags) != 0 ||
                _num(v.kg) != 0)
              {
                "vehicle": v.vehicle.text.trim(),
                "bags": _num(v.bags),
                "bagSizeKg": typedSize == 0 ? null : typedSize,
                "kg": _num(v.kg) == 0 ? null : _num(v.kg),
              },
        ],
        "location": _location,
        "chhataNumber": num.tryParse(_chhata.text.trim()),
        "photo": _photo,
        "sampleMoisture": _num(_moisture) == 0 ? null : _num(_moisture),
        "sampleCut": _num(_cut) == 0 ? null : _num(_cut),
        "samplePhoto": _samplePhoto,
        "kantaParchiNo": _kantaParchi.text.trim(),
        "kantaWeight": _num(_kantaWeight) == 0 ? null : _num(_kantaWeight),
        "company": _company.text.trim(),
        "partyWeightKg": _num(_partyCut) == 0 ? null : _num(_partyCut),
        "companyWeightKg": _num(_companyCut) == 0 ? null : _num(_companyCut),
        "sample": {
          "moisture": _num(_moisture) == 0 ? null : _num(_moisture),
          "cut": _num(_cut) == 0 ? null : _num(_cut),
          "chilka": _num(_sampleChilka) == 0 ? null : _num(_sampleChilka),
          "dagiDhan": _num(_sampleDagi) == 0 ? null : _num(_sampleDagi),
          "chawal": _num(_sampleChawal) == 0 ? null : _num(_sampleChawal),
          "kamzorDane": _num(_sampleKamzor) == 0 ? null : _num(_sampleKamzor),
          "choba": _num(_sampleChoba) == 0 ? null : _num(_sampleChoba),
          "sabzDane": _num(_sampleSabz) == 0 ? null : _num(_sampleSabz),
          "extra": _sampleExtraName.text.trim().isEmpty
              ? {} : {_sampleExtraName.text.trim(): _sampleExtraValue.text.trim()},
          "photos": _samplePhotos,
          "image": _samplePhotos.isEmpty ? _samplePhoto : _samplePhotos.first,
        },
        "ratePerMaund": 0, // fix80 no rate in paddy stock
        "note": _note.text.trim(),
      };
      final res = widget.initial == null
          ? await Api.instance.create("gate", payload)
          : await Api.instance
              .update("gate", "${widget.initial!["id"]}", payload);
      final item = res["item"] is Map
          ? (res["item"] as Map).cast<String, dynamic>()
          : res;
      if (mounted) Navigator.pop(context, item);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// One of the two big location tap options: ہودی پر / شیڈ کے نیچے.
  Widget _locationOption(String value, String label, IconData icon) {
    final selected = _location == value;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _location = value),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          height: 62,
          decoration: BoxDecoration(
            color: selected ? AppColors.deep : AppColors.mint,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: selected ? AppColors.gold : AppColors.green,
                width: selected ? 2 : 1),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 20,
                  color: selected ? AppColors.gold : AppColors.green),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: selected ? Colors.white : AppColors.green)),
              ),
              if (selected) ...[
                const SizedBox(width: 4),
                const Icon(Icons.check_circle,
                    size: 18, color: AppColors.gold),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // fix81 sample page: moisture top, gate/party, 65kg packs, chilka,
  // dagi dhan, chawal, kamzor dane, choba, sabz dane, add more, photos.
  void _openSample() {
    final s = AppScope.of(context).s;
    final selKg = _selectedWeight == "party" && _num(_partyCut) > 0
        ? _num(_partyCut) : _num(_companyCut);
    showModalBottomSheet<void>(
      context: context, isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSt) => SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
                left: 16, right: 16, top: 16,
                bottom: MediaQuery.of(sheet).viewInsets.bottom + 16),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(s.t("sample"),
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 10),
                  TextField(controller: _moisture,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: s.t("moisture"))),
                  const SizedBox(height: 10),
                  Text("${s.t("gateNo")}: ${_nextGateNo == null ? "…" : fmtNum(_nextGateNo!)}  •  ${s.t("partyName")}: ${_party.text}",
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (selKg > 0)
                    Text("${s.t("packs65")}: ${fmtNum(selKg / 65)}",
                        style: const TextStyle(color: AppColors.green,
                            fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  for (final (ctl, key) in [
                    (_sampleChilka, "chilka"), (_sampleDagi, "dagiDhan"),
                    (_sampleChawal, "chawalSample"),
                    (_sampleKamzor, "kamzorDane"), (_sampleChoba, "choba"),
                    (_sampleSabz, "sabzDane"),
                  ]) ...[
                    TextField(controller: ctl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(labelText: s.t(key))),
                    const SizedBox(height: 10),
                  ],
                  Row(children: [
                    Expanded(child: TextField(controller: _sampleExtraName,
                        decoration: InputDecoration(labelText: s.t("addSampleItem")))),
                    const SizedBox(width: 10),
                    Expanded(child: TextField(controller: _sampleExtraValue,
                        decoration: InputDecoration(labelText: s.t("quantity")))),
                  ]),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final ph in _samplePhotos)
                      SizedBox(width: 90, child: dataUriImage(ph, height: 80)),
                  ]),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final uri = await pickImageDataUri(sheet);
                      if (uri != null) {
                        setSt(() => _samplePhotos = [..._samplePhotos, uri]);
                        setState(() {});
                      }
                    },
                    icon: const Icon(Icons.add_a_photo_outlined),
                    label: Text("${s.t("samplePhotos")} — ${s.t("addPhoto")}"),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                      onPressed: () => Navigator.pop(sheet),
                      child: Text(s.t("save"))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _weightCard(String which, String label,
      TextEditingController ctl, dynamic s) {
    final selected = _selectedWeight == which;
    final kg = _num(ctl);
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedWeight = which),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? AppColors.green : AppColors.mint,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: selected ? AppColors.gold : AppColors.green,
                width: selected ? 3 : 1),
          ),
          child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (selected)
                const Icon(Icons.check_circle, color: AppColors.gold, size: 18),
              const SizedBox(width: 4),
              Flexible(child: Text(label,
                  style: TextStyle(fontWeight: FontWeight.w900,
                      color: selected ? Colors.white : AppColors.green))),
            ]),
            const SizedBox(height: 8),
            TextField(controller: ctl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18,
                    color: selected ? Colors.white : AppColors.ink),
                decoration: const InputDecoration(suffixText: "kg"),
                onChanged: (_) => setState(() {})),
            if (kg > 0)
              Text("${fmtNum(kg / 40)} ${s.t("maund")}",
                  style: TextStyle(fontSize: 13,
                      color: selected ? Colors.white70 : AppColors.muted)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final editing = widget.initial != null;
    final isRice = _category == "rice";
    // Paddy varieties only — no rice/sela/steam in paddy (Shan).
    final paddyVars = <String>{
      "1509", "سپر", "C9", "IRRI-9", "1847",
      for (final v in widget.varieties)
        if (strOf(v, ["category"], "paddy") != "rice" &&
            !["سیلہ", "اسٹیم", "براؤن رائس", "sela", "steam", "brown",
              "سپر باسمتی", "کائنات", "1121", "IRRI-6"]
                .contains(strOf(v, ["name"])))
          strOf(v, ["name"]),
      if ((_variety ?? "").isNotEmpty) _variety!,
    }.where((e) => e.isNotEmpty).toList();
    final selKg = _selectedWeight == "party" && _num(_partyCut) > 0
        ? _num(_partyCut) : _num(_companyCut);
    final cutKg = selKg > 0 && _num(_cutPerUnit) > 0
        ? selKg / _cutUnit * _num(_cutPerUnit) : 0;
    final finalKg = selKg - cutKg;
    // Rice nikasi: only types actually made for this variety.
    final madeTypes = <String>{
      for (final pk in _packingRows)
        if (strOf(pk, ["variety"]) == (_variety ?? ""))
          strOf(pk, ["riceType"]),
    }.where((e) => e.isNotEmpty).toSet();
    final madeChhatas = <String>{
      for (final pk in _packingRows)
        if (strOf(pk, ["variety"]) == (_variety ?? "") &&
            numOf(pk, ["chhataNumber"]) != 0)
          fmtNum(numOf(pk, ["chhataNumber"])),
    }.toList();
    Widget gap([double h = 12]) => SizedBox(height: h);
    return ListView(padding: const EdgeInsets.all(16), children: [
      // Gate number automatic on top.
      Card(color: AppColors.deep, child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          Expanded(child: Text(editing ? s.t("gateNo") : s.t("nextGateNo"),
              style: const TextStyle(color: Colors.white70,
                  fontSize: 15, fontWeight: FontWeight.w600))),
          Text(editing ? fmtNum(numOf(widget.initial!, ["gateNo"]))
              : (_nextGateNo == null ? "…" : fmtNum(_nextGateNo!)),
              style: const TextStyle(color: Colors.white, fontSize: 34,
                  height: 1.1, fontWeight: FontWeight.w900)),
          const SizedBox(width: 10),
          const Icon(Icons.lock_outline, color: AppColors.gold, size: 22),
        ]),
      )),
      gap(),
      Row(children: [
        Expanded(child: OutlinedButton.icon(
          onPressed: editing ? null : _pickDate,
          icon: const Icon(Icons.calendar_month_outlined, size: 20),
          label: Text("${s.t("date")}: $_date"),
        )),
        const SizedBox(width: 8),
        Expanded(child: OutlinedButton.icon(
          onPressed: () async {
            final picked = await showDatePicker(context: context,
                initialDate: DateTime.tryParse(_goodsDate) ?? DateTime.now(),
                firstDate: DateTime(DateTime.now().year - 2),
                lastDate: DateTime(DateTime.now().year + 1));
            if (picked != null) setState(() => _goodsDate = isoOf(picked));
          },
          icon: const Icon(Icons.event_outlined, size: 20),
          label: Text("${s.t("goodsDate")}: $_goodsDate"),
        )),
      ]),
      gap(),
      // 1 party name, 2 kanta parchi, 3 variety
      TextField(controller: _party,
          decoration: InputDecoration(labelText: s.t("partyName"),
              suffixIcon: VoiceButton(controller: _party))),
      gap(),
      TextField(controller: _kantaParchi,
          decoration: InputDecoration(labelText: s.t("kantaParchi"))),
      gap(),
      Text(s.t("variety"),
          style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final v in paddyVars)
          ChoiceChip(label: Text(v),
              selected: !_addingVariety && _variety == v,
              onSelected: (_) => setState(() {
                    _addingVariety = false; _variety = v;
                  })),
        ChoiceChip(label: Text(s.t("addVariety")),
            selected: _addingVariety,
            onSelected: (_) => setState(() => _addingVariety = true)),
      ]),
      if (_addingVariety) ...[
        gap(),
        TextField(controller: _newVariety,
            decoration: InputDecoration(labelText: s.t("newVariety"))),
      ],
      gap(),
      if (isRice) ...[
        // Variety ke andar chawal ki qismein: sela/steam/brown/add.
        Text(s.t("riceType"),
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in ["sela", "steam", "brown"])
            if (madeTypes.isEmpty || madeTypes.contains(t))
              ChoiceChip(label: Text(s.t(t)),
                  selected: _riceTypeCustom.text.trim().isEmpty &&
                      _riceType == t,
                  onSelected: (_) => setState(() {
                        _riceType = t; _riceTypeCustom.clear();
                      })),
          for (final t in madeTypes)
            if (!["sela", "steam", "brown"].contains(t))
              ChoiceChip(label: Text(t),
                  selected: _riceType == t,
                  onSelected: (_) => setState(() => _riceType = t)),
        ]),
        gap(),
        TextField(controller: _riceTypeCustom,
            decoration: InputDecoration(labelText: s.t("addRiceType")),
            onChanged: (_) => setState(() {})),
        gap(),
        Text("${s.t("bagSize")} (kg)",
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final size in [25, 50, 100])
            ChoiceChip(label: Text("$size kg"),
                selected: _num(_bagSize) == size,
                onSelected: (_) =>
                    setState(() => _bagSize.text = "$size")),
        ]),
        gap(),
        TextField(controller: _bagSize,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: "${s.t("bagSize")} (kg)")),
        gap(),
        Wrap(spacing: 8, children: [
          for (final (v, label) in [
            ("plastic", "پلاسٹک"), ("jute", "بوری")])
            ChoiceChip(label: Text(label),
                selected: _bardanaType == v,
                onSelected: (_) => setState(() => _bardanaType = v)),
        ]),
        gap(),
        TextField(controller: _bagName,
            decoration: InputDecoration(labelText: s.t("bagName"))),
        gap(),
        if (_photo != null && _photo!.isNotEmpty) ...[
          dataUriImage(_photo), gap(),
        ],
        OutlinedButton.icon(
          onPressed: () async {
            final uri = await pickImageDataUri(context);
            if (uri != null && mounted) setState(() => _photo = uri);
          },
          icon: const Icon(Icons.add_a_photo_outlined),
          label: Text(s.t("bardanaPhoto")),
        ),
        gap(),
        Text(s.t("selectChhatta"),
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final c in madeChhatas)
            ChoiceChip(label: Text("${s.t("chhataNumber")} $c"),
                selected: _chhata.text == c,
                onSelected: (_) => setState(() => _chhata.text = c)),
        ]),
        gap(),
        TextField(controller: _chhata,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: s.t("chhataNumber"))),
        gap(),
        Row(children: [
          Expanded(child: TextField(controller: _bags,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: s.t("bagsPlural")),
              onChanged: (_) => setState(() {}))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: _kg,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: s.t("weightKg")),
              onChanged: (_) => setState(() => _kgManual = true))),
        ]),
        gap(),
        if (_direction == "out") ...[
          // ONE gate, MANY items: varieties, B1 B2 B3 etc.
          Text(s.t("riceNikasiItems"),
              style: const TextStyle(fontWeight: FontWeight.w900,
                  color: AppColors.rice)),
          const SizedBox(height: 8),
          for (var i = 0; i < _riceItems.length; i++) ...[
            Card(child: Padding(padding: const EdgeInsets.all(12),
              child: Column(children: [
                Row(children: [
                  Expanded(child: TextField(controller: _riceItems[i].variety,
                      decoration: InputDecoration(labelText: s.t("variety"), isDense: true))),
                  IconButton(icon: const Icon(Icons.delete_outline,
                      color: AppColors.red),
                    onPressed: () => setState(
                        () => _riceItems.removeAt(i).dispose())),
                ]),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final rt in ["sela", "steam", "brown"])
                    ChoiceChip(label: Text(s.t(rt),
                        style: TextStyle(color: _riceItems[i].riceType == rt ? Colors.white : null,
                            fontWeight: FontWeight.w800)),
                      selected: _riceItems[i].riceType == rt,
                      selectedColor: AppColors.green,
                      onSelected: (_) => setState(() => _riceItems[i].riceType = rt)),
                  for (final g in ["مین چاول", "B1", "B2", "B3", "شارٹ گرین", "داغی چاول"])
                    ChoiceChip(label: Text(g,
                        style: TextStyle(color: _riceItems[i].grade.text == g ? Colors.white : null,
                            fontWeight: FontWeight.w800)),
                      selected: _riceItems[i].grade.text == g,
                      selectedColor: AppColors.green,
                      onSelected: (_) => setState(() => _riceItems[i].grade.text = g)),
                ]),
                const SizedBox(height: 8),
                TextField(controller: _riceItems[i].grade,
                    decoration: InputDecoration(labelText: "+ ${s.t("customGrade")}", isDense: true),
                    onChanged: (_) => setState(() {})),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: _riceItems[i].bags,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: s.t("bagsPlural"), isDense: true),
                      onChanged: (_) => setState(() {}))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _riceItems[i].sizeKg,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(labelText: "${s.t("bagSize")} (kg)", isDense: true),
                      onChanged: (_) => setState(() {}))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _riceItems[i].chhata,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(labelText: s.t("chhataNumber"), isDense: true))),
                ]),
                const SizedBox(height: 8),
                TextField(controller: _riceItems[i].bagName,
                    decoration: InputDecoration(labelText: s.t("bagName"), isDense: true)),
              ]))),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            onPressed: () => setState(() => _riceItems.add(_RiceItemRow())),
            icon: const Icon(Icons.add, size: 18),
            label: Text(s.t("addRiceItem"))),
          const SizedBox(height: 10),
          // Totals below, separate by packing size.
          Builder(builder: (context) {
            final byPack = <String, (num, num)>{};
            void add(num size, num bags) {
              if (bags <= 0) return;
              final k = size == 0 ? "—" : fmtNum(size);
              final cur = byPack[k] ?? (0, 0);
              byPack[k] = (cur.$1 + bags, cur.$2 + bags * size);
            }
            add(_num(_bagSize), _num(_bags));
            for (final r in _riceItems) {
              add(_num(r.sizeKg), _num(r.bags));
            }
            final totalBags = byPack.values.fold<num>(0, (a, v) => a + v.$1);
            final totalKg = byPack.values.fold<num>(0, (a, v) => a + v.$2);
            return Card(color: AppColors.riceBg, child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.t("packingWiseTotal"),
                      style: const TextStyle(fontWeight: FontWeight.w900,
                          color: AppColors.rice)),
                  const SizedBox(height: 6),
                  for (final e in byPack.entries)
                    Text("${e.key} kg: ${fmtNum(e.value.$1)} ${s.t("bagsPlural")}  •  ${fmtNum(e.value.$2)} kg",
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                  const Divider(),
                  Text("${s.t("grandTotal")}: ${fmtNum(totalBags)} ${s.t("bagsPlural")}  •  "
                      "${fmtNum(totalKg)} kg  •  ${fmtNum(totalKg / 40)} ${s.t("maund")}",
                      style: const TextStyle(fontSize: 17,
                          fontWeight: FontWeight.w900, color: AppColors.rice)),
                ]),
            ));
          }),
          gap(),
        ],
      ] else ...[
        // Company / party weight, tap = green selected, maund small.
        Text(s.t("tapWeightSelect"),
            style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 6),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _weightCard("company", s.t("companyWeight"), _companyCut, s),
          const SizedBox(width: 10),
          _weightCard("party", s.t("partyWeight"), _partyCut, s),
        ]),
        gap(),
        // Cut: 40 / 60 / add unit, cut per unit, reason.
        Wrap(spacing: 8, children: [
          for (final u in [40, 60])
            ChoiceChip(label: Text("$u kg"),
                selected: _cutUnit == u,
                onSelected: (_) => setState(() => _cutUnit = u)),
          if (_cutUnit != 40 && _cutUnit != 60)
            ChoiceChip(label: Text("$_cutUnit kg"), selected: true,
                onSelected: (_) {}),
        ]),
        gap(),
        Row(children: [
          Expanded(child: TextField(
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: s.t("cutUnitCustom")),
              onChanged: (v) {
                final n = int.tryParse(v.trim());
                if (n != null && n > 0) setState(() => _cutUnit = n);
              })),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: _cutPerUnit,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: s.t("cutPerUnit")),
              onChanged: (_) => setState(() {}))),
        ]),
        gap(),
        TextField(controller: _cutReason,
            decoration: InputDecoration(labelText: s.t("cutReason"))),
        gap(),
        // Final weight big.
        Card(color: AppColors.mint, child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text("${s.t("cutAmount")}: ${fmtNum(cutKg)} kg",
                style: const TextStyle(fontWeight: FontWeight.w700)),
            Text("${s.t("finalWeight")}: ${fmtNum(finalKg)} kg",
                style: const TextStyle(fontSize: 28,
                    fontWeight: FontWeight.w900, color: AppColors.green)),
            Text("${fmtNum(finalKg / 40)} ${s.t("maund")}  •  "
                "${s.t("bags40")}: ${fmtNum(finalKg / 40)}  •  "
                "${s.t("bags65")}: ${fmtNum(finalKg / 65)}",
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ]),
        )),
        gap(),
        // Location shed / hodi / add place.
        Text(s.t("stockLocation"),
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 6),
        Row(children: [
          _locationOption("shed", s.t("loc_shed"), Icons.warehouse_outlined),
          const SizedBox(width: 10),
          _locationOption("hodi", s.t("loc_hodi"), Icons.wb_sunny_outlined),
        ]),
        gap(8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final place in AppConfigCache.nameList(
              "unloadingPlaces", const ["شیڈ کے نیچے", "ہودی پر"]))
            if (place != "شیڈ کے نیچے" && place != "ہودی پر")
              ChoiceChip(label: Text(place),
                  selected: _location == place,
                  onSelected: (_) => setState(() {
                        _location = place; _customPlace.text = place;
                      })),
        ]),
        gap(8),
        TextField(controller: _customPlace,
            decoration: InputDecoration(labelText: s.t("newUnloadingPlace")),
            onChanged: (v) => setState(() {
                  if (v.trim().isNotEmpty) _location = v.trim();
                })),
        if (_location == "shed") ...[
          gap(),
          TextField(controller: _chhata,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: s.t("chhataNumber"))),
        ],
        gap(),
        TextField(controller: _bags,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: s.t("bagsEstimate")),
            onChanged: _onBagsChanged),
        gap(),
      ],
      // Contractor + work under it.
      DropdownButtonFormField<String>(
        initialValue: _contractorNames.contains(_contractor.text.trim())
            ? _contractor.text.trim() : null,
        decoration: InputDecoration(labelText: s.t("contractor")),
        items: [
          for (final n in _contractorNames)
            DropdownMenuItem(value: n, child: Text(n)),
        ],
        onChanged: (v) => setState(() => _contractor.text = v ?? ""),
      ),
      gap(8),
      TextField(controller: _contractor,
          decoration: InputDecoration(labelText: s.t("contractor"),
              hintText: "خان محمود",
              suffixIcon: VoiceButton(controller: _contractor))),
      gap(),
      Text(s.t("labourWork"),
          style: const TextStyle(fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final w in ["لوڈنگ", "ان لوڈنگ", "شفٹنگ", "پیکنگ", "سکھائی"])
          ChoiceChip(label: Text(w),
              selected: _customWork.text.trim().isEmpty && _labourWork == w,
              onSelected: (_) => setState(() {
                    _labourWork = w; _customWork.clear();
                  })),
      ]),
      gap(),
      TextField(controller: _customWork,
          decoration: InputDecoration(labelText: s.t("addWork")),
          onChanged: (_) => setState(() {})),
      gap(),
      TextField(controller: _vehicle,
          decoration: InputDecoration(labelText: s.t("vehicleNo"),
              suffixIcon: VoiceButton(controller: _vehicle))),
      gap(),
      TextField(controller: _supervisor,
          decoration: InputDecoration(labelText: s.t("supervisor"))),
      gap(),
      // Sample button opens sample page.
      OutlinedButton.icon(
        onPressed: _openSample,
        icon: const Icon(Icons.science_outlined),
        label: Text("${s.t("sample")}"
            "${_samplePhotos.isEmpty ? "" : " (${_samplePhotos.length})"}"),
      ),
      gap(),
      ExpansionTile(
        title: Text(s.t("note")),
        children: [
          TextField(controller: _note, maxLines: 2,
              decoration: InputDecoration(labelText: s.t("note"))),
          gap(),
          if (!isRice && _photo != null && _photo!.isNotEmpty)
            dataUriImage(_photo),
          OutlinedButton.icon(
            onPressed: () async {
              final uri = await pickImageDataUri(context);
              if (uri != null && mounted) setState(() => _photo = uri);
            },
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(s.t("goodsPhoto")),
          ),
          gap(),
          Row(children: [
            Expanded(child: DropdownButtonFormField<String>(
              initialValue: _direction,
              decoration: InputDecoration(labelText: s.t("direction")),
              items: [
                DropdownMenuItem(value: "in", child: Text(s.t("cameIn"))),
                DropdownMenuItem(value: "out", child: Text(s.t("wentOut"))),
              ],
              onChanged: (v) => setState(() => _direction = v ?? "in"),
            )),
            const SizedBox(width: 10),
            Expanded(child: DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: InputDecoration(labelText: s.t("stockCategories")),
              items: [
                DropdownMenuItem(value: "paddy", child: Text(s.t("cat_paddy"))),
                DropdownMenuItem(value: "rice", child: Text(s.t("cat_rice"))),
              ],
              onChanged: (v) => setState(() => _category = v ?? "paddy"),
            )),
          ]),
        ],
      ),
      gap(),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? "…" : s.t("saveGateEntry")),
      ),
      const SizedBox(height: 24),
    ]);
  }
}
