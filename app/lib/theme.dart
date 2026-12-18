import "package:flutter/material.dart";

/// Colours and typography matching demo v8
/// (~/workspace/your_files/rice-mill-pro/Al_Ittefaq_Rice_Mill_Demo_v8.html).
abstract final class AppColors {
  static const bg = Color(0xFFEDF4EF); // light grey-green
  static const ink = Color(0xFF16241D);
  static const muted = Color(0xFF7B8A80);
  static const green = Color(0xFF0B4A33);
  static const green2 = Color(0xFF0E5A3C);
  static const deep = Color(0xFF06231B);
  static const mint = Color(0xFFE7F2EC);
  static const mint2 = Color(0xFFDCEBE2);
  static const line = Color(0xFFE3EAE5);
  static const card = Colors.white;
  static const red = Color(0xFFB03A32);
  static const gold = Color(0xFFC9A45C);
  // Dark-mode palette: deep green-black surfaces, gold/green accents.
  static const darkBg = Color(0xFF0E2118);
  static const darkCard = Color(0xFF183326);
  static const darkInk = Color(0xFFEAF3EE);
  static const darkMuted = Color(0xFF9DB4A7);
  static const darkLine = Color(0xFF2E5540);
  static const darkMint = Color(0xFF1E4230);
  static const greenBright = Color(0xFF3FA97C);
  // Shan 2026-12-18: paddy golden-brown (wheat/grass icon), rice
  // light white-green (rice grains icon) — everywhere stock shows.
  static const paddy = Color(0xFF7A4E12); // golden-brown
  static const paddyBg = Color(0xFFF0D9A0); // strong golden tint
  static const rice = Color(0xFF1E6B45);
  static const riceBg = Color(0xFFD9F0E0); // light white-green
}

const headerGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [AppColors.green2, Color(0xFF093D2A), AppColors.deep],
);

// fix85 (Shan): 15 beautiful themes. Selecting one recolours the
// WHOLE panel — background, header, buttons, sidebar. Green, white
// and dark are included. Paddy (golden-brown) and rice (light
// white-green) colours stay distinct in every theme.
class AppThemeOption {
  const AppThemeOption(this.nameUr, this.nameEn, this.seed, this.accent,
      this.bg, this.headerA, this.headerB, {this.dark = false});
  final String nameUr, nameEn;
  final Color seed, accent, bg, headerA, headerB;
  final bool dark;
  LinearGradient get headerGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [headerA, seed, headerB],
      );
}

const appThemes = <AppThemeOption>[
  AppThemeOption("سبز سنہرا", "Green Gold", Color(0xFF0B4A33),
      Color(0xFFC9A45C), Color(0xFFEDF4EF), Color(0xFF0E5A3C), Color(0xFF06231B)),
  AppThemeOption("سفید", "White", Color(0xFF0B4A33), Color(0xFFC9A45C),
      Colors.white, Color(0xFF0E5A3C), Color(0xFF06231B)),
  AppThemeOption("ڈارک", "Dark", Color(0xFF0E2118), Color(0xFFC9A45C),
      Color(0xFF0E2118), Color(0xFF183326), Color(0xFF050F0A), dark: true),
  AppThemeOption("شاہی نیلا", "Royal Blue", Color(0xFF14477D),
      Color(0xFFC9A45C), Color(0xFFEDF2F8), Color(0xFF1B5A9E), Color(0xFF0A2A4A)),
  AppThemeOption("گلاب", "Rose", Color(0xFF8E2A4E), Color(0xFFE8B4C8),
      Color(0xFFF9EFF3), Color(0xFFB03A63), Color(0xFF571631)),
  AppThemeOption("جامنی", "Purple", Color(0xFF4B2A7A), Color(0xFFC9A45C),
      Color(0xFFF2EEF9), Color(0xFF62389E), Color(0xFF2C1849)),
  AppThemeOption("سمندری", "Ocean", Color(0xFF0E5A6D), Color(0xFF7FD1C0),
      Color(0xFFEBF4F6), Color(0xFF14748C), Color(0xFF07333F)),
  AppThemeOption("غروب", "Sunset", Color(0xFF9A4A12), Color(0xFFFFC46B),
      Color(0xFFFBF1E7), Color(0xFFBE5F1B), Color(0xFF5C2B08)),
  AppThemeOption("سرخ شاہی", "Crimson", Color(0xFF7A1F1F),
      Color(0xFFC9A45C), Color(0xFFF8EDED), Color(0xFF9C2B2B), Color(0xFF471010)),
  AppThemeOption("زمرد", "Emerald", Color(0xFF0E6B4A), Color(0xFF9FE8C8),
      Color(0xFFEBF6F0), Color(0xFF12875E), Color(0xFF073D29)),
  AppThemeOption("رات", "Night", Color(0xFF1B2A4A), Color(0xFFC9A45C),
      Color(0xFF101A2E), Color(0xFF27395F), Color(0xFF0A1120), dark: true),
  AppThemeOption("مٹی سنہرا", "Earth Gold", Color(0xFF6B4A1F),
      Color(0xFFE8D29A), Color(0xFFF6F0E4), Color(0xFF87602A), Color(0xFF3E2A10)),
  AppThemeOption("فیروزی", "Turquoise", Color(0xFF0F766E),
      Color(0xFF99F6E4), Color(0xFFEAF6F4), Color(0xFF149488), Color(0xFF08423E)),
  AppThemeOption("سیاہ سنہرا", "Black Gold", Color(0xFF262626),
      Color(0xFFC9A45C), Color(0xFF161616), Color(0xFF333333), Color(0xFF000000),
      dark: true),
  AppThemeOption("آسمانی", "Sky", Color(0xFF1D6FA5), Color(0xFFBFE3F5),
      Color(0xFFEFF6FB), Color(0xFF2A8AC4), Color(0xFF10425F)),
];

ThemeData buildTheme({bool dark = false, bool white = false, int themeIndex = 0}) {
  // fix85: dark/white derive from the chosen theme itself.
  final opt = appThemes[themeIndex.clamp(0, appThemes.length - 1)];
  const fallback = <String>[
    "NotoNaskhArabic",
    "NotoNastaliqUrdu",
    "Noto Naskh Arabic",
    "Noto Nastaliq Urdu",
  ];
  dark = dark || opt.dark;
  final bg = opt.bg;
  final ink = dark ? AppColors.darkInk : AppColors.ink;
  final muted = dark ? AppColors.darkMuted : AppColors.muted;
  final card = dark ? AppColors.darkCard : AppColors.card;
  final line = dark ? AppColors.darkLine : const Color(0xFFD8DEDA);
  final primary = dark ? opt.accent : opt.seed;
  final base = ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    scaffoldBackgroundColor: bg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: opt.seed,
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: primary,
      secondary: opt.accent,
      surface: card,
      onSurface: ink,
      onSurfaceVariant: muted,
      outlineVariant: line,
    ),
    fontFamilyFallback: fallback,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: ink,
      displayColor: ink,
      fontFamilyFallback: fallback,
    ).copyWith(
      displayLarge: TextStyle(color: ink, fontSize: 28, fontWeight: FontWeight.w800, decoration: TextDecoration.none),
      displayMedium: TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.w800, decoration: TextDecoration.none),
      headlineLarge: TextStyle(color: ink, fontSize: 22, fontWeight: FontWeight.w800, decoration: TextDecoration.none),
      headlineMedium: TextStyle(color: ink, fontSize: 20, fontWeight: FontWeight.w800, decoration: TextDecoration.none),
      titleLarge: TextStyle(color: ink, fontSize: 18, fontWeight: FontWeight.w800, decoration: TextDecoration.none),
      titleMedium: TextStyle(color: ink, fontSize: 16, fontWeight: FontWeight.w700, decoration: TextDecoration.none),
      bodyLarge: TextStyle(color: ink, fontSize: 15, decoration: TextDecoration.none),
      bodyMedium: TextStyle(color: ink, fontSize: 14, decoration: TextDecoration.none),
      bodySmall: TextStyle(color: muted, fontSize: 12.5, decoration: TextDecoration.none),
      labelLarge: TextStyle(color: ink, fontSize: 14, fontWeight: FontWeight.w700, decoration: TextDecoration.none),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: bg,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: TextStyle(color: ink, fontSize: 17, fontWeight: FontWeight.w800, decoration: TextDecoration.none),
    ),
    cardTheme: CardThemeData(
      color: card,
      elevation: 3,
      shadowColor: dark ? Colors.black54 : opt.seed.withValues(alpha: 0.14),
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: line),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      hintStyle: TextStyle(color: muted),
      labelStyle: TextStyle(color: muted),
      fillColor: card,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: primary, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: dark ? AppColors.green2 : opt.seed,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: TextStyle(
          color: ink, fontSize: 17, fontWeight: FontWeight.w800),
      contentTextStyle: TextStyle(color: ink, fontSize: 14),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: card,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: TextStyle(color: ink, fontSize: 14),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: primary,
      textColor: ink,
      subtitleTextStyle: TextStyle(color: muted, fontSize: 13),
    ),
    dividerTheme: DividerThemeData(color: line),
    iconTheme: IconThemeData(color: primary),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : muted),
      trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? (dark ? AppColors.green2 : AppColors.green)
              : line),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.deep,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

/// Bold Naskh-style Urdu text style used for headings.
TextStyle urduHeading(double size, {Color? color}) => TextStyle(
      fontSize: size > 24 ? 24 : size,
      height: 1.5,
      decoration: TextDecoration.none,
      fontWeight: FontWeight.w800,
      color: color,
      fontFamilyFallback: const ["NotoNaskhArabic", "NotoNastaliqUrdu"],
    );

// fix85 (Shan): element/icon sets. Paddy, rice and stock each have
// 24 elements to choose from; every khata has its own element, the
// element colour follows the selected theme, and admin/user can
// pick the element + style (classic / colourful badge / simple).
const paddyElements = <IconData>[
  Icons.grass, Icons.eco, Icons.spa, Icons.park, Icons.forest,
  Icons.yard, Icons.nature, Icons.local_florist, Icons.wb_sunny,
  Icons.water_drop, Icons.waves, Icons.terrain, Icons.landscape,
  Icons.agriculture, Icons.compost, Icons.energy_savings_leaf,
  Icons.local_florist_outlined, Icons.filter_vintage, Icons.eco_outlined,
  Icons.spa_outlined, Icons.park_outlined, Icons.nature_outlined,
  Icons.sunny, Icons.grain,
];
const riceElements = <IconData>[
  Icons.rice_bowl, Icons.rice_bowl_outlined, Icons.soup_kitchen,
  Icons.dinner_dining, Icons.lunch_dining, Icons.ramen_dining,
  Icons.set_meal, Icons.flatware, Icons.restaurant,
  Icons.restaurant_menu, Icons.kitchen, Icons.coffee,
  Icons.local_dining, Icons.bakery_dining, Icons.egg,
  Icons.icecream, Icons.cake, Icons.cookie, Icons.fastfood,
  Icons.takeout_dining, Icons.brunch_dining, Icons.dining,
  Icons.no_food, Icons.food_bank,
];
const stockElements = <IconData>[
  Icons.inventory_2_outlined, Icons.inventory, Icons.warehouse,
  Icons.warehouse_outlined, Icons.storefront_outlined, Icons.store,
  Icons.shopping_bag_outlined, Icons.backpack_outlined,
  Icons.luggage_outlined, Icons.view_in_ar, Icons.widgets_outlined,
  Icons.grid_view_rounded, Icons.dashboard_outlined,
  Icons.category_outlined, Icons.layers_outlined, Icons.scale,
  Icons.balance, Icons.assignment_outlined, Icons.fact_check_outlined,
  Icons.qr_code_2, Icons.barcode_reader, Icons.shelves,
  Icons.pallet, Icons.forklift,
];
