import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:window_manager/window_manager.dart';
import 'analysis.dart';
import 'core.dart';
import 'puzzles.dart';

bool get isDesktop => !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (isDesktop) {
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        size: Size(1360, 860),
        minimumSize: Size(900, 640),
        center: true,
        backgroundColor: kBg,
        titleBarStyle: TitleBarStyle.hidden, // our own title bar + buttons
        title: 'ChessLens',
      ),
      () async {
        await windowManager.show();
        await windowManager.focus();
      },
    );
  } else if (!kIsWeb) {
    // Android: draw behind the notch / status bar, but keep time, icons & battery visible.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
    ));
  }
  runApp(const ChessLensApp());
}

class ChessLensApp extends StatelessWidget {
  const ChessLensApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'ChessLens',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: kBg,
          colorScheme: const ColorScheme.dark(primary: kGreen, surface: kPanel),
          useMaterial3: true,
          pageTransitionsTheme: const PageTransitionsTheme(builders: {
            TargetPlatform.android: ZoomPageTransitionsBuilder(),
            TargetPlatform.windows: ZoomPageTransitionsBuilder(),
          }),
        ),
        builder: (context, child) => isDesktop || kIsWeb
            ? Column(children: [const TitleBar(), Expanded(child: child!)])
            : child!,
        home: const Home(),
      );
}

class TitleBar extends StatefulWidget {
  const TitleBar({super.key});
  @override
  State<TitleBar> createState() => _TitleBarState();
}

class _TitleBarState extends State<TitleBar> with WindowListener {
  bool max = false;
  @override
  void initState() {
    super.initState();
    if (isDesktop) windowManager.addListener(this);
  }

  @override
  void dispose() {
    if (isDesktop) windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => max = true);
  @override
  void onWindowUnmaximize() => setState(() => max = false);

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFF0F0E0C),
        child: SizedBox(
          height: 36,
          child: Row(children: [
            Expanded(
              child: (isDesktop ? (Widget c) => DragToMoveArea(child: c) : (Widget c) => c)(
                Row(children: const [
                  SizedBox(width: 12),
                  Icon(Icons.blur_circular, size: 18, color: kGreen),
                  SizedBox(width: 8),
                  Text('ChessLens', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                ]),
              ),
            ),
            if (!isDesktop) const SizedBox(width: 140),
            if (isDesktop) _btn(Icons.remove, () => windowManager.minimize()),
            if (isDesktop) _btn(max ? Icons.filter_none : Icons.crop_square, () async {
              (await windowManager.isMaximized()) ? windowManager.unmaximize() : windowManager.maximize();
            }),
            if (isDesktop) _btn(Icons.close, () => windowManager.close(), danger: true),
          ]),
        ),
      );

  Widget _btn(IconData i, VoidCallback f, {bool danger = false}) => SizedBox(
        width: 46,
        height: 36,
        child: InkWell(
          onTap: f,
          hoverColor: danger ? const Color(0xFFE81123) : Colors.white12,
          child: Icon(i, size: 16),
        ),
      );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > 800;
    final pages = [const GamesPage(), const PuzzlePage()];
    final body = AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: KeyedSubtree(key: ValueKey(tab), child: pages[tab]));
    if (wide) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            backgroundColor: const Color(0xFF1C1A18),
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(icon: Icon(Icons.analytics_outlined), selectedIcon: Icon(Icons.analytics), label: Text('Review')),
              NavigationRailDestination(icon: Icon(Icons.extension_outlined), selectedIcon: Icon(Icons.extension), label: Text('Train')),
            ],
          ),
          Expanded(child: body),
        ]),
      );
    }
    return Scaffold(
      body: SafeArea(bottom: false, child: body),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF1C1A18),
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.analytics), label: 'Review'),
          NavigationDestination(icon: Icon(Icons.extension), label: 'Train'),
        ],
      ),
    );
  }
}

class GamesPage extends StatefulWidget {
  const GamesPage({super.key});
  @override
  State<GamesPage> createState() => _GamesPageState();
}

class _GamesPageState extends State<GamesPage> {
  final ctl = TextEditingController();
  String site = 'chess.com';
  List<GameInfo> games = [];
  bool loading = false;
  String? error;

  String _tag(String pgn, String t) => RegExp('\\[$t "([^"]*)"\\]').firstMatch(pgn)?.group(1) ?? '';

  Future<void> load() async {
    final u = ctl.text.trim();
    if (u.isEmpty) return;
    setState(() {
      loading = true;
      error = null;
      games = [];
    });
    try {
      final list = <GameInfo>[];
      if (site == 'chess.com') {
        final a = await http.get(Uri.parse('https://api.chess.com/pub/player/${u.toLowerCase()}/games/archives'));
        if (a.statusCode != 200) throw 'Player not found on chess.com';
        final archives = (jsonDecode(a.body)['archives'] as List).cast<String>();
        for (final url in archives.reversed.take(2)) {
          final r = await http.get(Uri.parse(url));
          for (final g in (jsonDecode(r.body)['games'] as List).reversed) {
            final pgn = g['pgn'] as String? ?? '';
            if (pgn.isEmpty || g['rules'] != 'chess') continue;
            list.add(GameInfo(g['white']['username'], g['black']['username'], _tag(pgn, 'Result'), pgn, 'chess.com',
                _tag(pgn, 'Date'),
                whiteElo: '${g['white']['rating']}', blackElo: '${g['black']['rating']}', termination: _tag(pgn, 'Termination')));
          }
          if (list.length >= 20) break;
        }
      } else {
        final r = await http.get(Uri.parse('https://lichess.org/api/games/user/$u?max=20&pgnInJson=true&opening=true'),
            headers: {'Accept': 'application/x-ndjson'});
        if (r.statusCode != 200) throw 'Player not found on Lichess';
        for (final line in const LineSplitter().convert(r.body)) {
          if (line.trim().isEmpty) continue;
          final g = jsonDecode(line);
          if (g['variant'] != 'standard') continue;
          final pgn = g['pgn'] as String;
          list.add(GameInfo(_tag(pgn, 'White'), _tag(pgn, 'Black'), _tag(pgn, 'Result'), pgn, 'lichess', _tag(pgn, 'Date'),
              whiteElo: _tag(pgn, 'WhiteElo'), blackElo: _tag(pgn, 'BlackElo'), termination: g['status']?.toString()));
        }
      }
      setState(() => games = list.take(20).toList());
      if (list.isEmpty) setState(() => error = 'No games found.');
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Game Review', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        const Text('Enter your username to load your newest games.', style: TextStyle(color: Colors.white60)),
        const SizedBox(height: 16),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'chess.com', label: Text('Chess.com')),
            ButtonSegment(value: 'lichess', label: Text('Lichess')),
          ],
          selected: {site},
          onSelectionChanged: (s) => setState(() => site = s.first),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextField(
              controller: ctl,
              onSubmitted: (_) => load(),
              decoration: InputDecoration(
                hintText: 'Username',
                filled: true,
                fillColor: kPanel,
                prefixIcon: const Icon(Icons.person),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20)),
            onPressed: loading ? null : load,
            icon: loading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.search),
            label: const Text('Find games'),
          ),
        ]),
        if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.redAccent))),
        const SizedBox(height: 16),
        Expanded(
          child: ListView.builder(
            itemCount: games.length,
            itemBuilder: (context, i) {
              final g = games[i];
              final me = ctl.text.trim().toLowerCase();
              final meWhite = g.white.toLowerCase() == me;
              final won = (g.result == '1-0' && meWhite) || (g.result == '0-1' && !meWhite);
              final draw = g.result == '1/2-1/2';
              return TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 250 + i * 40),
                builder: (context, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 20 * (1 - v)), child: child)),
                child: Card(
                  color: kPanel,
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: draw ? Colors.grey : (won ? kGreen : const Color(0xFFFA412D)),
                      child: Text(draw ? '½' : (won ? 'W' : 'L'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                    ),
                    title: Text('${g.white} (${g.whiteElo})  vs  ${g.black} (${g.blackElo})', overflow: TextOverflow.ellipsis),
                    subtitle: Text('${g.date}  ·  ${g.result}  ·  ${g.site}', style: const TextStyle(color: Colors.white54)),
                    trailing: FilledButton(
                      onPressed: () => Navigator.push(
                          context, MaterialPageRoute(builder: (_) => AnalysisPage(game: g, flipped: !meWhite && me.isNotEmpty))),
                      child: const Text('Analyze'),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}
