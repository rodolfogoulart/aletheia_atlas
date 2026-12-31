import 'package:aletheia_atlas/aletheia_atlas.dart';
import 'package:material_ui/material_ui.dart';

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
                _locale = isPt
                    ? const Locale('en')
                    : const Locale('pt', 'BR');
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
        onVerseReferenceTap: (osisRef) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Scripture reference: $osisRef')),
          );
        },
        onOpenLink: (uri) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Open external link: $uri')),
          );
        },
      ),
    );
  }
}
