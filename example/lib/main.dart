import 'package:aletheia_atlas/aletheia_atlas.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  runApp(const AtlasExampleApp());
}

class AtlasExampleApp extends StatelessWidget {
  const AtlasExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Aletheia Atlas Example',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF8C4A32),
        useMaterial3: true,
      ),
      home: const AtlasHomePage(),
    );
  }
}

class AtlasHomePage extends StatefulWidget {
  const AtlasHomePage({super.key});

  @override
  State<AtlasHomePage> createState() => _AtlasHomePageState();
}

class _AtlasHomePageState extends State<AtlasHomePage> {
  final _controller = AtlasController(locale: const Locale('pt', 'BR'));
  bool _minimalUi = false;
  Locale _locale = const Locale('pt', 'BR');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPt = _locale.languageCode == 'pt';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Aletheia Atlas'),
        actions: [
          TextButton.icon(
            onPressed: () {
              setState(() {
                _locale = isPt ? const Locale('en') : const Locale('pt', 'BR');
              });
            },
            icon: const Icon(Icons.translate),
            label: Text(isPt ? 'PT' : 'EN'),
          ),
          TextButton.icon(
            onPressed: () => setState(() => _minimalUi = !_minimalUi),
            icon: Icon(_minimalUi ? Icons.layers : Icons.layers_clear),
            label: Text(_minimalUi ? 'Full UI' : 'Minimal UI'),
          ),
          IconButton(
            tooltip: isPt ? 'Ir para Jerusalém' : 'Fly to Jerusalem',
            onPressed: () => _controller.selectPlaceBySlug('jerusalem'),
            icon: const Icon(Icons.my_location),
          ),
        ],
      ),
      body: AletheiaAtlas(
        controller: _controller,
        locale: _locale,
        uiConfig: _minimalUi
            ? const AtlasUiConfig.minimal()
            : const AtlasUiConfig.full(),
        onVerseReferenceTap: (usfmRef) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Scripture reference (USFM): $usfmRef')),
          );
        },
        onOpenLink: (uri) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Open external link: $uri')),
          );
          //launch the uri
          launchUrl(uri);
        },
        // Add the translation needed
        //this is the portuguese bible translation
        // look for [scripture_ref.dart] [canonicalUsfmBooks] to see the bookNames structure
        bookNames: {
          'GEN': 'Gn',
          'EXO': 'Êx',
          'LEV': 'Lv',
          'NUM': 'Nm',
          'DEU': 'Dt',
          'JOS': 'Js',
          'JDG': 'Jz',
          'RUT': 'Rt',
          '1SA': '1 Sm',
          '2SA': '2 Sm',
          '1KI': '1 Rs',
          '2KI': '2 Rs',
          '1CH': '1 Cr',
          '2CH': '2 Cr',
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
          '1CO': '1 Co',
          '2CO': '2 Co',
          'GAL': 'Gl',
          'EPH': 'Ef',
          'PHP': 'Fp',
          'COL': 'Cl',
          '1TH': '1 Ts',
          '2TH': '2 Ts',
          '1TI': '1 Tm',
          '2TI': '2 Tm',
          'TIT': 'Tt',
          'PHM': 'Fm',
          'HEB': 'Hb',
          'JAS': 'Tg',
          '1PE': '1 Pe',
          '2PE': '2 Pe',
          '1JN': '1 Jo',
          '2JN': '2 Jo',
          '3JN': '3 Jo',
          'JUD': 'Jd',
          'REV': 'Ap',
        },
      ),
    );
  }
}
