import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

/// Android/desktop: use WebSocket on the WS port (8083) and plain TCP on 1883.
MqttClient buildMqttClient({
  required String host,
  required int port,
  required String clientId,
}) {
  final isWss = port == 443 || port == 8084 || host.startsWith('wss://');
  final isWs = isWss || port == 8083 || host.startsWith('ws://');

  if (isWss) {
    final cleanHost = host.replaceFirst(RegExp(r'^wss?://'), '').split('/').first;
    final wssUri = 'wss://$cleanHost:$port/mqtt';
    final client = MqttServerClient.withPort(wssUri, clientId, port, maxConnectionAttempts: 2);
    client.useWebSocket = true;
    client.useAlternateWebSocketImplementation = true;
    client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
    return client;
  }

  final client = MqttServerClient.withPort(host, clientId, port, maxConnectionAttempts: 2);
  if (isWs) {
    client.useWebSocket = true;
    client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
  }
  return client;
}
