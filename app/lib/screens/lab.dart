import "package:flutter/material.dart";
import "../api.dart";
import "../models.dart";
import "../widgets.dart";
import "demo_common.dart";
import "module_screen.dart";

/// لیب — دھان/چاول سیمپل تفصیل، لاٹ نمبر + کہاں پڑا ہے، لاٹ رجسٹر۔
class LabScreen extends StatelessWidget {
  const LabScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    FieldSpec pct(String n, String k) =>
        FieldSpec(n, s.t(k), type: FieldType.number);
    String loc(Json r) {
      final v = strOf(r, ["location"]);
      if (v == "hodi") return s.t("hodi");
      if (v == "shed") return "${s.t("shed")} ${s.t("chhattaNo")} ${strOf(r, ["chhattaNo"])}";
      if (v == "godown") return s.t("godown");
      return strOf(r, ["locationNote"]);
    }
    return ModuleScreen(
      module: "lab", title: s.t("lab"), showPhoto: true,
      extraTop: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            icon: const Icon(Icons.grass_outlined),
            label: Text(s.t("paddySampleReport")),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const LabReportScreen(kind: "paddy"))),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.rice_bowl_outlined),
            label: Text(s.t("riceSampleReport")),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const LabReportScreen(kind: "rice"))),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.calendar_month_outlined),
            label: Text(s.t("dailyLabReport")),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const LabReportScreen(kind: "daily"))),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.category_outlined),
            label: Text(s.t("varietyLabReport")),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const LabReportScreen(kind: "variety"))),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.output_outlined),
            label: Text(s.t("nikasiLabReport")),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const LabReportScreen(kind: "nikasi"))),
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.inventory_2_outlined),
            label: Text(s.t("lotRegister")),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const LabLotRegisterScreen())),
          ),
        ]),
      ),
      fields: [
        FieldSpec("date", s.t("date"), type: FieldType.date,
            required: true, defaultValue: todayIso()),
        FieldSpec("sampleKind", s.t("sampleKind"), type: FieldType.dropdown,
            defaultValue: "paddy",
            options: [("paddy", s.t("paddySample")), ("rice", s.t("riceSample"))]),
        FieldSpec("gateNo", s.t("gateNo"), type: FieldType.number),
        FieldSpec("party", s.t("partyName")),
        FieldSpec("variety", s.t("variety")),
        FieldSpec("riceType", s.t("riceType"), type: FieldType.dropdown,
            options: [("", "—"), ("sela", s.t("sela")), ("steam", s.t("steam")), ("brown", s.t("brown")), ("other", s.t("otherPlace"))]),
        FieldSpec("grade", s.t("grade"), type: FieldType.dropdown,
            options: [("", "—"), ("مین چاول", "مین چاول"), ("B1", "B1"), ("B2", "B2"),
              ("B3", "B3"), ("شارٹ گرین", "شارٹ گرین"), ("نکو", "نکو"), ("داغی چاول", "داغی چاول")]),
        FieldSpec("lotNo", s.t("lotNo")),
        FieldSpec("location", s.t("lotLocation"), type: FieldType.dropdown,
            options: [("", "—"), ("hodi", s.t("hodi")), ("shed", s.t("shed")),
              ("godown", s.t("godown")), ("other", s.t("otherPlace"))]),
        FieldSpec("chhattaNo", s.t("chhattaNo")),
        FieldSpec("locationNote", s.t("cameraLocation")),
        FieldSpec("bags", s.t("bags"), type: FieldType.number),
        FieldSpec("kg", "kg", type: FieldType.number),
        pct("moisture", "moisture"),
        pct("chilka", "chilka"), pct("dagiDhan", "dagiDhan"),
        pct("chawal", "chawalSample"), pct("kamzorDane", "kamzorDane"),
        pct("choba", "choba"), pct("sabzDane", "sabzDane"),
        pct("cut", "cut"), pct("dana", "dana"),
        pct("kharab", "kharabDana"), pct("mittiKankar", "mittiKankar"),
        pct("kacha", "kachaDana"), pct("khaliDana", "khaliDana"),
        pct("lalDana", "lalDana"), pct("peelaDana", "peelaDana"),
        pct("foreignMatter", "foreignMatter"), pct("broken", "broken"),
        pct("chalky", "chalky"), pct("polish", "polish"), pct("phak", "phak"),
        pct("toot", "toot"),
        FieldSpec("lengthMm", s.t("grainLength"), type: FieldType.number),
        FieldSpec("aroma", s.t("aroma")),
        FieldSpec("resultGrade", s.t("resultGrade")),
        FieldSpec("labPerson", s.t("labPerson")),
        FieldSpec("sampleTime", s.t("sampleTime")),
        FieldSpec("sampler", s.t("sampler")),
        FieldSpec("vehicle", s.t("vehicleNo")),
        FieldSpec("zamindar", s.t("zamindar")),
        FieldSpec("cutKg", s.t("cutPerUnit"), type: FieldType.number),
        FieldSpec("photo", s.t("photo"), type: FieldType.photo),
        FieldSpec("note", s.t("note")),
      ],
      titleOf: (r) => "${strOf(r, ["sampleKind"]) == "rice" ? s.t("riceSample") : s.t("paddySample")} — ${s.t("lotNo")} ${strOf(r, ["lotNo"], "—")} • ${s.t("gateNo")} ${r["gateNo"] ?? "—"} ${strOf(r, ["party"])}",
      subtitleOf: (r) => [
        strOf(r, ["date"]), strOf(r, ["variety"]), strOf(r, ["riceType"]),
        strOf(r, ["grade"]), loc(r),
        if (numOf(r, ["bags"]) != 0) "${fmtNum(numOf(r, ["bags"]))} ${s.t("bags")}",
        if (numOf(r, ["moisture"]) != 0) "${s.t("moisture")} ${fmtNum(numOf(r, ["moisture"]))}%",
        if (numOf(r, ["broken"]) != 0) "${s.t("broken")} ${fmtNum(numOf(r, ["broken"]))}%",
        strOf(r, ["resultGrade"]), strOf(r, ["labPerson"]),
      ].where((e) => e.isNotEmpty).join(" • "),
      onTapItem: (ctx, r) {
        String line(String k, String f, [String suf = ""]) {
          final v = r[f];
          return (v == null || "$v".isEmpty || "$v" == "0") ? "" : "${s.t(k)}: $v$suf";
        }
        final text = [
          "Al Ittefaq Rice Mill — ${s.t("lab")}",
          "${s.t("sampleKind")}: ${strOf(r, ["sampleKind"]) == "rice" ? s.t("riceSample") : s.t("paddySample")}",
          "${s.t("date")}: ${strOf(r, ["date"])}",
          "${s.t("lotNo")}: ${strOf(r, ["lotNo"], "—")}",
          "${s.t("lotLocation")}: ${loc(r)}",
          "${s.t("gateNo")}: ${r["gateNo"] ?? "—"}",
          "${s.t("partyName")}: ${strOf(r, ["party"])}",
          "${s.t("variety")}: ${strOf(r, ["variety"])}",
          line("riceType", "riceType"), line("grade", "grade"),
          line("bags", "bags"), line("moisture", "moisture", "%"),
          line("cut", "cut", "%"), line("dana", "dana", "%"),
          line("kharabDana", "kharab", "%"), line("mittiKankar", "mittiKankar", "%"),
          line("kachaDana", "kacha", "%"), line("khaliDana", "khaliDana", "%"),
          line("lalDana", "lalDana", "%"), line("peelaDana", "peelaDana", "%"),
          line("foreignMatter", "foreignMatter", "%"), line("broken", "broken", "%"),
          line("chalky", "chalky", "%"), line("polish", "polish", "%"),
          line("phak", "phak", "%"), line("toot", "toot", "%"),
          line("grainLength", "lengthMm"), line("aroma", "aroma"),
          line("resultGrade", "resultGrade"), line("labPerson", "labPerson"),
          if (strOf(r, ["note"]).isNotEmpty) "${s.t("note")}: ${strOf(r, ["note"])}",
        ].where((e) => e.isNotEmpty).join("\n");
        showDialog<void>(context: ctx, builder: (_) => AlertDialog(
          title: Text(s.t("lab")),
          content: SingleChildScrollView(child: Text(text)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t("close"))),
            FilledButton.icon(icon: const Icon(Icons.print_outlined),
                label: Text(s.t("print")), onPressed: () => sharePlainText(text)),
          ],
        ));
      },
    );
  }
}

class LabLotRegisterScreen extends StatefulWidget {
  const LabLotRegisterScreen({super.key});
  @override
  State<LabLotRegisterScreen> createState() => _LabLotRegisterScreenState();
}
class _LabLotRegisterScreenState extends State<LabLotRegisterScreen> {
  late Future<Json> _future = Api.instance.labLots();
  String _q = "";
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Scaffold(
      appBar: AppBar(title: Text(s.t("lotRegister"))),
      body: FutureBuilder<Json>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting)
            return const Center(child: CircularProgressIndicator());
          if (snap.hasError)
            return Padding(padding: const EdgeInsets.all(16),
                child: ErrorRetry(error: snap.error!,
                    onRetry: () => setState(() => _future = Api.instance.labLots())));
          final data = snap.data!;
          final lots = [for (final e in (data["lots"] as List? ?? const []))
            (e as Map).cast<String, dynamic>()]
            .where((l) => _q.isEmpty || l.values.join(" ").toLowerCase().contains(_q.toLowerCase()));
          String loc(Json l) {
            final v = strOf(l, ["location"]);
            if (v == "hodi") return s.t("hodi");
            if (v == "shed") return "${s.t("shed")} — ${s.t("chhattaNo")} ${strOf(l, ["chhattaNo"])}";
            if (v == "godown") return s.t("godown");
            return strOf(l, ["locationNote"], "—");
          }
          return RefreshIndicator(
            onRefresh: () async => setState(() => _future = Api.instance.labLots()),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Text("${s.t("totalLots")}: ${fmtNum(numOf(data, ["totalLots"]))} • ${fmtNum(numOf(data, ["totalBags"]))} ${s.t("bags")}",
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
              const SizedBox(height: 10),
              TextField(decoration: InputDecoration(hintText: s.t("search"),
                  prefixIcon: const Icon(Icons.search)),
                  onChanged: (v) => setState(() => _q = v)),
              const SizedBox(height: 10),
              for (final l in lots)
                Card(child: ListTile(
                  leading: Icon(strOf(l, ["sampleKind"]) == "rice"
                      ? Icons.rice_bowl_outlined : Icons.grass_outlined),
                  title: Text("${s.t("lotNo")} ${strOf(l, ["lotNo"])} — ${strOf(l, ["variety"])} ${strOf(l, ["grade"])}",
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text([loc(l),
                    "${fmtNum(numOf(l, ["bags"]))} ${s.t("bags")}",
                    strOf(l, ["party"]), strOf(l, ["lastDate"]),
                    if (numOf(l, ["moisture"]) != 0) "${s.t("moisture")} ${fmtNum(numOf(l, ["moisture"]))}%",
                  ].where((e) => e.isNotEmpty).join(" • ")),
                )),
            ]),
          );
        },
      ),
    );
  }
}


/// fix61 Lab Report: paddy gate-wise / rice daily + variety-wise.
class LabReportScreen extends StatelessWidget {
  const LabReportScreen({super.key, required this.kind});
  final String kind;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Scaffold(
      appBar: AppBar(
          title: Text(switch (kind) {
            "paddy" => s.t("gateLabReport"),
            "daily" => s.t("dailyLabReport"),
            "variety" => s.t("varietyLabReport"),
            "nikasi" => s.t("nikasiLabReport"),
            _ => s.t("riceSampleReport"),
          })),
      body: FutureBuilder<Json>(
        future: Api.instance.labReport(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Padding(
                padding: const EdgeInsets.all(16),
                child: Text("${snap.error}"));
          }
          final data = snap.data ?? const <String, dynamic>{};
          if (kind == "paddy") {
            final gates = jsonListOf(sectionOf(data, ["paddy"])["gates"]);
            return ListView(padding: const EdgeInsets.all(16), children: [
              for (final g in gates)
                Card(
                  child: ListTile(
                    leading: CircleAvatar(
                        child: Text(fmtNum(numOf(g, ["gateNo"])))),
                    title: Text(
                        "${strOf(g, ["variety"])} — ${strOf(g, ["zamindar"])}"),
                    subtitle: Text([
                      strOf(g, ["date"]),
                      "${fmtNum(numOf(g, ["bags"]))} ${s.t("bags")}",
                      "${fmtNum(numOf(g, ["weightKg"]))} kg",
                      if (numOf(g, ["cutKg"]) != 0)
                        "کٹ ${fmtNum(numOf(g, ["cutKg"]))} kg",
                      strOf(g, ["vehicle"]),
                    ].where((x) => x.isNotEmpty).join("  •  ")),
                  ),
                ),
            ]);
          }
          final rice = sectionOf(data, ["rice"]);
          var rows = jsonListOf(rice["rows"]);
          if (kind == "nikasi") rows = jsonListOf(rice["nikasi"]);
          if (kind == "daily") {
            rows = [...rows]..sort((a, b) =>
                strOf(b, ["date"]).compareTo(strOf(a, ["date"])));
          }
          if (kind == "variety") {
            rows = [...rows]..sort((a, b) =>
                strOf(a, ["variety"]).compareTo(strOf(b, ["variety"])));
          }
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(s.t("lab"),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            for (final r in rows)
              Card(
                child: ListTile(
                  title: Text("${strOf(r, ["variety"])} — ${strOf(r, ["date"])}"),
                  subtitle: Text([
                    strOf(r, ["sampleTime"]),
                    strOf(r, ["sampler", "labPerson"]),
                    if (numOf(r, ["moisture"]) != 0)
                      "${s.t("moisture")} ${fmtNum(numOf(r, ["moisture"]))}%",
                    if (numOf(r, ["broken"]) != 0)
                      "${s.t("broken")} ${fmtNum(numOf(r, ["broken"]))}%",
                    if (numOf(r, ["chilka"]) != 0)
                      "${s.t("chilka")} ${fmtNum(numOf(r, ["chilka"]))}%",
                    if (numOf(r, ["dagiDhan"]) != 0)
                      "${s.t("dagiDhan")} ${fmtNum(numOf(r, ["dagiDhan"]))}%",
                    if (strOf(r, ["party"]).isNotEmpty) strOf(r, ["party"]),
                    if (numOf(r, ["gateNo"]) != 0)
                      "${s.t("gateNo")} ${fmtNum(numOf(r, ["gateNo"]))}",
                  ].where((x) => x.isNotEmpty).join("  •  ")),
                ),
              ),
          ]);
        },
      ),
    );
  }
}
