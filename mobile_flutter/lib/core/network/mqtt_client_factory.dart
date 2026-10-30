// Default (web) implementation. The IO build swaps in a TCP-capable client.
export 'mqtt_client_factory_web.dart' if (dart.library.io) 'mqtt_client_factory_io.dart';
