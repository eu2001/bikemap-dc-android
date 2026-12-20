import '../localization.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// First-run introduction: what the app has and how to use it. Shown once
/// per phone, before the map (so also after a reinstall or on a new phone).
/// Perfil → "Rever a apresentação do app" opens it again.
class IntroScreen extends StatefulWidget {
  const IntroScreen({super.key, required this.onDone});

  /// "Começar" or "Pular".
  final VoidCallback onDone;

  static const _prefKey = 'intro_seen_v1';

  /// On a storage error, count it as seen: never block the map.
  static Future<bool> wasSeen() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_prefKey) ??
          false;
    } catch (e) {
      debugPrint('intro load error: $e');
      return true;
    }
  }

  static Future<void> markSeen() async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_prefKey, true);
    } catch (e) {
      debugPrint('intro save error: $e');
    }
  }

  /// Opens it again from the profile.
  static void open(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) =>
            IntroScreen(onDone: () => Navigator.of(ctx).pop())));
  }

  @override
  State<IntroScreen> createState() => _IntroScreenState();
}

class _Step {
  const _Step(this.emoji, this.text);
  final String emoji;
  final String text;
}

class _Page {
  const _Page({
    required this.title,
    required this.color,
    this.emoji,
    this.intro,
    this.steps = const [],
  });
  final String title;
  final Color color;

  /// Null shows the app logo.
  final String? emoji;
  final String? intro;
  final List<_Step> steps;
}

get _pages => <_Page>[
  _Page(
    title: L('Welcome to BikeMap DC', 'Bienvenido a BikeMap DC'),
    color: Color(0xFFC62828),
    intro: L('The map for people who ride in the DC area. See in one minute what you can do.', 'El mapa de quienes pedalean en el área de DC. Mira en un minuto lo que puedes hacer.'),
  ),
  _Page(
    title: L('Everything on the map', 'Todo en el mapa'),
    color: Color(0xFF1565C0),
    emoji: '🗺️',
    steps: [
      _Step('🚲', L('Bike lanes, bike racks, bike share, air pumps, shops and Metro stations.', 'Ciclovías, biciestacionamientos, bicis compartidas, bombas de aire, tiendas y estaciones de Metro.')),
      _Step('☰', L('In the corner menu, choose what shows on the map.', 'En el menú de la esquina, elige qué se muestra en el mapa.')),
      _Step('👆', L('Tap a place to see the details.', 'Toca un lugar para ver los detalles.')),
    ],
  ),
  _Page(
    title: L('Bike racks', 'Biciestacionamientos'),
    color: Color(0xFF2E7D32),
    emoji: '🚲',
    steps: [
      _Step('🔒', L('See if it\'s secure, covered and usually has space, according to people who\'ve used it.', 'Mira si es seguro, techado y si suele haber lugar, según quienes ya lo usaron.')),
      _Step('⭐', L('Used it? Tap "Rate now" and help others.', '¿Ya lo usaste? Toca "Calificar ahora" y ayuda a otros.')),
      _Step('➕', L('Missing one? Tap "Add bike rack".', '¿Falta alguno? Toca "Agregar biciestacionamiento".')),
    ],
  ),
  _Page(
    title: L("Park where it's safer", 'Estaciona donde es más seguro'),
    color: const Color(0xFF4A5666),
    emoji: '🔐',
    steps: [
      _Step('🔟', L('Every area has a bike theft grade from 0 (safest) to 10 (most dangerous).', 'Cada zona tiene una nota de robo de bicis de 0 (más seguro) a 10 (más peligroso).')),
      _Step('🗺️', L('Turn on "Theft risk map" in the corner menu and tap where you want to park.', 'Activa "Mapa de riesgo de robo" en el menú y toca donde quieres estacionar.')),
      _Step('🔓', L('The numbers show how many bikes were reported stolen in each area in the past 12 months.', 'Los números muestran cuántas bicis se reportaron robadas en cada zona en los últimos 12 meses.')),
    ],
  ),
  _Page(
    title: L('Plan your route', 'Planea tu ruta'),
    color: Color(0xFF0277BD),
    emoji: '🧭',
    steps: [
      _Step('🔍', L('Tap "Where to?" and enter your destination.', 'Toca "¿A dónde?" y escribe tu destino.')),
      _Step('🛣️', L('Compare options: distance, time, hills and how much is on bike lanes.', 'Compara opciones: distancia, tiempo, subidas y cuánto va por ciclovía.')),
      _Step('▶️', L('Tap "Start ride on this route" to follow the path.', 'Toca "Iniciar paseo en esta ruta" para seguir el camino.')),
    ],
  ),
  _Page(
    title: L('Record your rides', 'Graba tus paseos'),
    color: Color(0xFF6A1B9A),
    emoji: '🚴',
    steps: [
      _Step('▶️', L('In Rides, tap "Start ride". You can lock your screen.', 'En Paseos, toca "Iniciar paseo". Puedes bloquear la pantalla.')),
      _Step('📊', L('Track distance, time and CO₂ avoided for the month and year.', 'Sigue la distancia, el tiempo y el CO₂ evitado del mes y del año.')),
      _Step('🔐', L('Your rides are saved to your account.', 'Tus paseos se guardan en tu cuenta.')),
    ],
  ),
  _Page(
    title: L('Ride with friends', 'Pedalea con amigos'),
    color: Color(0xFFEF6C00),
    emoji: '👥',
    steps: [
      _Step('🔍', L('In Friends, search by username and tap "Connect".', 'En Amigos, busca por nombre de usuario y toca "Conectar".')),
      _Step('🏆', L('Like your friends\' rides and check the leaderboard.', 'Dale me gusta a los paseos de tus amigos y mira el ranking.')),
      _Step('📅', L('In "Group rides", plan rides together.', 'En "Rodadas grupales", organicen paseos juntos.')),
    ],
  ),
  _Page(
    title: L('Ride more safely', 'Pedalea con más seguridad'),
    color: Color(0xFFC62828),
    emoji: '⚠️',
    steps: [
      _Step('⚠️', L('The map shows the areas with the most bike crashes. Turn on "Crash index" in the corner menu to see a grade from 0 to 10 for each area.', 'El mapa muestra las zonas con más accidentes de ciclistas. Activa "Índice de accidentes" en el menú para ver una nota de 0 a 10 en cada zona.')),
      _Step('🔊', L('While you ride, the app alerts you about danger areas and roads closed to bikes.', 'Mientras pedaleas, la app te avisa de zonas peligrosas y vías cerradas a bicicletas.')),
      _Step('🚧', L('Saw a problem on a bike lane or a theft? Let us know in the app.', '¿Viste un problema en la ciclovía o un robo? Avísanos en la app.')),
    ],
  ),
];

class _IntroScreenState extends State<IntroScreen> {
  final _controller = PageController();
  int _index = 0;

  bool get _last => _index == _pages.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _goTo(int page) => _controller.animateToPage(page,
      duration: const Duration(milliseconds: 280), curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final color = _pages[_index].color;
    // Android back button: previous page first.
    return PopScope(
      canPop: _index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index > 0) _goTo(_index - 1);
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 48,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _last
                      ? null
                      : TextButton(
                          onPressed: widget.onDone,
                          child: Text(L('Skip', 'Omitir'),
                              style: TextStyle(
                                  fontSize: 16, color: Colors.black54)),
                        ),
                ),
              ),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _pages.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (_, i) => _PageView(page: _pages[i]),
                ),
              ),
              Semantics(
                label: L('Screen ${_index + 1} of ${_pages.length}', 'Pantalla ${_index + 1} de ${_pages.length}'),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < _pages.length; i++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: i == _index ? 22 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: i == _index ? color : Colors.black12,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: color,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _last ? widget.onDone : () => _goTo(_index + 1),
                  child: Text(_last ? L('Get started', 'Comenzar') : L('Next', 'Siguiente'),
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PageView extends StatelessWidget {
  const _PageView({required this.page});
  final _Page page;

  @override
  Widget build(BuildContext context) {
    // Scrolls on small phones or with large text; centered otherwise.
    return LayoutBuilder(
      builder: (_, box) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (page.emoji == null)
                Image.asset('assets/branding/logo.png', width: 190, height: 190)
              else
                Container(
                  width: 120,
                  height: 120,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: page.color.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: ExcludeSemantics(
                      child: Text(page.emoji!,
                          style: const TextStyle(fontSize: 58))),
                ),
              const SizedBox(height: 24),
              Text(page.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 26, fontWeight: FontWeight.bold)),
              const SizedBox(height: 18),
              if (page.intro != null)
                Text(page.intro!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 17, height: 1.4, color: Colors.black87)),
              for (final s in page.steps)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 40,
                        child: ExcludeSemantics(
                            child: Text(s.emoji,
                                style: const TextStyle(fontSize: 23))),
                      ),
                      Expanded(
                        child: Text(s.text,
                            style: const TextStyle(
                                fontSize: 16.5,
                                height: 1.35,
                                color: Colors.black87)),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}
