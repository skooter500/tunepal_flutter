/// A tune from the collection, My Tunes or an ABC file.
class Tune {
  const Tune({
    required this.tunepalId,
    required this.title,
    this.altTitle = '',
    this.type = '',
    this.key = '',
    this.meter = '',
    this.source = '',
    this.id,
    this.notation,
    this.savedId,
    this.starred = false,
    this.match,
  });

  /// The same for a tune wherever it is, including on tunepal.org.
  final String tunepalId;
  final String title;
  final String altTitle;
  final String type;
  final String key;
  final String meter;

  /// Tune books' names for lists, by full name. The library fills this in.
  static Map<String, String> shortSources = const {};

  /// The full name of the tune book it came from, or empty for the player's own.
  final String source;

  /// Its row in the collection.
  final int? id;

  /// Left out of search results, for [TuneLibrary.notation] to load.
  final String? notation;

  /// Its row in My Tunes.
  final int? savedId;
  final bool starred;

  /// How well it fits what was played, up to 1.
  final double? match;

  String get details => _join([type, key, shortSources[source] ?? source]);

  /// [details] for a list with only one tune book's tunes.
  String get detailsInBook => _join([altTitle, type, key]);

  static String _join(List<String> parts) =>
      parts.where((part) => part.isNotEmpty).join(' · ');

  /// Its page on tunepal.org, which only has tunes from tune books.
  String? get link => source.isEmpty
      ? null
      : 'https://tunepal.org/index.html#!/tune/${Uri.encodeQueryComponent(tunepalId)}';

  /// This tune's ABC with the names and types [other] is listed under.
  Tune withDetails(Tune other) => Tune(
    tunepalId: tunepalId,
    title: other.title,
    altTitle: other.altTitle,
    type: other.type,
    key: other.key,
    meter: meter,
    source: source,
    id: other.id,
    notation: notation,
  );
}
