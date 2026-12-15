import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub_link.dart';

enum HubNoticeKind { announcement, available, episode }

final class HubNotice {
  const HubNotice({
    required this.id,
    required this.kind,
    required this.title,
    this.text = '',
    this.at,
    this.itemId,
    this.tmdbId,
    this.tmdbType,
  });

  final String id;
  final HubNoticeKind kind;
  final String title;
  final String text;
  final DateTime? at;
  final String? itemId;
  final int? tmdbId;
  final String? tmdbType;

  static HubNotice? fromJson(Map<String, Object?> j) {
    final id = j['id'], title = j['title'];
    final kind = HubNoticeKind.values.asNameMap()[j['kind']];
    if (id is! String || title is! String || kind == null || title.trim().isEmpty) return null;
    final tmdb = j['tmdb'] is Map ? j['tmdb'] as Map : const {};
    return HubNotice(
      id: id,
      kind: kind,
      title: title.trim(),
      text: j['text'] is String ? (j['text'] as String).trim() : '',
      at: DateTime.tryParse(j['at'] as String? ?? '')?.toLocal(),
      itemId: j['itemId'] is String ? j['itemId'] as String : null,
      tmdbId: tmdb['id'] is int ? tmdb['id'] as int : null,
      tmdbType: tmdb['type'] is String ? tmdb['type'] as String : null,
    );
  }
}

abstract final class HubNotices {
  static final items = ValueNotifier<List<HubNotice>>(const []);
  static final unread = ValueNotifier<int>(0);

  static const _seenKey = 'hub.notices.seen';
  static Set<String>? _seen;
  static DateTime? _fetchedAt;
  static String? _forUser;

  static bool isUnread(HubNotice n) => !(_seen ?? const {}).contains(n.id);

  static Future<Set<String>> _loadSeen() async {
    final cached = _seen;
    if (cached != null) return cached;
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = prefs.getString(_seenKey);
      return _seen = raw == null ? <String>{} : {for (final v in jsonDecode(raw) as List) '$v'};
    } catch (_) {
      return _seen = <String>{};
    }
  }

  static Future<void> refresh({required String token, required String userId, bool force = false}) async {
    if (!HubLink.linked) {
      clear();
      return;
    }
    final now = DateTime.now();
    final last = _fetchedAt;
    if (_forUser != userId) {
      items.value = const [];
      unread.value = 0;
    } else if (!force && last != null && now.difference(last) < const Duration(minutes: 10)) {
      return;
    }
    _fetchedAt = now;
    _forUser = userId;
    try {
      final raw = await HubLink.fetchNotifications(token: token, userId: userId);
      if (raw == null) return;
      final seen = await _loadSeen();
      final list = [for (final j in raw) ?HubNotice.fromJson(j)];
      final firstRun = seen.isEmpty && !(await SharedPreferences.getInstance()).containsKey(_seenKey);
      if (firstRun) {
        seen.addAll([for (final n in list) if (n.kind != HubNoticeKind.announcement) n.id]);
        await _saveSeen(seen);
      }
      items.value = list;
      unread.value = list.where(isUnread).length;
    } catch (e) {
      debugPrint('[notices] $e');
    }
  }

  static Future<void> markAllRead() async {
    final seen = await _loadSeen();
    seen.addAll([for (final n in items.value) n.id]);
    await _saveSeen(seen);
    unread.value = 0;
  }

  static Future<void> _saveSeen(Set<String> seen) async {
    final current = {for (final n in items.value) n.id};
    final kept = [...seen.where(current.contains), ...seen.where((s) => !current.contains(s))].take(400).toList();
    _seen = kept.toSet();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_seenKey, jsonEncode(kept));
  }

  static void clear() {
    items.value = const [];
    unread.value = 0;
    _fetchedAt = null;
    _forUser = null;
  }
}
