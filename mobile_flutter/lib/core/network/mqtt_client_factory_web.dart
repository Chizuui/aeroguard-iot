import 'package:mqtt_client/mqtt_browser_client.dart';
import 'package:mqtt_client/mqtt_client.dart';

/// Web: browsers can only speak MQTT over WebSocket, so the port must be the
/// broker's WS listener (8083 in this project).
MqttClient buildMqttClient({
  required String host,
  required int port,
  required String clientId,
}) {
  final secure = port == 443 || port == 8084;
  final scheme = secure ? 'wss' : 'ws';
  final url = '$scheme://$host:$port/mqtt';
  return MqttBrowserClient(url, clientId, maxConnectionAttempts: 1);
}
