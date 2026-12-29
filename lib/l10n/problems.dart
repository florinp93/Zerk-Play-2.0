import '../core/emby/emby_api_exception.dart';
import '../data/seerr_api.dart';
import '../data/tmdb_api.dart';
import 'app_localizations.dart';

extension L10nProblems on L10n {
  String serverProblem(Object e, {bool signIn = false}) {
    if (e is EmbyApiException) {
      if (signIn && e.statusCode == 401) return errorWrongCredentials;
      final said = e.serverMessage;
      final text = e.refused ? errorServerRefused : errorServerProblem('${e.statusCode}');
      return said == null ? text : '$text\n${errorServerSaid(said)}';
    }
    final s = '$e';
    if (s.contains('HandshakeException') || s.contains('CERTIFICATE_VERIFY_FAILED')) return errorCertificate;
    if (s.contains('SocketException') || s.contains('Connection') || s.contains('TimeoutException')) return errorUnreachable;
    return s;
  }

  String seerrProblem(SeerrProblem p) => switch (p.kind) {
        SeerrProblemKind.notConfigured => seerrNotConfigured,
        SeerrProblemKind.notSeerr => seerrNotSeerr('${p.url}', p.status ?? 0),
        SeerrProblemKind.unreachable => seerrUnreachable('${p.url}'),
        SeerrProblemKind.keyRejected => seerrKeyRejected,
        SeerrProblemKind.keyCheckFailed => seerrKeyCheckFailed(p.status ?? 0),
      };

  String tmdbProblem(TmdbProblem p) => switch (p.kind) {
        TmdbProblemKind.invalidKey => tmdbInvalidKey,
        TmdbProblemKind.error => tmdbError(p.status ?? 0, p.message ?? ''),
        TmdbProblemKind.unreachable => tmdbUnreachable,
      };
}
