import 'uci.dart';

/// No on-device engine on this platform.
UciPool? localEngine() => null;

Future<UciPool?> localEngineReady() async => null;
