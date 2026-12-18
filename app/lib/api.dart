import "dart:async";
import "dart:convert";

import "package:flutter/foundation.dart";

import "package:http/http.dart" as http;
import "package:shared_preferences/shared_preferences.dart";

import "models.dart";

class ApiException implements Exception {
  ApiException(this.message, [this.statusCode]);
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

/// Client for the Al Ittefaq backend contract:
/// POST /api/login, Bearer auth, CRUD modules, requests, messages,
/// notifications, announcements, summary, report, export/import CSV,
/// roles/departments, per-module summaries, contractor rates, backup.
/// fix63: one signed-in account kept on this device (Windows/desktop
/// plus-account: two accounts side by side, separate passwords/tokens).
class SavedAccount {
  const SavedAccount({required this.username, required this.name,
    required this.role, required this.token, required this.baseUrl,
    required this.userJson});
  final String username, name, role, token, baseUrl;
  final Json userJson;
  Json toJson() => {"username": username, "name": name, "role": role,
    "token": token, "baseUrl": baseUrl, "user": userJson};
  static SavedAccount? fromJson(dynamic j) {
    if (j is! Map) return null;
    final m = j.cast<String, dynamic>();
    if ((m["token"] ?? "").toString().isEmpty) return null;
    return SavedAccount(
      username: "${m["username"] ?? ""}", name: "${m["name"] ?? ""}",
      role: "${m["role"] ?? ""}", token: "${m["token"]}",
      baseUrl: Api.defaultBaseUrl,
      userJson: ((m["user"] as Map?) ?? {}).cast<String, dynamic>());
  }
}

class Api {
  Api._();
  static final Api instance = Api._();

  // fix85: real server is the default everywhere (was the Android
  // emulator address 10.0.2.2, which timed out on Windows/desktop).
  // Built-in server (Shan): every APK/Windows build carries this
  // address inside; user never sees or types it. SERVER_URL define
  // exists only for local QA builds against a fake local server.
  static const defaultBaseUrl = String.fromEnvironment("SERVER_URL",
      defaultValue: "http://13.236.70.170:8080");
  static const _oldEmulatorUrl = "http://10.0.2.2:8080";

  /// A saved emulator address can never work on a real device/desktop,
  /// so silently move it to the real server; any other saved address
  /// (admin's own choice) is kept untouched.
  static String fixSavedUrl(String? url) {
    final u = (url ?? "").trim().replaceAll(RegExp(r"/+$"), "");
    if (u.isEmpty || u == _oldEmulatorUrl) return defaultBaseUrl;
    return u;
  }

  String baseUrl = defaultBaseUrl;

  /// Offline entry queue (آف لائن اندراج): mutations made while the
  /// server is unreachable are saved on the phone and sent later.
  /// UI listens to this for the pending banner/badge.
  final ValueNotifier<int> pendingCount = ValueNotifier<int>(0);

  /// Offline data cache (آف لائن محفوظ ڈیٹا): true while screens are
  /// being served the copy saved on this phone because the server is
  /// unreachable. UI shows the 'آف لائن — محفوظ شدہ ڈیٹا' banner.
  final ValueNotifier<bool> servingCache = ValueNotifier<bool>(false);

  // Storage caps (characters ≈ bytes). SharedPreferences on web is
  // localStorage (~5 MB total), so data + images + queue must share it.
  static const _cacheCapChars = 1500000; // GET responses, images stripped
  static const _imageCapChars = 2500000; // cached photos (data URIs)
  static const _cacheEntryCapChars = 600000; // single GET response

  bool _syncing = false;
  String? token;
  AppUser? user;

  /// Cache/queue owner key: data saved for one user is never shown to
  /// or sent by another user on the same phone.
  String get _uid => user?.id ?? user?.username ?? "anon";

  Future<void> loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    // fix85 (Shan): server is built into the app like Facebook/
    // WhatsApp — never shown, never typed, saved value ignored so
    // every new build carries the latest server address.
    baseUrl = defaultBaseUrl;
    token = p.getString("token");
    final raw = p.getString("user");
    if (raw != null) {
      try {
        user = AppUser.fromJson(jsonDecode(raw) as Json);
      } catch (_) {
        user = null;
      }
    }
    // fix63: migrate single session into accounts list; restore active.
    final accounts = _readAccounts(p);
    if (accounts.isEmpty && token != null && user != null) {
      await _saveSession();
    } else if (accounts.isNotEmpty) {
      final activeName = p.getString("active_account");
      final active = accounts.where((a) => a.username == activeName)
          .firstOrNull ?? accounts.first;
      token = active.token; baseUrl = active.baseUrl;
      try { user = AppUser.fromJson(active.userJson); } catch (_) {}
    }
    _refreshPending(p);
  }

  List<SavedAccount> _readAccounts(SharedPreferences p) {
    try {
      final raw = jsonDecode(p.getString("accounts_v1") ?? "[]");
      if (raw is List) {
        return raw.map(SavedAccount.fromJson).whereType<SavedAccount>().toList();
      }
    } catch (_) {}
    return [];
  }

  Future<List<SavedAccount>> savedAccounts() async =>
      _readAccounts(await SharedPreferences.getInstance());

  Future<void> _writeAccounts(SharedPreferences p,
      List<SavedAccount> accounts) async {
    await p.setString("accounts_v1",
        jsonEncode([for (final a in accounts) a.toJson()]));
  }

  /// Switch to another signed-in account (its own token + server).
  Future<AppUser?> switchAccount(String username) async {
    final p = await SharedPreferences.getInstance();
    final accounts = _readAccounts(p);
    final target = accounts.where((a) => a.username == username).firstOrNull;
    if (target == null) return null;
    token = target.token; baseUrl = target.baseUrl;
    try { user = AppUser.fromJson(target.userJson); } catch (_) { user = null; }
    servingCache.value = false;
    await p.setString("active_account", username);
    await p.setString("token", token!);
    await p.setString("base_url", baseUrl);
    await p.setString("user", jsonEncode(user?.toJson()));
    _refreshPending(p);
    return user;
  }

  /// Plus-account: sign in a second account without losing the first.
  /// On failure the current account stays active untouched.
  Future<AppUser> addAccount(String username, String password,
      {String? server}) async {
    final prevToken = token, prevUser = user, prevBase = baseUrl;
    if (server != null && server.trim().isNotEmpty) {
      baseUrl = server.trim().replaceAll(RegExp(r"/+$"), "");
    }
    try {
      token = null; // login must not carry the other account's token
      return await login(username, password);
    } catch (e) {
      token = prevToken; user = prevUser; baseUrl = prevBase;
      rethrow;
    }
  }

  void _refreshPending(SharedPreferences p) {
    pendingCount.value =
        _readQueue(p).where((e) => _queueOwner(e) == _uid).length;
  }

  /// Queue entries made before per-user tagging belong to whoever is
  /// signed in now (they were made on this phone by that person).
  String _queueOwner(Json e) => e["uid"]?.toString() ?? _uid;

  Future<void> setBaseUrl(String url) async {
    baseUrl = url.trim().replaceAll(RegExp(r"/+$"), "");
    final p = await SharedPreferences.getInstance();
    await p.setString("base_url", baseUrl);
  }

  Future<void> _saveSession() async {
    final p = await SharedPreferences.getInstance();
    if (token == null || user == null) {
      await p.remove("token");
      await p.remove("user");
    } else {
      await p.setString("token", token!);
      await p.setString("base_url", baseUrl);
      await p.setString("user", jsonEncode(user?.toJson()));
      await p.setString("active_account", user!.username);
      final accounts = _readAccounts(p)
        ..removeWhere((a) => a.username == user!.username);
      accounts.add(SavedAccount(username: user!.username,
          name: user!.name, role: user!.role, token: token!,
          baseUrl: baseUrl, userJson: user!.toJson()));
      await _writeAccounts(p, accounts);
    }
  }

  /// Logs out only the active account. Returns true when another
  /// signed-in account took over (stay in shell), false -> login.
  Future<bool> logout() async {
    // Cached data/photos of this user leave the phone with them.
    // Their unsent queue entries stay tagged to them (not visible to
    // or sent by the next user) so offline work is not lost.
    final leaving = user?.username;
    await _clearCacheFor(_uid);
    servingCache.value = false;
    token = null;
    user = null;
    final p = await SharedPreferences.getInstance();
    final accounts = _readAccounts(p)
      ..removeWhere((a) => a.username == leaving);
    await _writeAccounts(p, accounts);
    if (accounts.isNotEmpty) {
      await switchAccount(accounts.first.username);
      return true;
    }
    await p.remove("active_account");
    await _saveSession();
    _refreshPending(p);
    return false;
  }

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse("$baseUrl$path").replace(queryParameters: query);

  Map<String, String> get _headers => {
        "Content-Type": "application/json",
        if (token != null) "Authorization": "Bearer $token",
      };

  dynamic _decode(http.Response r) {
    dynamic body;
    try {
      body = r.body.isEmpty ? null : jsonDecode(r.body);
    } catch (_) {
      body = null;
    }
    if (r.statusCode >= 200 && r.statusCode < 300) return body;
    final msg = (body is Map && body["error"] != null)
        ? "${body["error"]}"
        : "HTTP ${r.statusCode}";
    if (r.statusCode == 401) {
      // Session no longer valid; caller routes back to login.
      token = null;
      user = null;
      _saveSession();
    }
    throw ApiException(msg, r.statusCode);
  }

  /// GET with offline cache: online answers are saved on the phone
  /// (per user); when the server is unreachable the saved copy is
  /// served, with queued offline entries merged in, and [servingCache]
  /// turns on so the UI can say so. Server errors (401/403/…) are
  /// never masked by cache.
  Future<dynamic> _get(String path, [Map<String, String>? q]) async {
    try {
      final body = _decode(await http
          .get(_uri(path, q), headers: _headers)
          .timeout(const Duration(seconds: 15)));
      servingCache.value = false;
      if (_cacheable(path)) {
        // Fire-and-forget: caching must never slow or break a screen.
        unawaited(_storeCache(path, q, body).catchError((_) {}));
      }
      return await _withQueued(path, body);
    } on ApiException {
      rethrow;
    } catch (e) {
      if (_cacheable(path)) {
        final cached = await _readCache(path, q);
        if (cached != null) {
          servingCache.value = true;
          return _withQueued(path, cached);
        }
        // Nothing saved yet, but offline entries for this list exist:
        // show those rather than an error.
        final pending = await _queuedItems(path);
        if (pending.isNotEmpty && _isListPath(path)) {
          servingCache.value = true;
          return {"items": pending};
        }
      }
      rethrow;
    }
  }

  /// Backup (huge, sensitive) and audit (admin log, large) are not
  /// cached; everything else — lists, summaries, board, daily,
  /// report, rates, search, recipients, settings — is.
  bool _cacheable(String path) =>
      user != null &&
      !path.startsWith("/api/backup") &&
      !path.startsWith("/api/audit") &&
      !path.startsWith("/api/app-version");

  bool _isListPath(String path) =>
      RegExp(r"^/api/[a-z][a-z-]*$").hasMatch(path) &&
      path != "/api/me" &&
      path != "/api/summary";

  String _cacheKey(String path, Map<String, String>? q) {
    final query = (q == null || q.isEmpty)
        ? ""
        : "?${(q.keys.toList()..sort()).map((k) => "$k=${q[k]}").join("&")}";
    return "cache_v1:$_uid:$baseUrl$path$query";
  }

  String get _cacheIndexKey => "cache_index_v1:$_uid";
  String get _imageIndexKey => "img_index_v1:$_uid";

  Map<String, Json> _readIndex(SharedPreferences p, String key) {
    try {
      final raw = p.getString(key);
      if (raw == null) return {};
      return {
        for (final e in (jsonDecode(raw) as Map).entries)
          e.key: (e.value as Map).cast<String, dynamic>()
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> _storeCache(
      String path, Map<String, String>? q, dynamic body) async {
    final p = await SharedPreferences.getInstance();
    final stripped = await _extractImages(p, body);
    final encoded = jsonEncode({"at": DateTime.now().toIso8601String(), "body": stripped});
    if (encoded.length > _cacheEntryCapChars) return; // too big: skip
    final key = _cacheKey(path, q);
    final index = _readIndex(p, _cacheIndexKey);
    index[key] = {"at": DateTime.now().millisecondsSinceEpoch, "size": encoded.length};
    // Evict oldest entries until under the cap.
    var total = index.values.fold<int>(0, (a, e) => a + ((e["size"] as num?)?.toInt() ?? 0));
    final byAge = index.entries.toList()
      ..sort((a, b) => ((a.value["at"] as num?) ?? 0)
          .compareTo((b.value["at"] as num?) ?? 0));
    for (final e in byAge) {
      if (total <= _cacheCapChars) break;
      if (e.key == key) continue;
      await p.remove(e.key);
      total -= (e.value["size"] as num?)?.toInt() ?? 0;
      index.remove(e.key);
    }
    await p.setString(key, encoded);
    await p.setString(_cacheIndexKey, jsonEncode(index));
  }

  Future<dynamic> _readCache(String path, Map<String, String>? q) async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_cacheKey(path, q));
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      final body = decoded is Map ? decoded["body"] : null;
      if (body == null) return null;
      return _rehydrateImages(p, body);
    } catch (_) {
      return null;
    }
  }

  Future<void> _clearCacheFor(String uid) async {
    try {
      final p = await SharedPreferences.getInstance();
      for (final key in p.getKeys().toList()) {
        if (key.startsWith("cache_v1:$uid:") ||
            key.startsWith("img_v1:$uid:") ||
            key == "cache_index_v1:$uid" ||
            key == "img_index_v1:$uid") {
          await p.remove(key);
        }
      }
    } catch (_) {}
  }

  // ---- Photo cache ------------------------------------------------------
  // Photos travel inside records as base64 data URIs. In the cache they
  // are lifted out into their own capped store (oldest evicted first)
  // and put back when the saved copy is shown, so gallery / gate /
  // message pictures stay visible offline without bloating list data.

  String _imageHash(String dataUri) {
    var h = 5381;
    for (var i = 0; i < dataUri.length; i++) {
      h = ((h << 5) + h + dataUri.codeUnitAt(i)) & 0x7fffffff;
    }
    return "${dataUri.length}-$h";
  }

  Future<dynamic> _extractImages(SharedPreferences p, dynamic node) async {
    if (node is String) {
      if ((node.startsWith("data:image/") ||
              node.startsWith("data:audio/")) &&
          node.length > 2000) {
        final hash = _imageHash(node);
        await _storeImage(p, hash, node);
        return "cacheimg:$hash";
      }
      return node;
    }
    if (node is List) {
      return [for (final e in node) await _extractImages(p, e)];
    }
    if (node is Map) {
      return {
        for (final e in node.entries)
          e.key: await _extractImages(p, e.value)
      };
    }
    return node;
  }

  dynamic _rehydrateImages(SharedPreferences p, dynamic node) {
    if (node is String) {
      if (node.startsWith("cacheimg:")) {
        // Evicted photo: show nothing rather than a broken image.
        return p.getString("img_v1:$_uid:${node.substring(9)}") ?? "";
      }
      return node;
    }
    if (node is List) return [for (final e in node) _rehydrateImages(p, e)];
    if (node is Map) {
      return {
        for (final e in node.entries) e.key: _rehydrateImages(p, e.value)
      };
    }
    return node;
  }

  Future<void> _storeImage(
      SharedPreferences p, String hash, String dataUri) async {
    if (dataUri.length > _imageCapChars) return;
    final key = "img_v1:$_uid:$hash";
    final index = _readIndex(p, _imageIndexKey);
    index[hash] = {
      "at": DateTime.now().millisecondsSinceEpoch,
      "size": dataUri.length
    };
    var total = index.values
        .fold<int>(0, (a, e) => a + ((e["size"] as num?)?.toInt() ?? 0));
    final byAge = index.entries.toList()
      ..sort((a, b) => ((a.value["at"] as num?) ?? 0)
          .compareTo((b.value["at"] as num?) ?? 0));
    for (final e in byAge) {
      if (total <= _imageCapChars) break;
      if (e.key == hash) continue;
      await p.remove("img_v1:$_uid:${e.key}");
      total -= (e.value["size"] as num?)?.toInt() ?? 0;
      index.remove(e.key);
    }
    await p.setString(key, dataUri);
    await p.setString(_imageIndexKey, jsonEncode(index));
  }

  // ---- Optimistic merge of queued offline entries -----------------------
  /// Queued creations for [path] as display items, marked pending.
  Future<List<Json>> _queuedItems(String path) async {
    final p = await SharedPreferences.getInstance();
    return [
      for (final e in _readQueue(p))
        if (_queueOwner(e) == _uid &&
            e["method"] == "POST" &&
            e["path"] == path &&
            e["body"] is Map)
          {
            ...(e["body"] as Map).cast<String, dynamic>(),
            "id": (e["body"] as Map)["id"] ?? "offline-${e["at"]}",
            "_pending": true,
            "_pendingAt": e["at"],
          }
    ];
  }

  /// Merge this user's queued POST/PUT/DELETE for [path] into a list
  /// response so offline work is visible immediately, online or off.
  Future<dynamic> _withQueued(String path, dynamic body) async {
    if (!_isListPath(path) || body is! Map) return body;
    try {
      final p = await SharedPreferences.getInstance();
      final mine = _readQueue(p)
          .where((e) => _queueOwner(e) == _uid)
          .toList();
      if (mine.isEmpty) return body;
      // Find the list inside the response the same way _list does.
      String? listKey;
      for (final k in const [
        "items", "data", "roles", "users", "varieties", "gates",
        "messages", "notifications", "requests", "recipients",
        "contacts", "gallery", "galleryfolders", "results", "rates",
        "khatagates", "khatapayments", "staff", "staffsalary", "packing",
        "officedocs", "lab", "repair", "udhaar",
      ]) {
        if (body[k] is List) {
          listKey = k;
          break;
        }
      }
      if (listKey == null) return body;
      var items = [
        for (final e in body[listKey] as List)
          if (e is Map) e.cast<String, dynamic>()
      ];
      final knownIds = {for (final i in items) "${i["id"]}"};
      for (final e in mine.reversed) {
        final ePath = "${e["path"]}";
        final eBody = (e["body"] as Map?)?.cast<String, dynamic>() ?? {};
        if (e["method"] == "POST" && ePath == path) {
          final id = "${eBody["id"] ?? "offline-${e["at"]}"}";
          if (!knownIds.contains(id)) {
            items = [
              {...eBody, "id": id, "_pending": true, "_pendingAt": e["at"]},
              ...items
            ];
            knownIds.add(id);
          }
        } else if (ePath.startsWith("$path/")) {
          final id = ePath.substring(path.length + 1);
          if (e["method"] == "PUT") {
            items = [
              for (final i in items)
                if ("${i["id"]}" == id) {...i, ...eBody, "_pending": true} else i
            ];
          } else if (e["method"] == "DELETE") {
            items = items.where((i) => "${i["id"]}" != id).toList();
          }
        }
      }
      return {...body.cast<String, dynamic>(), listKey: items};
    } catch (_) {
      return body;
    }
  }

  Future<dynamic> _rawSend(String method, String path, [Json? body]) async {
    final req = http.Request(method, _uri(path))
      ..headers.addAll(_headers)
      ..body = jsonEncode(body ?? const {});
    return _decode(await http.Response.fromStream(
        await req.send().timeout(const Duration(seconds: 20))));
  }

  /// Paths never queued: auth, password change, restore, CSV import.
  bool _queueable(String method, String path) =>
      method != "GET" &&
      !path.startsWith("/api/login") &&
      !path.startsWith("/api/me/password") &&
      !path.startsWith("/api/backup/restore") &&
      !path.startsWith("/api/import/");

  Future<dynamic> _send(String method, String path, [Json? body]) async {
    try {
      final result = await _rawSend(method, path, body);
      servingCache.value = false;
      // Keep the phone copy in step so going offline right after a
      // save still shows the new/changed record.
      unawaited(_applyToCache(method, path, body, result).catchError((_) {}));
      return result;
    } on ApiException {
      rethrow; // server answered (auth/permission/validation): never queue
    } catch (e) {
      // Network failure / timeout / server unreachable.
      if (!_queueable(method, path)) rethrow;
      await _enqueue(method, path, body ?? const {});
      // Entry is safe on the phone; caller proceeds as saved.
      return {"queued": true, "offline": true};
    }
  }

  List<Json> _readQueue(SharedPreferences p) {
    try {
      final raw = p.getString("offline_queue");
      if (raw == null) return [];
      return [
        for (final e in jsonDecode(raw) as List)
          (e as Map).cast<String, dynamic>()
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeQueue(List<Json> q) async {
    final p = await SharedPreferences.getInstance();
    await p.setString("offline_queue", jsonEncode(q));
    _refreshPending(p);
  }

  Future<void> _enqueue(String method, String path, Json body) async {
    final p = await SharedPreferences.getInstance();
    // Photos added offline go into the photo cache too, so they stay
    // visible in lists even after the entry is sent.
    unawaited(_extractImages(p, body).catchError((_) => body));
    final q = _readQueue(p);
    q.add({
      "method": method,
      "path": path,
      "body": body,
      "uid": _uid,
      "at": DateTime.now().toIso8601String(),
      "error": null,
    });
    await _writeQueue(q);
  }

  /// Apply a successful mutation to the cached list for its module:
  /// POST adds, PUT merges, DELETE removes. No-op when nothing cached.
  Future<void> _applyToCache(
      String method, String path, Json? body, dynamic result) async {
    if (user == null || method == "GET") return;
    final match = RegExp(r"^(/api/[a-z][a-z-]*)(?:/([^/]+))?$").firstMatch(path);
    if (match == null) return;
    final listPath = match.group(1)!;
    final id = match.group(2);
    if (!_cacheable(listPath)) return;
    final cached = await _readCache(listPath, null);
    if (cached is! Map) return;
    final map = cached.cast<String, dynamic>();
    String? listKey;
    for (final k in map.keys) {
      if (map[k] is List) {
        listKey = k;
        break;
      }
    }
    if (listKey == null) return;
    var items = [
      for (final e in map[listKey] as List)
        if (e is Map) e.cast<String, dynamic>()
    ];
    if (method == "POST" && id == null) {
      final item = (result is Map && result["id"] != null)
          ? result.cast<String, dynamic>()
          : (body ?? const <String, dynamic>{});
      if (item.isNotEmpty &&
          !items.any((i) => "${i["id"]}" == "${item["id"]}")) {
        items = [item, ...items];
      }
    } else if (method == "PUT" && id != null && body != null) {
      items = [
        for (final i in items)
          if ("${i["id"]}" == id) {...i, ...body} else i
      ];
    } else if (method == "DELETE" && id != null) {
      items = items.where((i) => "${i["id"]}" != id).toList();
    } else {
      return;
    }
    await _storeCache(listPath, null, {...map, listKey: items});
  }

  /// Send queued entries now. Success removes the entry; a server
  /// rejection keeps it with an error note; network failure stops and
  /// keeps the rest for the next try. Returns how many were sent.
  Future<int> syncQueue() async {
    if (_syncing || token == null) return 0;
    _syncing = true;
    var sent = 0;
    try {
      final p = await SharedPreferences.getInstance();
      final q = _readQueue(p);
      final keep = <Json>[];
      var networkDown = false;
      for (final item in q) {
        // Another user's queued work is never sent under this login.
        if (_queueOwner(item) != _uid || networkDown) {
          keep.add(item);
          continue;
        }
        try {
          final result = await _rawSend("${item["method"]}", "${item["path"]}",
              (item["body"] as Map?)?.cast<String, dynamic>());
          sent++;
          servingCache.value = false;
          unawaited(_applyToCache("${item["method"]}", "${item["path"]}",
                  (item["body"] as Map?)?.cast<String, dynamic>(), result)
              .catchError((_) {}));
        } on ApiException catch (e) {
          keep.add({...item, "error": e.message});
        } catch (_) {
          networkDown = true;
          keep.add(item);
        }
      }
      await _writeQueue(keep);
      return sent;
    } finally {
      _syncing = false;
    }
  }

  List<Json> _list(dynamic body) {
    // Backend list endpoints answer {<module>: [...]}, {users: [...]},
    // {varieties: [...]}, {gates: [...]} etc. — take the first list value.
    dynamic raw = const [];
    if (body is List) {
      raw = body;
    } else if (body is Map) {
      for (final key in const [
        "items", "data", "roles", "users", "varieties", "gates",
        "messages", "notifications", "requests", "audit", "recipients",
        "contacts", "gallery", "galleryfolders", "results", "rates",
        "khatagates", "khatapayments", "staff", "staffsalary", "packing",
      ]) {
        if (body[key] is List) {
          raw = body[key];
          break;
        }
      }
      if (raw is List && raw.isEmpty) {
        for (final v in body.values) {
          if (v is List) {
            raw = v;
            break;
          }
        }
      }
    }
    return [for (final e in raw as List) (e as Map).cast<String, dynamic>()];
  }

  // ---- Auth -------------------------------------------------------------
  Future<AppUser> login(String username, String password) async {
    final body = await _send("POST", "/api/login",
        {"username": username.trim(), "password": password}) as Json;
    token = body["token"]?.toString();
    user = AppUser.fromJson((body["user"] as Map).cast<String, dynamic>());
    servingCache.value = false;
    await _saveSession();
    _refreshPending(await SharedPreferences.getInstance());
    return user!;
  }

  /// Latest app version set by admin on the server (in-app update).
  Future<Json> appVersion(int currentCode) async =>
      ((await _get("/api/app-version", {"code": "$currentCode"})) as Map)
          .cast<String, dynamic>();

  /// Mubarakbad greeting set by admin (Eid/Jumma/Muharram/holiday).
  // fix58 Accounts overview + admin edit approval.
  Future<Json> accountsOverview() async =>
      ((await _get("/api/accounts-overview")) as Map).cast<String, dynamic>();
  Future<Json> paddyVariety(String q) async =>
      ((await _get("/api/paddy-variety", {"q": q})) as Map)
          .cast<String, dynamic>();
  Future<Json> labReport() async =>
      ((await _get("/api/lab-report")) as Map).cast<String, dynamic>();
  Future<Json> accountsEditApproval(bool approved) async =>
      ((await _send("POST", "/api/accounts-edit-approval", {"approved": approved}))
              as Map)
          .cast<String, dynamic>();
  Future<Json> greeting() async =>
      ((await _get("/api/greeting")) as Map).cast<String, dynamic>();
  Future<Json> sendGreeting(Json data) async =>
      ((await _send("POST", "/api/greeting", data)) as Map)
          .cast<String, dynamic>();
  Future<Json> stopGreeting() async =>
      ((await _send("POST", "/api/greeting/stop", {})) as Map)
          .cast<String, dynamic>();


  /// Staff leave application: apply, list, admin decision, cancel.
  Future<Json> leaveApplications() async =>
      ((await _get("/api/leave-applications")) as Map)
          .cast<String, dynamic>();
  Future<Json> applyLeave(Json data) async =>
      ((await _send("POST", "/api/leave-applications", data)) as Map)
          .cast<String, dynamic>();
  Future<Json> decideLeave(String id, String decision) async =>
      ((await _send("POST", "/api/leave-applications/$id/decision",
              {"decision": decision})) as Map)
          .cast<String, dynamic>();
  Future<Json> cancelLeave(String id) async =>
      ((await _send("POST", "/api/leave-applications/$id/cancel", {})) as Map)
          .cast<String, dynamic>();

  Future<AppUser> me() async {
    final body = await _get("/api/me");
    final j = body is Map && body["user"] is Map ? body["user"] : body;
    user = AppUser.fromJson((j as Map).cast<String, dynamic>());
    await _saveSession();
    return user!;
  }

  // ---- Generic CRUD modules --------------------------------------------
  Future<List<Json>> list(String module) async => _list(await _get("/api/$module"));
  Future<Json> create(String module, Json data) async =>
      ((await _send("POST", "/api/$module", data)) as Map).cast<String, dynamic>();
  Future<Json> update(String module, String id, Json data) async =>
      ((await _send("PUT", "/api/$module/$id", data)) as Map)
          .cast<String, dynamic>();
  Future<void> remove(String module, String id) async =>
      _send("DELETE", "/api/$module/$id");

  // ---- Kanta codes master lists (party + variety/product codes) ----
  // Same lists the Windows kanta software uses; admin edits here or
  // there, both sync through the server.
  Future<Json> labLots() async =>
      ((await _get("/api/lab/lots")) as Map).cast<String, dynamic>();
  Future<List<Json>> kantaCodes() async =>
      _list(await _get("/api/kanta/codes"));
  Future<void> createKantaCode(Json data) =>
      _send("POST", "/api/kanta/codes", data);
  Future<void> updateKantaCode(String id, Json data) =>
      _send("PUT", "/api/kanta/codes/$id", data);
  Future<void> deleteKantaCode(String id) =>
      _send("DELETE", "/api/kanta/codes/$id");
  Future<List<Json>> kantaParties() async =>
      _list(await _get("/api/kanta/parties"));
  Future<void> createKantaParty(Json data) =>
      _send("POST", "/api/kanta/parties", data);
  Future<void> updateKantaParty(String id, Json data) =>
      _send("PUT", "/api/kanta/parties/$id", data);
  Future<void> deleteKantaParty(String id) =>
      _send("DELETE", "/api/kanta/parties/$id");

  // ---- Admin users ------------------------------------------------------
  Future<List<AppUser>> users() async =>
      [for (final j in _list(await _get("/api/users"))) AppUser.fromJson(j)];
  Future<void> createUser(Json data) => _send("POST", "/api/users", data);
  Future<void> changeOwnPassword(String oldPassword, String newPassword) =>
      _send("POST", "/api/me/password",
          {"oldPassword": oldPassword, "newPassword": newPassword});
  Future<void> updateUser(String id, Json data) =>
      _send("PUT", "/api/users/$id", data);
  Future<void> deleteUser(String id) => _send("DELETE", "/api/users/$id");
  Future<void> deactivateUser(String id) =>
      _send("POST", "/api/users/$id/deactivate");
  Future<void> activateUser(String id) => _send("POST", "/api/users/$id/activate");

  // ---- Roles / departments (admin) --------------------------------------
  Future<List<AppRole>> roles() async =>
      [for (final j in _list(await _get("/api/roles"))) AppRole.fromJson(j)];
  Future<void> createRole(Json data) => _send("POST", "/api/roles", data);
  Future<void> updateRole(String id, Json data) =>
      _send("PUT", "/api/roles/$id", data);
  Future<void> deleteRole(String id) => _send("DELETE", "/api/roles/$id");

  // ---- Per-module summaries, contractor rates, backup -------------------
  /// GET /api/<module>/summary (accounts/store/labour/kitchen/...).
  Future<Json> moduleSummary(String module) async =>
      ((await _get("/api/$module/summary")) as Map).cast<String, dynamic>();

  /// اکاؤنٹنٹ summary: cash book, bank, party ledger, closing.
  Future<Json> accountantSummary({String? from, String? to}) async =>
      ((await _get("/api/accountant/summary", {
        if (from != null) "from": from,
        if (to != null) "to": to,
      })) as Map)
          .cast<String, dynamic>();

  Future<void> setContractorRates(String id, Map<String, num> rates) =>
      _send("PUT", "/api/contractors/$id/rates", {"rates": rates});

  Future<Json> backup() async =>
      ((await _get("/api/backup")) as Map).cast<String, dynamic>();

  Future<void> restoreBackup(Json backup) => _send(
      "POST", "/api/backup/restore", {"confirm": true, "backup": backup});

  // ---- Contractor work requests ----------------------------------------
  Future<List<Json>> requests() async => _list(await _get("/api/requests"));
  Future<void> createRequest(Json data) => _send("POST", "/api/requests", data);
  Future<void> approveRequest(String id) =>
      _send("POST", "/api/requests/$id/approve");
  Future<void> rejectRequest(String id) => _send("POST", "/api/requests/$id/reject");

  // ---- Messages / notifications / announcements -------------------------
  Future<List<Json>> messages() async => _list(await _get("/api/messages"));
  Future<void> sendMessage(Json data) => _send("POST", "/api/messages", data);
  Future<void> decideApproval(Object id, String decision) =>
      _send("POST", "/api/messages/$id/decide", {"decision": decision});
  Future<List<Json>> notifications() async =>
      _list(await _get("/api/notifications"));
  Future<void> readAllNotifications() =>
      _send("POST", "/api/notifications/read-all");
  Future<void> announce(Json data) => _send("POST", "/api/announcements", data);

  // ---- Phase 4: recipients, admin settings, audit ----------------------
  /// People the signed-in user may message (admin-controlled list).
  Future<List<Json>> messageRecipients() async =>
      _list(await _get("/api/messages/recipients"));

  /// Admin: notification switches + message-recipient control.
  Future<Json> adminSettings() async =>
      ((await _get("/api/admin/settings")) as Map).cast<String, dynamic>();
  Future<Json> saveAdminSettings(Json settings) async =>
      ((await _send("PUT", "/api/admin/settings", settings)) as Map)
          .cast<String, dynamic>();

  /// Per-change notify-owners toggle default for save forms.
  Future<Json> notificationSettings() async =>
      ((await _get("/api/notification-settings")) as Map)
          .cast<String, dynamic>();

  Future<List<Json>> auditLog(
          {String? user, String? module, String? action, String? from, String? to}) async =>
      _list(await _get("/api/audit", {
        if (user != null && user.isNotEmpty) "user": user,
        if (module != null && module.isNotEmpty) "module": module,
        if (action != null && action.isNotEmpty) "action": action,
        if (from != null && from.isNotEmpty) "from": from,
        if (to != null && to.isNotEmpty) "to": to,
        "limit": "500",
      }));

  Future<String> auditCsv({String? user, String? module}) async {
    final r = await http.get(
        _uri("/api/audit/export.csv", {
          if (user != null && user.isNotEmpty) "user": user,
          if (module != null && module.isNotEmpty) "module": module,
        }),
        headers: _headers);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw ApiException("HTTP ${r.statusCode}", r.statusCode);
    }
    return utf8.decode(r.bodyBytes);
  }

  // ---- Phase 3: gate numbers, varieties, stock board ----------------------
  /// Next automatic gate number for a date (preview; claimed on save).
  Future<Json> gateNext(String date) async =>
      ((await _get("/api/gate/next", {"date": date})) as Map)
          .cast<String, dynamic>();

  Future<List<Json>> varieties() async =>
      _list(await _get("/api/varieties"));

  Future<Json> createVariety(Json data) async =>
      ((await _send("POST", "/api/varieties", data)) as Map)
          .cast<String, dynamic>();

  /// Variety/party totals (bags/kg/maund, today/previous/total) + gates.
  Future<Json> stockBoard() async =>
      ((await _get("/api/stock/board")) as Map).cast<String, dynamic>();

  /// Crush / out movement: subtracts bags from remaining stock.
  Future<Json> percentage() async =>
      ((await _get("/api/percentage")) as Map).cast<String, dynamic>();

  Future<Json> stockMovement(Json data) async =>
      ((await _send("POST", "/api/stock/movements", data)) as Map)
          .cast<String, dynamic>();

  Future<List<Json>> stockGates({String? date, String? party, String? variety}) =>
      _get("/api/stock/gates", {
        if (date != null) "date": date,
        if (party != null) "party": party,
        if (variety != null) "variety": variety,
      }).then(_list);

  // ---- Daily work record --------------------------------------------------
  /// GET /api/daily?date=YYYY-MM-DD -> {date, totals, packingBySize,
  /// bySize, entries, previous, cumulative} for the Daily Record screen.
  Future<Json> daily(String date) async =>
      ((await _get("/api/daily", {"date": date})) as Map)
          .cast<String, dynamic>();

  // ---- Global search ------------------------------------------------------
  /// GET /api/search?q=... -> permission-aware grouped results
  /// [{type, module, id, title, subtitle, date}].
  Future<List<Json>> search(String q) async =>
      _list(await _get("/api/search", {"q": q.trim()}));

  // ---- AI section -------------------------------------------------------
  /// POST /api/ai/ask {question} -> local mill-data answer.
  Future<Json> aiAsk(String question) async =>
      ((await _send("POST", "/api/ai/ask", {"question": question})) as Map)
          .cast<String, dynamic>();

  /// GET /api/ai/state -> {visible, dataEntryControl, voiceReply}.
  /// Hidden/blocked users get visible:false (menu item disappears).
  Future<Json> aiState() async =>
      ((await _get("/api/ai/state")) as Map).cast<String, dynamic>();

  /// POST /api/ai/entry {command, photo?} -> AI enters gate data from a
  /// spoken/typed command and/or photo (needs admin-given control).
  Future<Json> aiEntry(String command, {String? photo}) async =>
      ((await _send("POST", "/api/ai/entry",
              {"command": command, if (photo != null) "photo": photo}))
          as Map)
          .cast<String, dynamic>();

  /// fix58: photo -> AI identifies thing/vehicle -> record search.
  Future<Json> aiPhotoSearch({String? photo, String? query, String? mode}) async =>
      ((await _send("POST", "/api/ai/photo-search",
              {if (photo != null) "photo": photo, if (query != null) "query": query, if (mode != null) "mode": mode}))
          as Map)
          .cast<String, dynamic>();

  /// Admin only: AI settings (GET). Super-only lock/hide enforced server.
  Future<Json> aiSettings() async =>
      ((await _get("/api/ai/settings")) as Map).cast<String, dynamic>();

  /// Admin only: AI provider + optional API key (server-only storage).
  Future<Json> saveAiSettings(Json data) async =>
      ((await _send("PUT", "/api/ai/settings", data)) as Map)
          .cast<String, dynamic>();

  // ---- Rates ticker (آج کے ریٹ) -------------------------------------------
  /// GET /api/rates -> {rates: [{id, name, nameEn, rate, date}], unit}.
  /// Any logged-in user; rates are server data, no app rebuild to change.
  Future<List<Json>> rates() async => _list(await _get("/api/rates"));

  /// Main admin only: replace today's rates [{name, nameEn, rate}, ...].
  Future<List<Json>> updateRates(List<Json> rates,
          {Json? ticker}) async =>
      _list(await _send("PUT", "/api/rates",
          {"rates": rates, if (ticker != null) "ticker": ticker}));

  /// Full ticker reply incl. on/off + schedule (admin editor).
  Future<Json> ratesFull() async =>
      ((await _get("/api/rates")) as Map).cast<String, dynamic>();

  // ---- Owner dashboard / khata / item search / staff (demo settings) -----
  /// GET /api/dashboard-owner -> {date, selectedWeight, weights,
  /// paddy{totalBags,totalKg,totalMaund,breakdown[]}, rice{...}, today{...}}.
  /// GET /api/app-config — dashboard boxes + editable lists (server).
  Future<Json> appConfig() async =>
      ((await _get("/api/app-config")) as Map).cast<String, dynamic>();

  /// PUT /api/app-config — main admin / ZZ only; all phones update,
  /// no new APK needed.
  Future<Json> saveAppConfig(Json config) async =>
      ((await _send("PUT", "/api/app-config", {"config": config})) as Map)
          .cast<String, dynamic>();

  Future<Json> dashboardOwner() async =>
      ((await _get("/api/dashboard-owner")) as Map).cast<String, dynamic>();

  /// GET /api/my-dashboard — own profile/hazri/salary/advance/baqaya/
  /// messages, only sections admin allowed for this person.
  Future<Json> myDashboard() async =>
      ((await _get("/api/my-dashboard")) as Map).cast<String, dynamic>();

  /// GET /api/dashboards — admin only: every role/user layout.
  Future<Json> dashboards() async =>
      ((await _get("/api/dashboards")) as Map).cast<String, dynamic>();

  /// PUT /api/dashboards {scope: user|role, key, layout|null}.
  Future<Json> saveDashboard(String scope, String key, Json? layout) async =>
      ((await _send("PUT", "/api/dashboards",
              {"scope": scope, "key": key, "layout": layout})) as Map)
          .cast<String, dynamic>();

  // ---- Factory cameras (DVR/NVR) -------------------------------------
  Future<List<Json>> cameras() async =>
      _list(await _get("/api/cameras"));
  Future<void> createCamera(Json data) => _send("POST", "/api/cameras", data);
  Future<void> updateCamera(String id, Json data) =>
      _send("PUT", "/api/cameras/$id", data);
  Future<void> deleteCamera(String id) => _send("DELETE", "/api/cameras/$id");

  /// POST /api/dashboard-weight {selectedWeight} — value sent as-is
  /// (number or label, exactly as the server offered it in `weights`).
  Future<Json> setDashboardWeight(Object selectedWeight) async =>
      ((await _send("POST", "/api/dashboard-weight",
              {"selectedWeight": selectedWeight})) as Map)
          .cast<String, dynamic>();

  /// GET /api/khata/:type/summary — type: kitchen|misc|labour|bardana|
  /// dailymazdoori|kachra. Gate entries/payments themselves are the
  /// generic collections khatagates / khatapayments (list/create/...).
  Future<Json> khataSummary(String type) async =>
      ((await _get("/api/khata/$type/summary")) as Map)
          .cast<String, dynamic>();

  /// POST /api/khata/:type/ok {contractorId} -> {message, whatsappUrl}.
  Future<Json> khataOk(String type, {Object? contractorId}) async =>
      ((await _send("POST", "/api/khata/$type/ok",
              {if (contractorId != null) "contractorId": contractorId}))
          as Map)
          .cast<String, dynamic>();

  /// fix60: POST /api/khata/:type/gate-ok {gateId} -> bill OK +
  /// {billText, whatsappUrl, summary} for print/share/WhatsApp.
  Future<Json> khataGateOk(String type, Object gateId) async =>
      ((await _send("POST", "/api/khata/$type/gate-ok", {"gateId": gateId}))
          as Map)
          .cast<String, dynamic>();

  /// GET /api/item-search?q= -> matching items across modules.
  Future<List<Json>> itemSearch(String q) async =>
      _list(await _get("/api/item-search", {"q": q.trim()}));

  /// GET /api/staff/:id/detail -> hazri / chutti / salary detail.
  /// Staff + salary rows are generic collections: staff, staffsalary.
  Future<Json> staffDetail(String id) async =>
      ((await _get("/api/staff/$id/detail")) as Map).cast<String, dynamic>();

  // ---- Summary / report / Excel -----------------------------------------
  Future<Json> summary() async =>
      ((await _get("/api/summary")) as Map).cast<String, dynamic>();

  Future<Json> dailySummary([String? date]) async =>
      ((await _get("/api/daily-summary",
              date == null ? null : {"date": date})) as Map)
          .cast<String, dynamic>();

  Future<Json> sendDailySummary() async =>
      ((await _send("POST", "/api/daily-summary/send", {})) as Map)
          .cast<String, dynamic>();

  Future<Json> report(String from, String to) async =>
      ((await _get("/api/report", {"from": from, "to": to})) as Map)
          .cast<String, dynamic>();

  Future<String> exportCsv(String module, String from, String to) async {
    final r = await http.get(
        _uri("/api/export/$module.csv", {"from": from, "to": to}),
        headers: _headers);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw ApiException("HTTP ${r.statusCode}", r.statusCode);
    }
    return utf8.decode(r.bodyBytes);
  }

  /// Real Excel .xlsx bytes from server (formatted, totals, Urdu/EN).
  Future<List<int>> exportXlsx(String module, String from, String to,
      {bool urdu = true}) async {
    final r = await http.get(
        _uri("/api/export/$module.xlsx",
            {"from": from, "to": to, "lang": urdu ? "ur" : "en"}),
        headers: _headers);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw ApiException("HTTP ${r.statusCode}", r.statusCode);
    }
    return r.bodyBytes;
  }

  Future<List<int>> templateXlsx(String module) async {
    final r = await http.get(_uri("/api/template/$module.xlsx"),
        headers: _headers);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw ApiException("HTTP ${r.statusCode}", r.statusCode);
    }
    return r.bodyBytes;
  }

  /// Excel import: preview (confirm=false) shows valid + bad rows,
  /// confirm=true adds. Header names auto-mapped Urdu/English.
  Future<Json> importXlsx(
          String module, List<int> bytes, bool confirm) async =>
      ((await _send("POST", "/api/import-xlsx/$module", {
        "fileBase64": base64Encode(bytes),
        "confirm": confirm
      })) as Map)
          .cast<String, dynamic>();

  // ---- Accountant statements / trial balance / ledger / quick entry ----
  Future<Json> accountantStatement(String type, String name,
          {String? from, String? to}) async =>
      ((await _get("/api/accountant/statement", {
        "type": type,
        "name": name,
        if (from != null) "from": from,
        if (to != null) "to": to,
      })) as Map)
          .cast<String, dynamic>();

  Future<List<int>> accountantStatementXlsx(String type, String name,
      {String? from, String? to, bool urdu = true}) async {
    final r = await http.get(
        _uri("/api/accountant/statement", {
          "type": type,
          "name": name,
          "format": "xlsx",
          "lang": urdu ? "ur" : "en",
          if (from != null) "from": from,
          if (to != null) "to": to,
        }),
        headers: _headers);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw ApiException("HTTP ${r.statusCode}", r.statusCode);
    }
    return r.bodyBytes;
  }

  Future<Json> trialBalance({String? from, String? to}) async =>
      ((await _get("/api/accountant/trial-balance", {
        if (from != null) "from": from,
        if (to != null) "to": to,
      })) as Map)
          .cast<String, dynamic>();

  Future<Json> ledgerSearch(String q, {String? from, String? to}) async =>
      ((await _get("/api/accountant/ledger-search", {
        "q": q,
        if (from != null) "from": from,
        if (to != null) "to": to,
      })) as Map)
          .cast<String, dynamic>();

  Future<Json> accountantEntry(Json data) async =>
      ((await _send("POST", "/api/accountant/entry", data)) as Map)
          .cast<String, dynamic>();

  /// Gate number -> party/rice/rate/amount/paid/balance/bank (fix27).
  Future<Json> accountantGate(String q) async =>
      ((await _get("/api/accountant/gate", {"q": q})) as Map)
          .cast<String, dynamic>();

  Future<Json> accountantGatePayment(Json data) async =>
      ((await _send("POST", "/api/accountant/gate", data)) as Map)
          .cast<String, dynamic>();

  Future<Json> accountantGateOk(Json data) async =>
      ((await _send("POST", "/api/accountant/gate-ok", data)) as Map)
          .cast<String, dynamic>();

  // ---- Office: Excel-like sheets + Word-like docs (accountant) ----
  Future<List<int>> officeExport(String id, String ext) async {
    final r = await http.get(_uri("/api/officedocs/$id/export.$ext"),
        headers: _headers);
    if (r.statusCode < 200 || r.statusCode >= 300) {
      throw ApiException("HTTP ${r.statusCode}", r.statusCode);
    }
    return r.bodyBytes;
  }

  Future<Json> officeImport(String filename, List<int> bytes) async =>
      ((await _send("POST", "/api/officedocs/import", {
        "filename": filename,
        "fileBase64": base64Encode(bytes),
      })) as Map)
          .cast<String, dynamic>();

  /// confirm=false -> preview {added?, badRows}; confirm=true -> imports.
  Future<Json> importCsv(String module, String csv, bool confirm) async =>
      ((await _send("POST", "/api/import/$module",
              {"csv": csv, "confirm": confirm})) as Map)
          .cast<String, dynamic>();
}
