import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'uci.dart';

class _ProcessChannel implements UciChannel {
  _ProcessChannel(this._p) {
    _p.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(_out.add, onError: (Object error) {
      if (_out.hasListener) _out.addError(error);
    });
    send('uci');
    send('setoption name Threads value ${Platform.numberOfProcessors.clamp(1, 2)}');
    send('setoption name Hash value 32');
    send('isready');
  }
  final Process _p;
  final _out = StreamController<String>.broadcast();
  @override
  void send(String cmd) => _p.stdin.writeln(cmd);
  @override
  Stream<String> get lines => _out.stream;
}

/// Android ships Stockfish as `libstockfish.so` in the app's native library
/// folder (the only place Android lets apps run binaries from). That folder is
/// the one holding libflutter.so, found through this process's memory map.
String? _binary() {
  if (!Platform.isAndroid) return null;
  try {
    final maps = File('/proc/self/maps').readAsLinesSync();
    final lib = maps.map((l) => l.split(' ').last).firstWhere((p) => p.endsWith('/libflutter.so'), orElse: () => '');
    if (lib.isEmpty) return null;
    final bin = '${File(lib).parent.path}/libstockfish.so';
    return File(bin).existsSync() ? bin : null;
  } catch (_) {
    return null;
  }
}

UciPool? _pool;
Future<UciPool?>? _starting;

Future<UciPool?> _start() async {
  final bin = _binary();
  if (bin == null) return null;
  try {
    return _pool = UciPool([_ProcessChannel(await Process.start(bin, []))]);
  } catch (_) {
    return null;
  }
}

/// Synchronous accessor used by core.dart; the first call starts the engine.
UciPool? localEngine() {
  _starting ??= _start();
  return _pool;
}

Future<UciPool?> localEngineReady() => _starting ??= _start();
