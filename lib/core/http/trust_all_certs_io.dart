import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../host.dart';
import '../log/app_log.dart';

var _acceptInvalidCertificates = false;

void setAcceptInvalidCertificates(bool accept) {
  _acceptInvalidCertificates = accept;
  HttpOverrides.global = _CertificatePolicy();
  unawaited(_ChainRepair.sync());
}

Future<void> loadRepairedCertificates() => _ChainRepair.load();

Future<bool> repairCertificateChain(Object error) => _ChainRepair.settle(error);

final class _CertificatePolicy extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..badCertificateCallback = (cert, host, _) {
        if (_acceptInvalidCertificates) return true;
        if (_ChainRepair.approved(cert, host)) return true;
        _ChainRepair.note(cert, host);
        return false;
      };
}

abstract final class _ChainRepair {
  static const _intermediatesKey = 'tls.intermediates';
  static const _approvedKey = 'tls.approved';
  static const _max = 16;
  static const _channel = MethodChannel('zerk/tls');
  static final _pems = <String>[];
  static final _approved = <String, String>{};
  static final _repairs = <String, Future<bool>>{};

  static Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _pems.addAll(prefs.getStringList(_intermediatesKey) ?? const []);
      for (final entry in prefs.getStringList(_approvedKey) ?? const <String>[]) {
        final space = entry.indexOf(' ');
        if (space > 0) _approved[entry.substring(space + 1)] = entry.substring(0, space);
      }
    } catch (e) {
      debugPrint('[tls] stored certificates unreadable: $e');
    }
    await sync();
  }

  static Future<void> sync() async {
    if (!Host.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('set', {'insecure': _acceptInvalidCertificates, 'pems': _pems});
    } on MissingPluginException {
      return;
    } catch (e) {
      debugPrint('[tls] native trust update failed: $e');
    }
  }

  static bool approved(X509Certificate cert, String host) =>
      _approved[base64.encode(cert.der)] == host.toLowerCase() && DateTime.now().isBefore(cert.endValidity);

  static void note(X509Certificate cert, String host) {
    if (!Host.isAndroid) return;
    final url = certificateIssuerUrl(cert.der);
    if (url == null) return;
    final leaf = base64.encode(cert.der);
    _repairs.putIfAbsent('${host.toLowerCase()} $leaf', () => _repair(cert.der, host.toLowerCase(), url));
  }

  static Future<bool> settle(Object error) async {
    if (!'$error'.contains('CERTIFICATE_VERIFY_FAILED') || _repairs.isEmpty) return false;
    final pending = [..._repairs.entries];
    final results = await Future.wait([for (final e in pending) e.value]);
    for (final (i, ok) in results.indexed) {
      if (!ok) _repairs.remove(pending[i].key);
    }
    return results.contains(true);
  }

  static Future<bool> _repair(Uint8List leaf, String host, String url) async {
    final pem = await _download(url);
    if (pem == null) return false;
    final bool verified;
    try {
      verified = await _channel.invokeMethod<bool>('verify', {'leaf': leaf, 'intermediate': pem, 'host': host}) ?? false;
    } catch (e) {
      AppLog.write('[tls] chain check failed: $e');
      return false;
    }
    if (!verified) {
      AppLog.write('[tls] $host: the certificate from $url does not complete a trusted chain');
      return false;
    }
    AppLog.write('[tls] $host sent an incomplete certificate chain; completed it with the intermediate from $url');
    _approved.remove(_approved.entries.where((e) => e.value == host).map((e) => e.key).firstOrNull);
    _approved[base64.encode(leaf)] = host;
    if (!_pems.contains(pem)) _pems.add(pem);
    List<T> last<T>(List<T> list) => list.length > _max ? list.sublist(list.length - _max) : list;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_intermediatesKey, last(_pems));
      await prefs.setStringList(_approvedKey, last([for (final e in _approved.entries) '${e.value} ${e.key}']));
    } catch (e) {
      debugPrint('[tls] storing certificates failed: $e');
    }
    await sync();
    return true;
  }

  static Future<String?> _download(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        AppLog.write('[tls] intermediate download from $url answered ${response.statusCode}');
        return null;
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 15))) {
        bytes.add(chunk);
        if (bytes.length > 65536) return null;
      }
      return certificatePem(bytes.takeBytes());
    } catch (e) {
      AppLog.write('[tls] intermediate download from $url failed: $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

const _caIssuersOid = [0x06, 0x08, 0x2B, 0x06, 0x01, 0x05, 0x05, 0x07, 0x30, 0x02];
const _pkcs7SignedOid = [0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x07, 0x02];

bool _matches(Uint8List bytes, int at, List<int> pattern) {
  if (at + pattern.length > bytes.length) return false;
  for (var j = 0; j < pattern.length; j++) {
    if (bytes[at + j] != pattern[j]) return false;
  }
  return true;
}

@visibleForTesting
String? certificateIssuerUrl(Uint8List der) {
  for (var i = 0; i < der.length; i++) {
    if (!_matches(der, i, _caIssuersOid)) continue;
    var p = i + _caIssuersOid.length;
    if (p + 2 > der.length || der[p] != 0x86) continue;
    var length = der[p + 1];
    p += 2;
    if (length == 0x81 && p < der.length) {
      length = der[p];
      p++;
    } else if (length > 0x7F) {
      continue;
    }
    if (p + length > der.length) continue;
    final url = ascii.decode(der.sublist(p, p + length), allowInvalid: true);
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
  }
  return null;
}

@visibleForTesting
String? certificatePem(Uint8List bytes) {
  if (bytes.isEmpty) return null;
  const begin = '-----BEGIN CERTIFICATE-----', end = '-----END CERTIFICATE-----';
  if (bytes.first != 0x30) {
    final text = latin1.decode(bytes);
    final from = text.indexOf(begin), to = text.indexOf(end, from + 1);
    return from < 0 || to < 0 ? null : '${text.substring(from, to + end.length)}\n';
  }
  for (var i = 0; i < 32 && i < bytes.length; i++) {
    if (_matches(bytes, i, _pkcs7SignedOid)) return null;
  }
  final b64 = base64.encode(bytes);
  final lines = [for (var i = 0; i < b64.length; i += 64) b64.substring(i, i + 64 > b64.length ? b64.length : i + 64)];
  return '$begin\n${lines.join('\n')}\n$end\n';
}
