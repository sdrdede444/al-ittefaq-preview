import "package:flutter/material.dart";

import "../models.dart";
import "../widgets.dart";
import "generic_screens.dart";
import "module_screen.dart";

/// Trainer (Shan): admin gives samples with full information to train
/// the AI — variety samples, rice samples, other work samples.
/// Admin can correct and add more information/varieties over time.
/// Variety-check uses these samples first.
class TrainerScreen extends StatelessWidget {
  const TrainerScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return ModuleScreen(
      module: "trainer",
      title: "ٹرینر — AI کو سکھائیں",
      fields: [
        FieldSpec("date", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        FieldSpec("kind", "نمونے کی قسم",
            type: FieldType.dropdown,
            defaultValue: "variety",
            options: const [
              ("variety", "ورائٹی نمونہ"),
              ("rice", "چاول نمونہ"),
              ("paddy", "دھان نمونہ"),
              ("bag", "چھیلا / بوری نمونہ"),
              ("other", "دیگر کام کا نمونہ"),
            ]),
        const FieldSpec("variety", "ورائٹی / نام", required: true),
        const FieldSpec("info", "مکمل معلومات (پہچان، رنگ، دانہ، کوالٹی)",
            type: FieldType.textarea, required: true),
        const FieldSpec("note", "نوٹ / تصحیح", type: FieldType.textarea),
        const FieldSpec("photo", "نمونے کی تصویر", type: FieldType.photo),
      ],
      titleOf: (j) => strOf(j, ["variety", "name"], "—"),
      subtitleOf: (j) => [
        strOf(j, ["kind"]),
        strOf(j, ["info"]),
        strOf(j, ["note"]),
        strOf(j, ["date"]),
      ].where((e) => e.trim().isNotEmpty).join("  •  "),
    );
  }
}
