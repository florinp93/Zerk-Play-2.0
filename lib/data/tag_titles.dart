import '../l10n/app_localizations.dart';
import '../l10n/tag_names_ro.dart';
import 'seerr_api.dart';
import 'title_tags.dart';

bool _ro(L10n l10n) => l10n.localeName.startsWith('ro');

String lowerFirst(String s) =>
    s.length > 1 && s[1] == s[1].toLowerCase() ? s[0].toLowerCase() + s.substring(1) : s;

String tagLabel(L10n l10n, TitleTag tag) =>
    tag.isKeyword && _ro(l10n) ? (tagRo(tag.name)?.label ?? tag.name) : tag.name;

String? tagRowTitle(L10n l10n, TitleTag tag) {
  if (!_ro(l10n)) return l10n.becauseYouLikeTag(tag.name);
  if (tag.isKeyword) {
    final ro = tagRo(tag.name);
    return ro == null ? null : l10n.becauseYouLikeTag(ro.phrase);
  }
  final genres = tag.name.split(' · ').map(lowerFirst).join(' și ');
  return l10n.becauseYouLikeTag('${tag.type == SeerrMediaType.tv ? 'serialele' : 'filmele'} de $genres');
}
