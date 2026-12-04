import 'dart:async';
import 'dart:js_interop';
import 'uci.dart';

@JS('Worker')
extension type _Worker._(JSObject _) implements JSObject {
  external _Worker(String url);
  external void postMessage(JSAny message);
  external set onmessage(JSFunction f);
  external set onerror(JSFunction f);
}

extension type _Msg._(JSObject _) implements JSObject {
  external JSAny? get data;
}

class _WorkerChannel implements UciChannel {
  _WorkerChannel() {
    _w.onmessage = ((_Msg e) {
      final d = e.data;
      if (d != null && d.isA<JSString>()) _out.add((d as JSString).toDart);
    }).toJS;
    _w.onerror = ((JSAny _) {
      failed = true;
      if (_out.hasListener) _out.addError(StateError('Engine worker failed'));
    }).toJS;
    send('uci');
    send('setoption name Hash value 32');
    send('isready');
  }
  final _w = _Worker('engine/stockfish-19-lite-single.js');
  final _out = StreamController<String>.broadcast();
  bool failed = false;
  @override
  void send(String cmd) {
    if (failed) throw StateError('Engine worker failed');
    _w.postMessage(cmd.toJS);
  }
  @override
  Stream<String> get lines => _out.stream;
}

UciPool? _pool;
bool _broken = false;

/// Stockfish compiled to WebAssembly, two single-threaded workers.
UciPool? localEngine() {
  if (_broken) return null;
  try {
    return _pool ??= UciPool(List.generate(2, (_) => _WorkerChannel()));
  } catch (_) {
    _broken = true;
    return null;
  }
}

Future<UciPool?> localEngineReady() async => localEngine();
