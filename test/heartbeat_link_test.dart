import 'package:flutter_test/flutter_test.dart';
import 'package:miyori/core/destination.dart';

void main() {
  test('the widget heart link opens Love Ping and sends a heartbeat', () {
    final link = AppDestination.parse(heartbeatLink)!;
    expect(link.kind, Destination.ping);
    expect(link.heartbeat, isTrue);
    expect(link.target, isNull);
    expect(link.link, heartbeatLink);
  });

  test('a plain Love Ping link does not send anything', () {
    final link = AppDestination.parse('miyori://ping')!;
    expect(link.kind, Destination.ping);
    expect(link.heartbeat, isFalse);
  });
}
