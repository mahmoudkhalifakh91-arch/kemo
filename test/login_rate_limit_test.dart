import 'package:flutter_test/flutter_test.dart';
import 'package:khalifa_pos/auth.dart';

void main() {
  test('HTTP 429 is treated as a temporary Firebase rate limit', () {
    expect(isFirebaseRateLimit(429, 'HTTP_429'), isTrue);
    expect(isFirebaseRateLimit(400, 'TOO_MANY_ATTEMPTS_TRY_LATER'), isTrue);
    expect(isFirebaseRateLimit(429, 'RESOURCE_EXHAUSTED'), isTrue);
    expect(isFirebaseRateLimit(400, 'INVALID_PASSWORD'), isFalse);
  });
}
