import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';

import '../l10n/atlas_strings.dart';

/// Parsed biblical scripture reference normalized to canonical 3-letter USFM/USX
/// book identifiers (https://ubsicap.github.io/usfm/identification/books.html).
///
/// Accepts USFM (`GEN 12:10`, `GEN.12.10`, `GEN 12`), OSIS (`Gen.12.10`, `Gen.12`),
/// localized book names/abbreviations (`Gn 12:10`, `Gênesis 12:10`, `1 Reis 6:1`),
/// or canonical 1..66 book numbers (`AtlasScriptureRef.fromBookNumber(1, chapter: 12)`).
@immutable
class AtlasScriptureRef {
  const AtlasScriptureRef({
    required this.bookUsfm,
    this.chapter,
    this.verse,
  });

  /// Canonical 3-letter USFM/USX book identifier (e.g. `GEN`, `2KI`, `MAT`, `ACT`).
  ///
  /// See https://ubsicap.github.io/usfm/identification/books.html.
  final String bookUsfm;
  final int? chapter;
  final int? verse;

  /// Corresponding OSIS book code (e.g. `Gen`, `2Kgs`, `Matt`, `Acts`).
  String get bookOsis => usfmToOsis[bookUsfm] ?? bookUsfm;

  /// Canonical USFM display string (e.g. `GEN 12:10`, `GEN 12`, or `GEN`).
  String get formatted => format();

  /// Formats this reference using an optional map of USFM 3-letter book codes
  /// to localized book labels (e.g. `{'GEN': 'Gn', 'JDG': 'Jz'}` or full names).
  ///
  /// Falls back to [fallbackBookNames] (if provided) and then [bookUsfm].
  String format({
    Map<String, String>? bookNames,
    Map<String, String>? fallbackBookNames,
  }) {
    final label = bookNames?[bookUsfm] ??
        fallbackBookNames?[bookUsfm] ??
        bookUsfm;
    if (chapter == null) return label;
    if (verse == null) return '$label $chapter';
    return '$label $chapter:$verse';
  }

  /// Returns built-in book abbreviations for [locale] keyed by USFM 3-letter code
  /// (`pt` -> Portuguese abbreviations like `Gn`, `Jz`, `Rt`; otherwise English).
  static Map<String, String> defaultBookNamesForLocale(Locale? locale) {
    if (locale?.languageCode.toLowerCase() == 'pt') {
      return defaultPtBrAbbreviations;
    }
    return usfmToOsis;
  }

  /// Creates a reference from canonical Protestant Bible book order (`1` = `GEN` .. `66` = `REV`).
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

  /// Parses flexible USFM, OSIS, or localized book reference strings:
  /// - `'GEN 12:10'`, `'GEN.12.10'`, `'Gen.12.10'`
  /// - `'Gn 12:10'`, `'Gênesis 12:10'`, `'1 Reis 6:1'`
  /// - Any custom names/abbreviations passed in [bookNames] (keyed by USFM code)
  static AtlasScriptureRef? tryParse(
    String input, {
    Map<String, String>? bookNames,
  }) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    final match = _refPattern.firstMatch(trimmed);
    if (match == null) return null;

    final rawBook = match.group(1)!;
    final usfm = normalizeBookToUsfm(rawBook, bookNames: bookNames);
    if (usfm == null) return null;

    final ch = match.group(2) != null ? int.tryParse(match.group(2)!) : null;
    final vs = match.group(3) != null ? int.tryParse(match.group(3)!) : null;
    return AtlasScriptureRef(bookUsfm: usfm, chapter: ch, verse: vs);
  }

  /// Normalizes a USFM code (`GEN`, `2KI`, `JDG`), OSIS code (`Gen`, `2Kgs`,
  /// `Judg`), built-in PT-BR name/abbreviation (`Gn`, `Gênesis`, `1 Reis`),
  /// or any value in [bookNames] (keyed by USFM) to canonical 3-letter USFM.
  static String? normalizeBookToUsfm(
    String code, {
    Map<String, String>? bookNames,
  }) {
    final cleaned = code.trim();
    if (cleaned.isEmpty) return null;

    final upper = cleaned.toUpperCase();
    if (usfmToOsis.containsKey(upper)) return upper;

    final compact = _compactKey(cleaned);
    if (compact.isEmpty) return null;

    if (bookNames != null && bookNames.isNotEmpty) {
      for (final entry in bookNames.entries) {
        if (_compactKey(entry.value) == compact) {
          final keyUpper = entry.key.trim().toUpperCase();
          if (usfmToOsis.containsKey(keyUpper)) return keyUpper;
        }
      }
    }

    return _builtinAliasToUsfm[compact];
  }

  static String _compactKey(String s) =>
      normalizeForSearch(s).replaceAll(RegExp(r'[\s.\-]+'), '');

  static final RegExp _refPattern = RegExp(
    r'^([1-3]?\s*[^\d\s.:]+(?:\s+[^\d\s.:]+)*)(?:[\s.]+(\d+)(?:[:.](\d+))?)?$',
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

  /// Built-in Portuguese (PT-BR) book abbreviations keyed by USFM 3-letter ID.
  static const Map<String, String> defaultPtBrAbbreviations = {
    'GEN': 'Gn',
    'EXO': 'Êx',
    'LEV': 'Lv',
    'NUM': 'Nm',
    'DEU': 'Dt',
    'JOS': 'Js',
    'JDG': 'Jz',
    'RUT': 'Rt',
    '1SA': '1Sm',
    '2SA': '2Sm',
    '1KI': '1Rs',
    '2KI': '2Rs',
    '1CH': '1Cr',
    '2CH': '2Cr',
    'EZR': 'Ed',
    'NEH': 'Ne',
    'EST': 'Et',
    'JOB': 'Jó',
    'PSA': 'Sl',
    'PRO': 'Pv',
    'ECC': 'Ec',
    'SNG': 'Ct',
    'ISA': 'Is',
    'JER': 'Jr',
    'LAM': 'Lm',
    'EZK': 'Ez',
    'DAN': 'Dn',
    'HOS': 'Os',
    'JOL': 'Jl',
    'AMO': 'Am',
    'OBA': 'Ob',
    'JON': 'Jn',
    'MIC': 'Mq',
    'NAM': 'Na',
    'HAB': 'Hc',
    'ZEP': 'Sf',
    'HAG': 'Ag',
    'ZEC': 'Zc',
    'MAL': 'Ml',
    'MAT': 'Mt',
    'MRK': 'Mc',
    'LUK': 'Lc',
    'JHN': 'Jo',
    'ACT': 'At',
    'ROM': 'Rm',
    '1CO': '1Co',
    '2CO': '2Co',
    'GAL': 'Gl',
    'EPH': 'Ef',
    'PHP': 'Fp',
    'COL': 'Cl',
    '1TH': '1Ts',
    '2TH': '2Ts',
    '1TI': '1Tm',
    '2TI': '2Tm',
    'TIT': 'Tt',
    'PHM': 'Fm',
    'HEB': 'Hb',
    'JAS': 'Tg',
    '1PE': '1Pe',
    '2PE': '2Pe',
    '1JN': '1Jo',
    '2JN': '2Jo',
    '3JN': '3Jo',
    'JUD': 'Jd',
    'REV': 'Ap',
  };

  /// Built-in Portuguese (PT-BR) full book names keyed by USFM 3-letter ID.
  static const Map<String, String> usfmToPtBrFullName = {
    'GEN': 'Gênesis',
    'EXO': 'Êxodo',
    'LEV': 'Levítico',
    'NUM': 'Números',
    'DEU': 'Deuteronômio',
    'JOS': 'Josué',
    'JDG': 'Juízes',
    'RUT': 'Rute',
    '1SA': '1 Samuel',
    '2SA': '2 Samuel',
    '1KI': '1 Reis',
    '2KI': '2 Reis',
    '1CH': '1 Crônicas',
    '2CH': '2 Crônicas',
    'EZR': 'Esdras',
    'NEH': 'Neemias',
    'EST': 'Ester',
    'JOB': 'Jó',
    'PSA': 'Salmos',
    'PRO': 'Provérbios',
    'ECC': 'Eclesiastes',
    'SNG': 'Cânticos',
    'ISA': 'Isaías',
    'JER': 'Jeremias',
    'LAM': 'Lamentações',
    'EZK': 'Ezequiel',
    'DAN': 'Daniel',
    'HOS': 'Oseias',
    'JOL': 'Joel',
    'AMO': 'Amós',
    'OBA': 'Obadias',
    'JON': 'Jonas',
    'MIC': 'Miqueias',
    'NAM': 'Naum',
    'HAB': 'Habacuque',
    'ZEP': 'Sofonias',
    'HAG': 'Ageu',
    'ZEC': 'Zacarias',
    'MAL': 'Malaquias',
    'MAT': 'Mateus',
    'MRK': 'Marcos',
    'LUK': 'Lucas',
    'JHN': 'João',
    'ACT': 'Atos',
    'ROM': 'Romanos',
    '1CO': '1 Coríntios',
    '2CO': '2 Coríntios',
    'GAL': 'Gálatas',
    'EPH': 'Efésios',
    'PHP': 'Filipenses',
    'COL': 'Colossenses',
    '1TH': '1 Tessalonicenses',
    '2TH': '2 Tessalonicenses',
    '1TI': '1 Timóteo',
    '2TI': '2 Timóteo',
    'TIT': 'Tito',
    'PHM': 'Filemom',
    'HEB': 'Hebreus',
    'JAS': 'Tiago',
    '1PE': '1 Pedro',
    '2PE': '2 Pedro',
    '1JN': '1 João',
    '2JN': '2 João',
    '3JN': '3 João',
    'JUD': 'Judas',
    'REV': 'Apocalipse',
  };

  static final Map<String, String> _builtinAliasToUsfm = _buildAliasMap();

  static Map<String, String> _buildAliasMap() {
    final map = <String, String>{};
    for (final e in usfmToOsis.entries) {
      map[_compactKey(e.value)] = e.key;
    }
    for (final e in usfmToPtBrFullName.entries) {
      map.putIfAbsent(_compactKey(e.value), () => e.key);
    }
    for (final e in defaultPtBrAbbreviations.entries) {
      map.putIfAbsent(_compactKey(e.value), () => e.key);
    }
    return map;
  }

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
