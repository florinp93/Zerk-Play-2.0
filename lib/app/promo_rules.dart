enum PromoSrc {
  lockedTogether('locked-together'),
  lockedProfiles('locked-profiles'),
  lockedMyList('locked-mylist'),
  settingsCard('settings-card'),
  homeCard('home-card'),
  momentSeerr('moment-seerr'),
  momentSecondDevice('moment-second-device'),
  screensaver('screensaver');

  const PromoSrc(this.id);

  final String id;

  bool get interrupts => this == homeCard || this == momentSeerr || this == momentSecondDevice;

  bool get moment => this == momentSeerr || this == momentSecondDevice;
}

enum PromoRole { owner, viewer }

final class PromoSurfaces {
  const PromoSurfaces({
    this.locked = true,
    this.settings = true,
    this.home = true,
    this.moments = true,
    this.viewer = true,
  });

  factory PromoSurfaces.fromJson(Object? raw) {
    final j = raw is Map ? raw : const {};
    bool flag(String key) => j[key] is bool ? j[key] as bool : true;
    return PromoSurfaces(
      locked: flag('locked'),
      settings: flag('settings'),
      home: flag('home'),
      moments: flag('moments'),
      viewer: flag('viewer'),
    );
  }

  final bool locked;
  final bool settings;
  final bool home;
  final bool moments;
  final bool viewer;

  Map<String, Object?> toJson() =>
      {'locked': locked, 'settings': settings, 'home': home, 'moments': moments, 'viewer': viewer};
}

final class PromoOffer {
  const PromoOffer({required this.percent, required this.plan, required this.until, this.code});

  static PromoOffer? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final percent = raw['percent'];
    final until = DateTime.tryParse('${raw['until'] ?? ''}');
    if (percent is! num || percent <= 0 || until == null) return null;
    final code = raw['code'];
    return PromoOffer(
      percent: percent.round(),
      plan: raw['plan'] is String ? raw['plan'] as String : '',
      until: DateTime(until.year, until.month, until.day),
      code: code is String && code.isNotEmpty ? code : null,
    );
  }

  final int percent;
  final String plan;
  final DateTime until;
  final String? code;

  bool activeOn(DateTime now) => !DateTime(now.year, now.month, now.day).isAfter(until);

  Map<String, Object?> toJson() => {
        'percent': percent,
        'plan': plan,
        'until': '${until.year.toString().padLeft(4, '0')}-${until.month.toString().padLeft(2, '0')}-'
            '${until.day.toString().padLeft(2, '0')}',
        'code': code,
      };
}

final class PromoConfig {
  const PromoConfig({this.enabled = true, this.surfaces = const PromoSurfaces(), this.trialDays = 7, this.offer});

  static const defaults = PromoConfig();

  factory PromoConfig.fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    final days = raw['trialDays'];
    return PromoConfig(
      enabled: raw['enabled'] is bool ? raw['enabled'] as bool : true,
      surfaces: PromoSurfaces.fromJson(raw['surfaces']),
      trialDays: days is num && days >= 0 ? days.round() : 7,
      offer: PromoOffer.fromJson(raw['offer']),
    );
  }

  final bool enabled;
  final PromoSurfaces surfaces;
  final int trialDays;
  final PromoOffer? offer;

  PromoOffer? offerOn(DateTime now) => offer != null && offer!.activeOn(now) ? offer : null;

  bool allows(PromoSrc src, PromoRole role) {
    if (!enabled) return false;
    if (role == PromoRole.viewer) {
      return surfaces.viewer &&
          (src == PromoSrc.lockedTogether || src == PromoSrc.lockedProfiles || src == PromoSrc.lockedMyList);
    }
    return switch (src) {
      PromoSrc.lockedTogether || PromoSrc.lockedProfiles || PromoSrc.lockedMyList => surfaces.locked,
      PromoSrc.settingsCard => surfaces.settings,
      PromoSrc.homeCard || PromoSrc.screensaver => surfaces.home,
      PromoSrc.momentSeerr || PromoSrc.momentSecondDevice => surfaces.moments,
    };
  }

  Map<String, Object?> toJson() =>
      {'enabled': enabled, 'surfaces': surfaces.toJson(), 'trialDays': trialDays, 'offer': offer?.toJson()};
}

final class PromoCache {
  const PromoCache(this.config, this.fetchedAt);

  static const maxAge = Duration(hours: 24);

  static PromoCache? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse('${raw['fetchedAt'] ?? ''}');
    if (at == null) return null;
    return PromoCache(PromoConfig.fromJson(raw['config']), at);
  }

  final PromoConfig config;
  final DateTime fetchedAt;

  bool freshAt(DateTime now) => now.difference(fetchedAt) < maxAge && !fetchedAt.isAfter(now);

  Map<String, Object?> toJson() => {'config': config.toJson(), 'fetchedAt': fetchedAt.toIso8601String()};
}

final class PromoBudget {
  PromoBudget({
    required this.clock,
    DateTime? firstUse,
    this.lastPrompt,
    Set<String>? never,
    Map<String, DateTime>? snoozed,
    Set<String>? shown,
    Set<String>? pending,
    this.dismissals = 0,
  })  : firstUse = firstUse ?? clock(),
        never = never ?? <String>{},
        snoozed = snoozed ?? <String, DateTime>{},
        shown = shown ?? <String>{},
        pending = pending ?? <String>{};

  static const quietStart = Duration(days: 3);
  static const gap = Duration(days: 14);
  static const snooze = Duration(days: 30);
  static const maxDismissals = 3;

  final DateTime Function() clock;
  final DateTime firstUse;
  DateTime? lastPrompt;
  final Set<String> never;
  final Map<String, DateTime> snoozed;
  final Set<String> shown;
  final Set<String> pending;
  int dismissals;

  factory PromoBudget.fromJson(Object? raw, DateTime Function() clock) {
    if (raw is! Map) return PromoBudget(clock: clock);
    DateTime? date(Object? v) => v is String ? DateTime.tryParse(v) : null;
    Set<String> strings(Object? v) => {for (final s in v is List ? v : const []) if (s is String) s};
    final snoozed = raw['snoozed'];
    return PromoBudget(
      clock: clock,
      firstUse: date(raw['firstUse']),
      lastPrompt: date(raw['lastPrompt']),
      never: strings(raw['never']),
      snoozed: {
        if (snoozed is Map)
          for (final MapEntry(:key, :value) in snoozed.entries)
            if (key is String && date(value) != null) key: date(value)!,
      },
      shown: strings(raw['shown']),
      pending: strings(raw['pending']),
      dismissals: raw['dismissals'] is num ? (raw['dismissals'] as num).toInt() : 0,
    );
  }

  Map<String, Object?> toJson() => {
        'firstUse': firstUse.toIso8601String(),
        'lastPrompt': lastPrompt?.toIso8601String(),
        'never': never.toList(),
        'snoozed': {for (final MapEntry(:key, :value) in snoozed.entries) key: value.toIso8601String()},
        'shown': shown.toList(),
        'pending': pending.toList(),
        'dismissals': dismissals,
      };

  bool pastQuietStart() => !clock().isBefore(firstUse.add(quietStart));

  bool canInterrupt(PromoSrc src, {bool busy = false}) {
    if (!src.interrupts || busy) return false;
    final now = clock();
    if (dismissals >= maxDismissals || never.contains(src.id)) return false;
    if (src.moment && shown.contains(src.id)) return false;
    final launch = src == PromoSrc.homeCard && !shown.contains(src.id);
    if (!launch && now.isBefore(firstUse.add(quietStart))) return false;
    final last = lastPrompt;
    if (last != null && now.isBefore(last.add(gap))) return false;
    final until = snoozed[src.id];
    if (until != null && now.isBefore(until)) return false;
    return true;
  }

  bool showsQuietly(PromoSrc src) =>
      dismissals < maxDismissals && !never.contains(PromoSrc.homeCard.id) && !never.contains(src.id);

  void queue(PromoSrc src) {
    if (src.moment && !shown.contains(src.id) && !never.contains(src.id)) pending.add(src.id);
  }

  List<PromoSrc> get queued => [for (final s in PromoSrc.values) if (pending.contains(s.id)) s];

  void markShown(PromoSrc src) {
    lastPrompt = clock();
    shown.add(src.id);
    pending.remove(src.id);
  }

  void dismiss(PromoSrc src) => dismissals++;

  void notNow(PromoSrc src) {
    snoozed[src.id] = clock().add(snooze);
    dismissals++;
  }

  void neverAgain(PromoSrc src) {
    never.add(src.id);
    pending.remove(src.id);
    dismissals++;
  }
}

sealed class PairStatus {
  const PairStatus();

  static PairStatus parse(int status, Object? json) {
    final map = json is Map ? json : const {};
    if (status == 404 || map['code'] == 'expired' || map['status'] == 'expired') return const PairExpired();
    if (status != 200) return PairFailed('http-$status');
    return switch (map['status']) {
      'pending' => const PairPending(),
      'linked' when map['code'] is String && (map['code'] as String).isNotEmpty => PairLinked(map['code'] as String),
      _ => const PairFailed('bad-answer'),
    };
  }
}

final class PairPending extends PairStatus {
  const PairPending();
}

final class PairLinked extends PairStatus {
  const PairLinked(this.code);

  final String code;
}

final class PairExpired extends PairStatus {
  const PairExpired();
}

final class PairFailed extends PairStatus {
  const PairFailed(this.reason);

  final String reason;
}

final class PairSession {
  const PairSession({required this.pair, required this.url, required this.expires, required this.src});

  static PairSession? fromJson(Object? raw, PromoSrc src) {
    if (raw is! Map) return null;
    final pair = raw['pair'];
    final url = raw['url'];
    if (pair is! String || pair.isEmpty || url is! String || url.isEmpty) return null;
    return PairSession(pair: pair, url: url, expires: DateTime.tryParse('${raw['expires'] ?? ''}'), src: src);
  }

  final String pair;
  final String url;
  final DateTime? expires;
  final PromoSrc src;

  bool usableAt(DateTime now) => expires == null || now.isBefore(expires!.subtract(const Duration(minutes: 2)));
}
