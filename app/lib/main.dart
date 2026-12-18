import "package:flutter/material.dart";
import "package:flutter_localizations/flutter_localizations.dart";

import "api.dart";
import "screens/login.dart";
import "screens/shell.dart";
import "screens/splash.dart";
import "theme.dart";
import "widgets.dart";

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState();
  await state.load();
  await Api.instance.loadPrefs();
  // Restore a saved session, verified against the server when possible.
  if (Api.instance.token != null && Api.instance.user != null) {
    state.user = Api.instance.user;
    try {
      state.user = await Api.instance.me();
    } catch (e) {
      if (e is ApiException && e.statusCode == 401) {
        state.user = null;
      }
      // Offline/server down: keep the cached user; screens surface errors.
    }
  }
  runApp(AlIttefaqApp(state: state));
}

class AlIttefaqApp extends StatefulWidget {
  const AlIttefaqApp({super.key, required this.state});
  final AppState state;
  @override
  State<AlIttefaqApp> createState() => _AlIttefaqAppState();
}

enum _Stage { splash, login, shell }

class _AlIttefaqAppState extends State<AlIttefaqApp> {
  _Stage _stage = _Stage.splash;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: widget.state,
      child: AnimatedBuilder(
        animation: widget.state,
        builder: (context, _) {
          final isUrdu = widget.state.isUrdu;
          return MaterialApp(
            title: "Al Ittefaq Rice Mill",
            debugShowCheckedModeBanner: false,
            theme: buildTheme(themeIndex: widget.state.themeIndex),
            darkTheme: buildTheme(themeIndex: widget.state.themeIndex),
            themeMode:
                widget.state.darkMode ? ThemeMode.dark : ThemeMode.light,
            locale: isUrdu ? const Locale("ur") : const Locale("en"),
            supportedLocales: const [Locale("ur"), Locale("en")],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, child) => Directionality(
              // Explicit RTL/LTR flip with the language toggle.
              textDirection: widget.state.direction,
              child: MediaQuery(
                // Slightly smaller, neater UI text everywhere (owner request).
                data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(0.82)),
                child: Material(
                  color: widget.state.themeOption.bg,
                  child: DefaultTextStyle(
                    style: TextStyle(
                      color: widget.state.darkMode
                          ? AppColors.darkInk
                          : AppColors.ink,
                      fontSize: 14,
                      decoration: TextDecoration.none,
                      fontFamilyFallback: const [
                        "NotoNaskhArabic",
                        "NotoNastaliqUrdu"
                      ],
                    ),
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            home: switch (_stage) {
              _Stage.splash => SplashScreen(
                  onDone: () => setState(() => _stage =
                      widget.state.user == null
                          ? _Stage.login
                          : _Stage.shell)),
              _Stage.login =>
                LoginScreen(onLoggedIn: () => setState(() => _stage = _Stage.shell)),
              _Stage.shell => ShellScreen(
                  onLogout: () => setState(() => _stage = _Stage.login)),
            },
          );
        },
      ),
    );
  }
}
