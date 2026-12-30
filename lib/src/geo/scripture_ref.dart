import 'package:flutter/foundation.dart';

/// Parsed biblical scripture reference normalized to canonical 3-letter USFM/USX
/// book identifiers (https://ubsicap.github.io/usfm/identification/books.html).
///
/// Accepts USFM (`GEN 12:10`, `GEN.12.10`, `GEN 12`), OSIS (`Gen.12.10`, `Gen.12`),
/// or canonical 1..66 book numbers (`AtlasScriptureRef.fromBookNumber(1, chapter: 12)`).
@immutable
class AtlasScriptureRef {
  const AtlasScriptureRef({
    required this.bookUsfm,
    this.chapter,
    this.verse,
  });

  /// Canonical 3-letter USFM/USX book identifier (e.g. `GEN`, `2KI`, `MAT`, `ACT`).
  final String bookUsfm;
  final int? chapter;
  final int? verse;

  /// Corresponding OSIS book code (e.g. `Gen`, `2Kgs`, `Matt`, `Acts`).
  String get bookOsis => usfmToOsis[bookUsfm] ?? bookUsfm;

  /// Formatted display string (e.g. `GEN 12:10`, `GEN 12`, or `GEN`).
  String get formatted {
    if (chapter == null) return bookUsfm;
    if (verse == null) return '$bookUsfm $chapter';
    return '$bookUsfm $chapter:$verse';
  }

  /// Creates a reference from canonical Protestant Bible book order (`1` = `GEN` .. `66` = `REV`).
  ///
  /// Same as Aletheia Books Number
  static AtlasScriptureRef? fromBookNumber(
    int bookNumber, {
    int? chapter,
    int? verse,
  }) {
    if (bookNumber < 1 || bookNumber > canonicalUsfmBooks.length) return null;
    return AtlasScriptureRef(
      bookUsfm: canonicalUsfmBooks[bookNumber - 1],
      chapter: chapter,
      verse: verse,
    );
  }

  /// Parses flexible USFM or OSIS reference strings:
  /// - `'GEN 12:10'`, `'GEN.12.10'`, `'Gen.12.10'`
  /// - `'GEN 12'`, `'Gen.12'`
  /// - `'GEN'`, `'Gen'`
  static AtlasScriptureRef? tryParse(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    final match = _refPattern.firstMatch(trimmed);
    if (match == null) return null;

    final rawBook = match.group(1)!;
    final usfm = normalizeBookToUsfm(rawBook);
    if (usfm == null) return null;

    final ch = match.group(2) != null ? int.tryParse(match.group(2)!) : null;
    final vs = match.group(3) != null ? int.tryParse(match.group(3)!) : null;
    return AtlasScriptureRef(bookUsfm: usfm, chapter: ch, verse: vs);
  }

  /// Normalizes either a USFM code (`GEN`, `2KI`, `JDG`) or an OSIS code
  /// (`Gen`, `2Kgs`, `Judg`) to canonical 3-letter USFM.
  static String? normalizeBookToUsfm(String code) {
    final cleaned = code.trim();
    if (cleaned.isEmpty) return null;
    final upper = cleaned.toUpperCase();
    if (usfmToOsis.containsKey(upper)) return upper;
    //
    if (usfmToPtBrFullName.values.contains(upper.replaceAll(' ', ''))) {
      return usfmToPtBrFullName.keys.firstWhere(
          (k) => usfmToPtBrFullName[k] == upper.replaceAll(' ', ''));
    }
    //
    return _osisLowerToUsfm[cleaned.toLowerCase()];
  }

  static final RegExp _refPattern = RegExp(
    r'^([1-3]?[A-Za-z]+)(?:[\s.]+(\d+)(?:[:.](\d+))?)?$',
  );

  /// 66 canonical Protestant books in standard order (1..66) using USFM 3-letter IDs.
  static const List<String> canonicalUsfmBooks = [
    'GEN',
    'EXO',
    'LEV',
    'NUM',
    'DEU',
    'JOS',
    'JDG',
    'RUT',
    '1SA',
    '2SA',
    '1KI',
    '2KI',
    '1CH',
    '2CH',
    'EZR',
    'NEH',
    'EST',
    'JOB',
    'PSA',
    'PRO',
    'ECC',
    'SNG',
    'ISA',
    'JER',
    'LAM',
    'EZK',
    'DAN',
    'HOS',
    'JOL',
    'AMO',
    'OBA',
    'JON',
    'MIC',
    'NAM',
    'HAB',
    'ZEP',
    'HAG',
    'ZEC',
    'MAL',
    'MAT',
    'MRK',
    'LUK',
    'JHN',
    'ACT',
    'ROM',
    '1CO',
    '2CO',
    'GAL',
    'EPH',
    'PHP',
    'COL',
    '1TH',
    '2TH',
    '1TI',
    '2TI',
    'TIT',
    'PHM',
    'HEB',
    'JAS',
    '1PE',
    '2PE',
    '1JN',
    '2JN',
    '3JN',
    'JUD',
    'REV',
  ];

  /// Exact mapping from USFM 3-letter identifiers to OSIS book identifiers.
  static const Map<String, String> usfmToOsis = {
    'GEN': 'Gen',
    'EXO': 'Exod',
    'LEV': 'Lev',
    'NUM': 'Num',
    'DEU': 'Deut',
    'JOS': 'Josh',
    'JDG': 'Judg',
    'RUT': 'Ruth',
    '1SA': '1Sam',
    '2SA': '2Sam',
    '1KI': '1Kgs',
    '2KI': '2Kgs',
    '1CH': '1Chr',
    '2CH': '2Chr',
    'EZR': 'Ezra',
    'NEH': 'Neh',
    'EST': 'Esth',
    'JOB': 'Job',
    'PSA': 'Ps',
    'PRO': 'Prov',
    'ECC': 'Eccl',
    'SNG': 'Song',
    'ISA': 'Isa',
    'JER': 'Jer',
    'LAM': 'Lam',
    'EZK': 'Ezek',
    'DAN': 'Dan',
    'HOS': 'Hos',
    'JOL': 'Joel',
    'AMO': 'Amos',
    'OBA': 'Obad',
    'JON': 'Jonah',
    'MIC': 'Mic',
    'NAM': 'Nah',
    'HAB': 'Hab',
    'ZEP': 'Zeph',
    'HAG': 'Hag',
    'ZEC': 'Zech',
    'MAL': 'Mal',
    'MAT': 'Matt',
    'MRK': 'Mark',
    'LUK': 'Luke',
    'JHN': 'John',
    'ACT': 'Acts',
    'ROM': 'Rom',
    '1CO': '1Cor',
    '2CO': '2Cor',
    'GAL': 'Gal',
    'EPH': 'Eph',
    'PHP': 'Phil',
    'COL': 'Col',
    '1TH': '1Thess',
    '2TH': '2Thess',
    '1TI': '1Tim',
    '2TI': '2Tim',
    'TIT': 'Titus',
    'PHM': 'Phlm',
    'HEB': 'Heb',
    'JAS': 'Jas',
    '1PE': '1Pet',
    '2PE': '2Pet',
    '1JN': '1John',
    '2JN': '2John',
    '3JN': '3John',
    'JUD': 'Jude',
    'REV': 'Rev',
  };

  static Map<String, String> usfmToPtBrFullName = {
    'GEN': 'GENESIS',
    'EXO': 'EXODO',
    'LEV': 'LEVITICOS',
    'NUM': 'NUMEROS',
    'DEU': 'DEUTERONOMIO',
    'JOS': 'JOSUE',
    'JDG': 'JUIZES',
    'RUT': 'RUTE',
    '1SA': '1SAMUEL',
    '2SA': '2SAMUEL',
    '1KI': '1REIS',
    '2KI': '2REIS',
    '1CH': '1CRONICAS',
    '2CH': '2CRONICAS',
    'EZR': 'ESDRAS',
    'NEH': 'NEEMIAS',
    'EST': 'ESTER',
    'JOB': 'JO',
    'PSA': 'SALMOS',
    'PRO': 'PROVERBIOS',
    'ECC': 'ECLESIASTES',
    'SNG': 'CANTO DOS CÂNTICOS',
    'ISA': 'ISAIAS',
    'JER': 'JEREMIAS',
    'LAM': 'LAMENTAÇÕES',
    'EZK': 'EZEQUIEL',
    'DAN': 'DANIEL',
    'HOS': 'OSEIAS',
    'JOL': 'JOEL',
    'AMO': 'AMOS',
    'OBA': 'OBADIAS',
    'JON': 'JONAS',
    'MIC': 'MIQUEIAS',
    'NAM': 'NAHUM',
    'HAB': 'HABACUQUE',
    'ZEP': 'SOFONIAS',
    'HAG': 'AGEU',
    'ZEC': 'ZACARIAS',
    'MAL': 'MALAQUIAS',
    'MAT': 'MATEUS',
    'MRK': 'MARCOS',
    'LUK': 'LUCAS',
    'JHN': 'JOAO',
    'ACT': 'ATOS',
    'ROM': 'ROMANOS',
    '1CO': '1CORINTIOS',
    '2CO': '2CORINTIOS',
    'GAL': 'GALATAS',
    'EPH': 'EFESIOS',
    'PHP': 'FILIPENSES',
    'COL': 'COLOSSENSES',
    '1TH': '1TESSALONICENSES',
    '2TH': '2TESSALONICENSES',
    '1TI': '1TIMOTEO',
    '2TI': '2TIMOTEO',
    'TIT': 'TITO',
    'PHM': 'FILEMON',
    'HEB': 'HEBREUS',
    'JAS': 'TIAGO',
    '1PE': '1PEDRO',
    '2PE': '2PEDRO',
    '1JN': '1JOAO',
    '2JN': '2JOAO',
    '3JN': '3JOAO',
    'JUD': 'JUDAS',
    'REV': 'APOCALIPSE',
  };

  static final Map<String, String> _osisLowerToUsfm = {
    for (final e in usfmToOsis.entries) e.value.toLowerCase(): e.key,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AtlasScriptureRef &&
          bookUsfm == other.bookUsfm &&
          chapter == other.chapter &&
          verse == other.verse;

  @override
  int get hashCode => Object.hash(bookUsfm, chapter, verse);

  @override
  String toString() => formatted;
}
