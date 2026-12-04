import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';
import 'analysis.dart';
import 'core.dart';
import 'puzzles.dart';
import 'library.dart';
import 'play.dart';

final appNavigator = GlobalKey<NavigatorState>();

bool get isDesktop =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = (_) => const RecoveryView();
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
        navigatorKey: appNavigator,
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
            ? Column(children: [
                const TitleBar(),
                Expanded(child: child ?? const SizedBox.shrink())
              ])
            : child ?? const SizedBox.shrink(),
        home: const Home(),
      );
}

/// A recoverable view instead of Flutter's blank grey release error screen.
class RecoveryView extends StatelessWidget {
  const RecoveryView({super.key});
  @override
  Widget build(BuildContext context) => Material(
        color: kBg,
        child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.refresh, size: 40, color: kGreen),
          const SizedBox(height: 12),
          const Text('This view could not open.',
              style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          FilledButton(
              onPressed: () {
                appNavigator.currentState?.pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const Home()),
                    (_) => false);
              },
              child: const Text('Return to saved games')),
        ])),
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
              child: (isDesktop
                  ? (Widget c) => DragToMoveArea(child: c)
                  : (Widget c) => c)(
                Row(children: [
                  const SizedBox(width: 12),
                  Image.asset('assets/brands/chesslens.png',
                      width: 22, height: 22),
                  const SizedBox(width: 8),
                  const Text('ChessLens',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                ]),
              ),
            ),
            if (!isDesktop) const SizedBox(width: 140),
            if (isDesktop) _btn(Icons.remove, () => windowManager.minimize()),
            if (isDesktop)
              _btn(max ? Icons.filter_none : Icons.crop_square, () async {
                (await windowManager.isMaximized())
                    ? windowManager.unmaximize()
                    : windowManager.maximize();
              }),
            if (isDesktop)
              _btn(Icons.close, () => windowManager.close(), danger: true),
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
  final pages = const [GamesPage(), PlayPage(), PuzzlePage()];
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > 800;
    final body = IndexedStack(index: tab, children: pages);
    if (wide) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            backgroundColor: const Color(0xFF1C1A18),
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            labelType: NavigationRailLabelType.all,
            destinations: const [
              NavigationRailDestination(
                  icon: Icon(Icons.analytics_outlined),
                  selectedIcon: Icon(Icons.analytics),
                  label: Text('Review')),
              NavigationRailDestination(
                  icon: Icon(Icons.smart_toy_outlined),
                  selectedIcon: Icon(Icons.smart_toy),
                  label: Text('Play')),
              NavigationRailDestination(
                  icon: Icon(Icons.extension_outlined),
                  selectedIcon: Icon(Icons.extension),
                  label: Text('Train')),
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
          NavigationDestination(icon: Icon(Icons.smart_toy), label: 'Play'),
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

/// A saved chess.com or lichess account.
class Account {
  final String site, user;
  const Account(this.site, this.user);
  String get key => '$site:$user';
  static Account? parse(String s) {
    final i = s.indexOf(':');
    return i <= 0 ? null : Account(s.substring(0, i), s.substring(i + 1));
  }
}

String pgnTag(String pgn, String t) =>
    RegExp('\\[$t "([^"]*)"\\]').firstMatch(pgn)?.group(1) ?? '';

class SiteLogo extends StatelessWidget {
  final String site;
  final double size;
  const SiteLogo(this.site, {super.key, this.size = 20});
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          site == 'chess.com'
              ? 'assets/brands/chesscom.png'
              : 'assets/brands/lichess.png',
          fit: BoxFit.contain,
        ),
      );
}

class _GamesPageState extends State<GamesPage> {
  final ctl = TextEditingController();
  String site = 'chess.com';
  List<Account> accounts = [];
  Account? active;
  List<GameInfo> games = [];
  bool loading = false;
  bool restored = false;
  bool showSaved = true;
  List<SavedGame> savedGames = [];
  String? error;

  @override
  void initState() {
    super.initState();
    _restore();
    GameLibrary.changes.addListener(_reloadLibrary);
  }

  @override
  void dispose() {
    GameLibrary.changes.removeListener(_reloadLibrary);
    ctl.dispose();
    super.dispose();
  }

  Future<void> _reloadLibrary() async {
    final saved = await GameLibrary.load();
    if (mounted) setState(() => savedGames = saved);
  }

  Future<void> _restore() async {
    final p = await SharedPreferences.getInstance();
    final saved = (p.getStringList('accounts') ?? [])
        .map(Account.parse)
        .whereType<Account>()
        .toList();
    final last = Account.parse(p.getString('active') ?? '');
    final library = await GameLibrary.load();
    if (!mounted) return;
    setState(() {
      accounts = saved;
      savedGames = library;
      restored = true;
    });
    final start =
        saved.where((a) => a.key == last?.key).firstOrNull ?? saved.firstOrNull;
    if (start != null) load(start);
  }

  Future<void> _persist() async {
    final p = await SharedPreferences.getInstance();
    await p.setStringList('accounts', accounts.map((a) => a.key).toList());
    final current = active;
    if (current != null) {
      await p.setString('active', current.key);
    } else {
      await p.remove('active');
    }
  }

  Future<void> addAccount() async {
    if (!restored || loading) return;
    final u = ctl.text.trim();
    if (!RegExp(r'^[A-Za-z0-9_.-]{1,30}$').hasMatch(u)) {
      setState(() => error = 'Enter a valid username.');
      return;
    }
    final acc = Account(site, u);
    setState(() {
      accounts.removeWhere((a) => a.key.toLowerCase() == acc.key.toLowerCase());
      accounts.insert(0, acc);
      active = acc;
      showSaved = false;
      ctl.clear();
    });
    await _persist();
    if (mounted) await load(acc);
  }

  void removeAccount(Account a) {
    setState(() {
      accounts.remove(a);
      if (active?.key == a.key) {
        active = null;
        games = [];
      }
    });
    _persist();
  }

  Future<bool> load(Account acc) async {
    if (!mounted) return false;
    setState(() {
      loading = true;
      error = null;
      active = acc;
    });
    try {
      final list = <GameInfo>[];
      final u = acc.user;
      if (acc.site == 'chess.com') {
        final a = await http
            .get(Uri.parse(
                'https://api.chess.com/pub/player/${u.toLowerCase()}/games/archives'))
            .timeout(const Duration(seconds: 15));
        if (a.statusCode != 200) throw 'Player not found on Chess.com';
        final archives =
            (jsonDecode(a.body)['archives'] as List).cast<String>();
        for (final url in archives.reversed.take(3)) {
          // A month chess.com cannot serve is skipped, not fatal.
          final r = await http
              .get(Uri.parse(url))
              .timeout(const Duration(seconds: 15));
          final monthGames =
              r.statusCode == 200 ? jsonDecode(r.body)['games'] : null;
          if (monthGames is! List) continue;
          for (final g in monthGames.reversed) {
            final pgn = g['pgn'] as String? ?? '';
            if (pgn.isEmpty || g['rules'] != 'chess') continue;
            list.add(GameInfo(g['white']['username'], g['black']['username'],
                pgnTag(pgn, 'Result'), pgn, 'chess.com', pgnTag(pgn, 'Date'),
                whiteElo: '${g['white']['rating']}',
                blackElo: '${g['black']['rating']}',
                termination: pgnTag(pgn, 'Termination'),
                timeClass: g['time_class']?.toString()));
          }
          if (list.length >= 20) break;
        }
      } else {
        final body = await lichessGamesNdjson(u);
        for (final line in const LineSplitter().convert(body)) {
          if (line.trim().isEmpty) continue;
          final g = jsonDecode(line);
          if (g['variant'] != 'standard') continue;
          final pgn = g['pgn'] as String;
          list.add(GameInfo(pgnTag(pgn, 'White'), pgnTag(pgn, 'Black'),
              pgnTag(pgn, 'Result'), pgn, 'lichess', pgnTag(pgn, 'Date'),
              whiteElo: pgnTag(pgn, 'WhiteElo'),
              blackElo: pgnTag(pgn, 'BlackElo'),
              termination: g['status']?.toString(),
              timeClass: g['speed']?.toString()));
        }
      }
      if (!mounted || active?.key != acc.key) return false;
      setState(() {
        games = list.take(20).toList();
        if (list.isEmpty) error = 'No games found for ${acc.user}.';
      });
      _persist();
      return true;
    } catch (e) {
      if (mounted && active?.key == acc.key)
        setState(() => error = e.toString());
      return false;
    } finally {
      if (mounted && active?.key == acc.key) setState(() => loading = false);
    }
  }

  Future<void> importPgn() async {
    final pgnCtl = TextEditingController();
    String? problem;
    final game = await showDialog<GameInfo>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: kPanel,
          title: const Text('Import PGN'),
          content: SizedBox(
            width: 560,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: pgnCtl,
                autofocus: true,
                maxLines: 12,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                decoration: InputDecoration(
                  hintText: '[Event "..."]\n1. e4 e5 2. Nf3 Nc6 ...',
                  filled: true,
                  fillColor: kBg,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none),
                ),
              ),
              if (problem != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(problem!,
                        style: const TextStyle(color: Colors.redAccent))),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final d = await Clipboard.getData('text/plain');
                if (d?.text != null) pgnCtl.text = d!.text!;
              },
              child: const Text('Paste'),
            ),
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () {
                final pgn = pgnCtl.text.trim();
                if (parsePgn(pgn).isEmpty) {
                  setD(() => problem = 'No legal moves found in that PGN.');
                  return;
                }
                String tag(String t, String d) =>
                    pgnTag(pgn, t).isEmpty ? d : pgnTag(pgn, t);
                String? opt(String t) =>
                    pgnTag(pgn, t).isEmpty ? null : pgnTag(pgn, t);
                final bodyResult = RegExp(r'(?:^|\s)(1-0|0-1|1/2-1/2)(?:\s|$)')
                    .firstMatch(pgn)
                    ?.group(1);
                final res = pgnTag(pgn, 'Result').isNotEmpty
                    ? pgnTag(pgn, 'Result')
                    : (bodyResult ?? '*');
                Navigator.pop(
                    ctx,
                    GameInfo(tag('White', 'White'), tag('Black', 'Black'), res,
                        pgn, 'PGN', tag('Date', ''),
                        whiteElo: opt('WhiteElo'),
                        blackElo: opt('BlackElo'),
                        termination: opt('Termination')));
              },
              child: const Text('Analyze'),
            ),
          ],
        ),
      ),
    );
    if (game != null && mounted) {
      await GameLibrary.save(SavedGame(
          newGameId(), 'pgn', game, DateTime.now().millisecondsSinceEpoch));
      if (!mounted) return;
      setState(() => showSaved = true);
      final me = active?.user.toLowerCase();
      Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => AnalysisPage(
                  game: game,
                  flipped: me != null && game.black.toLowerCase() == me)));
    }
  }

  Widget _accountChip(Account a) {
    final sel = active?.key == a.key;
    return Padding(
      padding: const EdgeInsets.only(right: 8, bottom: 8),
      child: InputChip(
        selected: sel,
        showCheckmark: false,
        selectedColor: kGreen.withValues(alpha: 0.25),
        backgroundColor: kPanel2,
        side: BorderSide(color: sel ? kGreen : Colors.white12),
        avatar: SiteLogo(a.site, size: 18),
        label:
            Text(a.user, style: const TextStyle(fontWeight: FontWeight.w700)),
        onPressed: loading || !restored
            ? null
            : () {
                setState(() => showSaved = false);
                load(a);
              },
        onDeleted: () => removeAccount(a),
        deleteIconColor: Colors.white38,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > 700;
    final me = active?.user.toLowerCase() ?? '';
    final addRow = [
      SegmentedButton<String>(
        style: SegmentedButton.styleFrom(
          backgroundColor: kPanel2,
          foregroundColor: Colors.white70,
          selectedBackgroundColor: kGreen.withValues(alpha: 0.35),
          selectedForegroundColor: Colors.white,
        ),
        segments: const [
          ButtonSegment(
              value: 'chess.com',
              icon: SiteLogo('chess.com', size: 20),
              label: Text('Chess.com')),
          ButtonSegment(
              value: 'lichess',
              icon: SiteLogo('lichess', size: 20),
              label: Text('Lichess')),
        ],
        selected: {site},
        onSelectionChanged: (s) => setState(() => site = s.first),
      ),
      const SizedBox(width: 10, height: 10),
      Expanded(
        flex: wide ? 1 : 0,
        child: TextField(
          controller: ctl,
          enabled: restored && !loading,
          onSubmitted: (_) => addAccount(),
          decoration: InputDecoration(
            hintText: 'Username',
            isDense: true,
            filled: true,
            fillColor: kBg,
            prefixIcon: const Icon(Icons.person_outline),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none),
          ),
        ),
      ),
      const SizedBox(width: 10, height: 10),
      FilledButton.icon(
        onPressed: loading || !restored ? null : addAccount,
        icon: const Icon(Icons.add),
        label: const Text('Add account'),
      ),
    ];
    return Padding(
      padding: EdgeInsets.all(wide ? 24 : 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Image.asset('assets/brands/chesslens.png', width: 40, height: 40),
          const SizedBox(width: 10),
          const Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Game Review',
                  style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5)),
              SizedBox(height: 2),
              Text('Your newest games, graded move by move.',
                  style: TextStyle(color: Colors.white60)),
            ]),
          ),
          OutlinedButton.icon(
            onPressed: importPgn,
            icon: const Icon(Icons.content_paste),
            label: const Text('Import PGN'),
          ),
        ]),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: kPanel,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white10)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (accounts.isNotEmpty) ...[
              const Text('MY ACCOUNTS',
                  style: TextStyle(
                      color: Colors.white54,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2)),
              const SizedBox(height: 8),
              Wrap(children: accounts.map(_accountChip).toList()),
              const Divider(color: Colors.white10, height: 18),
            ],
            wide
                ? Row(children: addRow)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: addRow),
          ]),
        ),
        const SizedBox(height: 18),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
                value: true,
                icon: Icon(Icons.folder),
                label: Text('Saved games')),
            ButtonSegment(
                value: false,
                icon: Icon(Icons.public),
                label: Text('Account games')),
          ],
          selected: {showSaved},
          onSelectionChanged: (v) => setState(() => showSaved = v.first),
        ),
        const SizedBox(height: 10),
        if (active != null && !showSaved)
          Row(children: [
            Expanded(
              child: Text('Recent games · ${active!.user}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
            ),
            if (loading)
              const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2)),
            IconButton(
              tooltip: 'Check for new games',
              onPressed: loading ? null : () => load(active!),
              icon: const Icon(Icons.refresh),
            ),
          ]),
        if (error != null)
          Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 6),
              child: Text(error!,
                  style: const TextStyle(color: Colors.redAccent))),
        Expanded(
          child: showSaved
              ? (savedGames.isEmpty
                  ? const Center(
                      child: Text('No saved games yet',
                          style: TextStyle(color: Colors.white54)))
                  : ListView.builder(
                      itemCount: savedGames.length,
                      itemBuilder: (context, i) => _savedCard(savedGames[i])))
              : active == null && accounts.isEmpty
                  ? const Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.person_add_alt_1,
                            size: 54, color: Colors.white24),
                        SizedBox(height: 10),
                        Text(
                            'Add your Chess.com or Lichess account once —\nyour newest games load every time you open the app.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white54)),
                      ]),
                    )
                  : ListView.builder(
                      itemCount: games.length,
                      itemBuilder: (context, i) => _gameCard(games[i], me, i),
                    ),
        ),
      ]),
    );
  }

  Widget _savedCard(SavedGame saved) {
    final g = saved.game;
    final unfinished = saved.kind == 'bot' && g.result == '*';
    void review() => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => AnalysisPage(game: g, flipped: g.black == 'You')));
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: kPanel,
        borderRadius: BorderRadius.circular(8),
        child: ListTile(
          leading: Icon(
              saved.kind == 'bot' ? Icons.smart_toy : Icons.description,
              color: kGreen),
          title: Text('${g.white} vs ${g.black}',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text(
              '${saved.kind == 'bot' ? 'Bot game' : 'Imported PGN'} · ${g.result}'),
          onTap: review,
          trailing: Wrap(spacing: 4, children: [
            if (unfinished)
              TextButton(
                  onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => Scaffold(
                              appBar:
                                  AppBar(title: const Text('Continue game')),
                              body: PlayPage(saved: saved)))),
                  child: const Text('Resume')),
            FilledButton(onPressed: review, child: const Text('Analyze')),
          ]),
        ),
      ),
    );
  }

  Widget _gameCard(GameInfo g, String me, int i) {
    final meWhite = g.white.toLowerCase() == me;
    final meBlack = g.black.toLowerCase() == me;
    final draw = g.result == '1/2-1/2';
    final won =
        (g.result == '1-0' && meWhite) || (g.result == '0-1' && meBlack);
    final col = draw
        ? const Color(0xFF8B8987)
        : (won ? kGreen : const Color(0xFFFA412D));
    final opp = meWhite ? g.black : g.white;
    final oppElo = meWhite ? g.blackElo : g.whiteElo;
    void open() => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => AnalysisPage(game: g, flipped: meBlack)));
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 250 + i * 35),
      builder: (context, v, child) => Opacity(
          opacity: v,
          child: Transform.translate(
              offset: Offset(0, 16 * (1 - v)), child: child)),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: kPanel,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open,
            hoverColor: Colors.white.withValues(alpha: 0.04),
            child: IntrinsicHeight(
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(width: 5, color: col),
                    const SizedBox(width: 14),
                    Center(
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                            color: col.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(10)),
                        alignment: Alignment.center,
                        child: Text(draw ? '½' : (won ? 'W' : 'L'),
                            style: TextStyle(
                                color: col,
                                fontWeight: FontWeight.w900,
                                fontSize: 16)),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(children: [
                                Container(
                                  width: 11,
                                  height: 11,
                                  decoration: BoxDecoration(
                                      color:
                                          meBlack ? Colors.black : Colors.white,
                                      border: Border.all(color: Colors.white38),
                                      borderRadius: BorderRadius.circular(3)),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                      'vs $opp${oppElo == null || oppElo.isEmpty ? '' : ' ($oppElo)'}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 15)),
                                ),
                              ]),
                              const SizedBox(height: 3),
                              Text(
                                  [g.timeClass, g.date, g.result, g.termination]
                                      .where((x) => x != null && x.isNotEmpty)
                                      .join('  ·  '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: Colors.white54, fontSize: 12)),
                            ]),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (g.site == 'chess.com' || g.site == 'lichess')
                          Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: SiteLogo(g.site, size: 24),
                          ),
                        FilledButton(
                            onPressed: open, child: const Text('Analyze')),
                      ]),
                    ),
                  ]),
            ),
          ),
        ),
      ),
    );
  }
}
