import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'hub_link.dart';
import 'promo_rules.dart';
import 'release.dart';

export 'promo_rules.dart';

final class Promo extends ChangeNotifier {
  Promo({String? hub, DateTime Function()? clock, this._client})
      : _hub = hub ?? Release.hub,
        _clock = clock ?? DateTime.now;

  static const _configKey = 'promo.config.v1';
  static const _budgetKey = 'promo.budget.v1';

  final String _hub;
  final DateTime Function() _clock;
  final http.Client? _client;

  PromoConfig _config = PromoConfig.defaults;
  DateTime? _fetchedAt;
  late PromoBudget _budget = PromoBudget(clock: _clock);
  bool _loaded = false;
  Future<void>? _fetching;
  final _pairs = <PromoSrc, PairSession>{};

  final moment = ValueNotifier<PromoSrc?>(null);

  PromoConfig get config => _config;

  PromoBudget get budget => _budget;

  DateTime get now => _clock();

  PromoOffer? get offer => _config.offerOn(_clock());

  Uri _api(String path) {
    var h = _hub.trim();
    if (!h.contains('://')) h = 'https://$h';
    return Uri.parse(h).replace(path: path, query: null, fragment: null);
  }

  String get pairSite {
    final uri = _api('/pair');
    return '${uri.host}${uri.hasPort && uri.port != 443 && uri.port != 80 ? ':${uri.port}' : ''}/pair';
  }

  Future<T> _with<T>(Future<T> Function(http.Client c) run) async {
    final own = _client == null;
    final c = _client ?? http.Client();
    try {
      return await run(c);
    } finally {
      if (own) c.close();
    }
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();
    Object? decode(String? raw) {
      if (raw == null) return null;
      try {
        return jsonDecode(raw);
      } on FormatException {
        return null;
      }
    }
    final cache = PromoCache.fromJson(decode(prefs.getString(_configKey)));
    if (cache != null) {
      _config = cache.config;
      _fetchedAt = cache.fetchedAt;
    }
    final stored = prefs.getString(_budgetKey);
    _budget = PromoBudget.fromJson(decode(stored), _clock);
    if (stored == null) await _saveBudget();
    notifyListeners();
  }

  Future<void> ensureFresh() async {
    await load();
    final at = _fetchedAt;
    if (at != null && PromoCache(_config, at).freshAt(_clock())) return;
    await (_fetching ??= _fetch().whenComplete(() => _fetching = null));
  }

  Future<void> _fetch() async {
    try {
      final res = await _with((c) => c.get(_api('/api/app/promo'), headers: {'accept': 'application/json'}))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) throw StateError('HTTP ${res.statusCode}');
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is! Map) throw const FormatException('not an object');
      _config = PromoConfig.fromJson(json);
      _fetchedAt = _clock();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_configKey, jsonEncode(PromoCache(_config, _fetchedAt!).toJson()));
    } catch (e) {
      debugPrint('[promo] config: $e');
      if (_fetchedAt == null || !PromoCache(_config, _fetchedAt!).freshAt(_clock())) _config = PromoConfig.defaults;
    }
    notifyListeners();
  }

  Future<void> _saveBudget() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_budgetKey, jsonEncode(_budget.toJson()));
  }

  bool canInterrupt(PromoSrc src, {bool busy = false}) => _loaded && _budget.canInterrupt(src, busy: busy);

  Future<void> queue(PromoSrc src) async {
    await load();
    _budget.queue(src);
    await _saveBudget();
  }

  bool offerMoment({bool busy = false}) {
    if (!_loaded || moment.value != null) return false;
    for (final src in _budget.queued) {
      if (!_budget.canInterrupt(src, busy: busy)) continue;
      _budget.markShown(src);
      unawaited(_saveBudget());
      moment.value = src;
      return true;
    }
    return false;
  }

  void markShown(PromoSrc src) {
    _budget.markShown(src);
    unawaited(_saveBudget());
  }

  void dismiss(PromoSrc src) {
    _budget.dismiss(src);
    unawaited(_saveBudget());
  }

  void notNow(PromoSrc src) {
    _budget.notNow(src);
    unawaited(_saveBudget());
    notifyListeners();
  }

  void neverAgain(PromoSrc src) {
    _budget.neverAgain(src);
    unawaited(_saveBudget());
    notifyListeners();
  }

  Future<PairSession> startPair({
    required PromoSrc src,
    required String serverUrl,
    required String serverName,
    required String serverType,
    bool fresh = false,
  }) async {
    final cached = _pairs[src];
    if (!fresh && cached != null && cached.usableAt(_clock())) return cached;
    final device = await HubLink.deviceId();
    final res = await _with((c) => c.post(
          _api('/api/app/pair'),
          headers: {'content-type': 'application/json', 'accept': 'application/json'},
          body: jsonEncode({
            'device': device,
            'serverUrl': serverUrl,
            'serverName': serverName,
            'serverType': serverType,
            'src': src.id,
          }),
        )).timeout(const Duration(seconds: 15));
    Object? json;
    try {
      json = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      json = null;
    }
    final session = res.statusCode == 200 ? PairSession.fromJson(json, src) : null;
    if (session == null) throw StateError('pair: HTTP ${res.statusCode}');
    _pairs[src] = session;
    return session;
  }

  Future<PairStatus> pairStatus(PairSession session) async {
    try {
      final res = await _with((c) => c.get(_api('/api/app/pair/${Uri.encodeComponent(session.pair)}'),
          headers: {'accept': 'application/json'})).timeout(const Duration(seconds: 10));
      Object? json;
      try {
        json = jsonDecode(utf8.decode(res.bodyBytes));
      } on FormatException {
        json = null;
      }
      final status = PairStatus.parse(res.statusCode, json);
      if (status is PairExpired || status is PairLinked) _pairs.remove(session.src);
      return status;
    } catch (e) {
      return PairFailed('$e');
    }
  }

  @override
  void dispose() {
    moment.dispose();
    super.dispose();
  }
}
