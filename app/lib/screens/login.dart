import "dart:math" as math;

import "package:flutter/material.dart";

import "../api.dart";
import "../biometric.dart";
import "../models.dart";
import "../widgets.dart";

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onLoggedIn});
  final VoidCallback onLoggedIn;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _glow = AnimationController(vsync: this, duration: const Duration(seconds: 5))..repeat();
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _bioReady = false; // fingerprint set up + device supports it
  bool _obscure = true;
  bool _remember = true;

  @override
  void initState() {
    super.initState();
    _initBiometric();
  }

  /// Subsequent opens: if fingerprint was set up, prompt straight away —
  /// touch finger, app opens. Password form remains as fallback.
  Future<void> _initBiometric() async {
    final ready = await BiometricLogin.instance.enabled() &&
        await BiometricLogin.instance.available();
    if (!mounted || !ready) return;
    setState(() => _bioReady = true);
    await _fingerprintLogin();
  }

  Future<void> _fingerprintLogin() async {
    if (_busy) return;
    final s = AppScope.of(context).s;
    final creds =
        await BiometricLogin.instance.unlock(s.t("fingerprintReason"));
    if (creds == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (creds.server.isNotEmpty) {
        await Api.instance.setBaseUrl(creds.server);
      }
      final user = await Api.instance.login(creds.username, creds.password);
      if (!mounted) return;
      AppScope.of(context).setUser(user);
      widget.onLoggedIn();
    } catch (e) {
      if (mounted) setState(() => _error = "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// First password login: ask to set up fingerprint for next time.
  Future<void> _offerBiometricSetup() async {
    if (await BiometricLogin.instance.enabled()) return;
    if (!await BiometricLogin.instance.available()) return;
    if (!mounted) return;
    final s = AppScope.of(context).s;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.fingerprint, size: 40),
        title: Text(s.t("fingerprintSetupTitle")),
        content: Text(s.t("fingerprintSetupBody")),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(s.t("notNow"))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(s.t("fingerprintEnable"))),
        ],
      ),
    );
    if (yes == true) {
      await BiometricLogin.instance
          .enable(_username.text, _password.text, Api.defaultBaseUrl);
    }
  }
  String? _error;

  @override
  void dispose() {
    _glow.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    final s = AppScope.of(context).s;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Api.instance.setBaseUrl(Api.defaultBaseUrl);
      final user = await Api.instance.login(_username.text, _password.text);
      if (!mounted) return;
      AppScope.of(context).setUser(user);
      if (user.mustChangePassword) {
        final changed = await _changePassword(user, s.t("mustChange"));
        if (!changed || !mounted) {
          await Api.instance.logout();
          if (mounted) AppScope.of(context).setUser(null);
          return;
        }
      }
      await _offerBiometricSetup();
      if (mounted) widget.onLoggedIn();
    } catch (e) {
      if (mounted) setState(() => _error = "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _changePassword(AppUser user, String message) async {
    final s = AppScope.of(context).s;
    final controller = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: Text(s.t("changePassword")),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(message),
          const SizedBox(height: 14),
          TextField(
            controller: controller,
            obscureText: true,
            decoration: InputDecoration(labelText: s.t("newPassword")),
          ),
        ]),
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
    if (ok != true || controller.text.isEmpty) return false;
    try {
      await Api.instance.changeOwnPassword(_password.text, controller.text);
      _password.text = controller.text;
      final refreshed = await Api.instance.me();
      if (mounted) AppScope.of(context).setUser(refreshed);
      return true;
    } catch (e) {
      if (mounted) showSnack(context, "$e");
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final state = AppScope.of(context);
    const gold = Color(0xFFC9A45C);
    const goldLight = Color(0xFFF3D98B);
    const cream = Color(0xFFFFF8E7);

    InputDecoration fieldDeco(String hint, IconData icon,
        {Widget? suffix}) {
      return InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(
            color: Color(0xFF0B4A33),
            fontSize: 20,
            fontWeight: FontWeight.w700),
        filled: true,
        fillColor: cream,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        prefixIcon: Padding(
          padding: const EdgeInsets.all(10),
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: gold, width: 1.4),
            ),
            child: Icon(icon, color: const Color(0xFFB08A3E), size: 24),
          ),
        ),
        suffixIcon: suffix,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: goldLight, width: 1.2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: goldLight, width: 1.2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: gold, width: 2),
        ),
        errorStyle: const TextStyle(color: goldLight),
      );
    }

    Widget langBtn(String label, bool urdu) {
      final active = state.isUrdu == urdu;
      return InkWell(
        onTap: () => state.setLang(urdu),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(label,
                style: TextStyle(
                    color: active ? Colors.white : goldLight,
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Container(
                width: 26,
                height: 2,
                color: active ? gold : Colors.transparent),
          ]),
        ),
      );
    }

    return Scaffold(
      // fix74: keyboard overlays, page itself never resizes/scrolls.
      resizeToAvoidBottomInset: false,
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.35),
            radius: 1.25,
            colors: [Color(0xFF0B5A3C), Color(0xFF063B2A), Color(0xFF03231A)],
          ),
        ),
        child: Stack(children: [
          // Golden wheat decoration on both sides, like the mockup.
          Positioned(
            left: -38,
            bottom: 40,
            child: Transform.rotate(
              angle: -0.5,
              child: Icon(Icons.grass,
                  size: 240, color: gold.withValues(alpha: 0.14)),
            ),
          ),
          Positioned(
            right: -38,
            bottom: 40,
            child: Transform.rotate(
              angle: 0.5,
              child: Icon(Icons.grass,
                  size: 240, color: gold.withValues(alpha: 0.14)),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _glow,
                builder: (_, __) => CustomPaint(painter: _GoldenEdgeGlowPainter(_glow.value)),
              ),
            ),
          ),
          SafeArea(
            child: Form(
              key: _formKey,
              // fix74 (Shan): login fits exactly one screen, no scroll.
              // Content is laid out at a fixed design height and scaled
              // down to the actual screen height, filling the width.
              child: LayoutBuilder(builder: (context, constraints) {
                final designH =
                    1020.0 + (_error != null ? 56.0 : 0.0);
                final scale =
                    math.min(1.0, constraints.maxHeight / designH);
                final designW = constraints.maxWidth / scale;
                return Center(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: designW,
                      height: designH,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(28, 14, 28, 22),
                        child: Column(children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: gold, width: 1.2),
                          color: Colors.black.withValues(alpha: 0.18),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          langBtn("اردو", true),
                          Container(
                              width: 1, height: 24, color: gold),
                          langBtn("EN", false),
                        ]),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Center(
                    child: AnimatedBuilder(
                      animation: _glow,
                      builder: (_, child) => Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(34),
                          gradient: SweepGradient(
                            startAngle: _glow.value * 6.28318,
                            endAngle: _glow.value * 6.28318 + 6.28318,
                            colors: const [Color(0xFFF3D98B), Color(0x33C9A45C), Color(0xFFF3D98B), Color(0x33C9A45C), Color(0xFFF3D98B)],
                          ),
                          boxShadow: [BoxShadow(color: gold.withValues(alpha: 0.35 + 0.2 * math.sin(_glow.value * 6.28318).abs()), blurRadius: 36, spreadRadius: 2)],
                        ),
                        child: child,
                      ),
                      child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(color: gold, width: 1.6),
                        boxShadow: [
                          BoxShadow(
                              color: gold.withValues(alpha: 0.45),
                              blurRadius: 34,
                              spreadRadius: 2),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(29),
                        child: Image.asset("assets/icon.png",
                            width: 134, height: 134, fit: BoxFit.cover),
                      ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(s.t("welcome"),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 44,
                          height: 1.25,
                          fontWeight: FontWeight.w800)),
                  const Text("Al Ittefaq Rice Mill",
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: goldLight,
                          fontSize: 17,
                          letterSpacing: 0.6)),
                  const SizedBox(height: 10),
                  Row(children: [
                    const Expanded(child: Divider(color: gold, indent: 70)),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8),
                      child: Icon(Icons.eco, color: gold, size: 16),
                    ),
                    const Expanded(
                        child: Divider(color: gold, endIndent: 70)),
                  ]),
                  const SizedBox(height: 8),
                  Text(s.t("loginSubtitle"),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: Color(0xFFE9E2C8), fontSize: 18)),
                  const SizedBox(height: 16),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(children: [
                        TextFormField(
                          controller: _username,
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          style: const TextStyle(
                              color: Color(0xFF0B4A33),
                              fontSize: 20,
                              fontWeight: FontWeight.w700),
                          decoration: fieldDeco(
                              s.isUrdu ? "یوزر نام" : "Username",
                              Icons.person_outline),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty)
                                  ? s.t("required")
                                  : null,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _password,
                          textInputAction: TextInputAction.done,
                          obscureText: _obscure,
                          style: const TextStyle(
                              color: Color(0xFF0B4A33),
                              fontSize: 20,
                              fontWeight: FontWeight.w700),
                          decoration: fieldDeco(
                            s.isUrdu ? "پاس ورڈ" : "Password",
                            Icons.lock_outline,
                            suffix: IconButton(
                              icon: Icon(
                                  _obscure
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  color: const Color(0xFFB08A3E)),
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                            ),
                          ),
                          validator: (v) =>
                              (v == null || v.isEmpty)
                                  ? s.t("required")
                                  : null,
                          onFieldSubmitted: (_) => _login(),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            InkWell(
                              onTap: () => showDialog<void>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  title: Text(s.t("forgotPassword")),
                                  content: Text(s.t("forgotPasswordBody")),
                                  actions: [
                                    FilledButton(
                                        onPressed: () => Navigator.pop(c),
                                        child: Text(s.t("ok"))),
                                  ],
                                ),
                              ),
                              child: Text(s.t("forgotPassword"),
                                  style: const TextStyle(
                                      color: goldLight,
                                      fontSize: 16,
                                      decoration: TextDecoration.underline,
                                      decorationColor: gold)),
                            ),
                            InkWell(
                              onTap: () =>
                                  setState(() => _remember = !_remember),
                              child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(s.t("rememberMe"),
                                        style: const TextStyle(
                                            color: Color(0xFFE9E2C8),
                                            fontSize: 16)),
                                    const SizedBox(width: 8),
                                    Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(5),
                                        border:
                                            Border.all(color: gold, width: 1.4),
                                        color: _remember
                                            ? gold
                                            : Colors.transparent,
                                      ),
                                      child: _remember
                                          ? const Icon(Icons.check,
                                              size: 16,
                                              color: Color(0xFF063B2A))
                                          : null,
                                    ),
                                  ]),
                            ),
                          ],
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 14),
                          Text(_error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Color(0xFFFFC9C2),
                                  fontWeight: FontWeight.w700)),
                        ],
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          height: 58,
                          child: AnimatedBuilder(
                            animation: _glow,
                            builder: (_, child) => DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              gradient: LinearGradient(
                                begin: Alignment(-1.5 + _glow.value * 3, -1),
                                end: Alignment(-0.5 + _glow.value * 3, 1),
                                colors: const [Color(0xFF07402C), Color(0xFF0E6B47), Color(0x66F3D98B), Color(0xFF0E6B47), Color(0xFF07402C)],
                              ),
                              border: Border.all(color: goldLight, width: 1.6),
                              boxShadow: [
                                BoxShadow(
                                    color: gold.withValues(alpha: 0.4),
                                    blurRadius: 22),
                              ],
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: _busy ? null : _login,
                                child: Center(
                                  child: _busy
                                      ? const SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2.4,
                                              color: Colors.white))
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Container(
                                              width: 36,
                                              height: 36,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                    color: goldLight,
                                                    width: 1.4),
                                              ),
                                              child: const Icon(
                                                  Icons.chevron_right,
                                                  color: goldLight),
                                            ),
                                            const SizedBox(width: 14),
                                            Text(s.t("enterApp"),
                                                style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 27,
                                                    fontWeight:
                                                        FontWeight.w800)),
                                          ],
                                        ),
                                ),
                              ),
                            ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(children: [
                          const Expanded(child: Divider(color: gold)),
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 14),
                            child: Text(s.t("orWord"),
                                style: const TextStyle(
                                    color: goldLight, fontSize: 18)),
                          ),
                          const Expanded(child: Divider(color: gold)),
                        ]),
                        const SizedBox(height: 10),
                        InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _busy
                              ? null
                              : () {
                                  if (_bioReady) {
                                    _fingerprintLogin();
                                  } else {
                                    showSnack(
                                        context, s.t("fingerprintFirstLogin"));
                                  }
                                },
                          child: Container(
                            width: 78,
                            height: 78,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: gold, width: 1.6),
                              boxShadow: [
                                BoxShadow(
                                    color: gold.withValues(alpha: 0.35),
                                    blurRadius: 24),
                              ],
                            ),
                            child: const Icon(Icons.fingerprint,
                                color: goldLight, size: 46),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(s.t("fingerprintLoginText"),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                color: Color(0xFFE9E2C8), fontSize: 17)),
                        const SizedBox(height: 14),
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.grass, color: gold, size: 22),
                            SizedBox(width: 8),
                            Column(children: [
                              Text("Powered by",
                                  style: TextStyle(
                                      color: goldLight,
                                      fontSize: 13,
                                      fontStyle: FontStyle.italic)),
                              Text("Shan",
                                  style: TextStyle(
                                      color: goldLight,
                                      fontSize: 30,
                                      height: 1.05,
                                      fontStyle: FontStyle.italic,
                                      fontWeight: FontWeight.w700)),
                            ]),
                            SizedBox(width: 8),
                            Icon(Icons.eco, color: gold, size: 20),
                          ],
                        ),
                      ]),
                    ),
                  ),
                        ]),
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ]),
      ),
    );
  }
}


/// Soft golden light travelling continuously around the screen edges.
class _GoldenEdgeGlowPainter extends CustomPainter {
  const _GoldenEdgeGlowPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect.deflate(3), const Radius.circular(28));
    for (var i = 0; i < 3; i++) {
      final phase = (t + i / 3) % 1.0;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10 - i * 2.5
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14)
        ..shader = SweepGradient(
          startAngle: phase * math.pi * 2,
          endAngle: phase * math.pi * 2 + math.pi * 2,
          colors: const [Color(0x00F3D98B), Color(0x55F3D98B), Color(0x00F3D98B), Color(0x00F3D98B)],
          stops: const [0.0, 0.18, 0.42, 1.0],
        ).createShader(rect);
      canvas.drawRRect(rrect, paint);
    }
    // faint inner frame like mockup
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(10), const Radius.circular(24)),
      Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = const Color(0x33C9A45C),
    );
  }
  @override
  bool shouldRepaint(_GoldenEdgeGlowPainter old) => old.t != t;
}
