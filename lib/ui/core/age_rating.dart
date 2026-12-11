abstract final class AgeRating {
  static const _romanian = {
    'G': 'AG',
    'PG': 'AP-12',
    'PG-13': 'AP-12',
    'R': 'N-15',
    'NC-17': 'IM-18',
    'TV-Y': 'AG',
    'TV-Y7': 'AG',
    'TV-G': 'AG',
    'TV-PG': 'AP',
    'TV-14': '15',
    'TV-MA': '18',
  };

  static String? local(String? rating, String localeName) {
    if (rating == null || rating.isEmpty) return rating;
    if (!localeName.startsWith('ro')) return rating;
    final key = rating.toUpperCase().replaceFirst(RegExp(r'^US-'), '');
    return _romanian[key] ?? rating;
  }
}
