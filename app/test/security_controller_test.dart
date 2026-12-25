import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guardrails/state/auth_controller.dart';
import 'package:guardrails/state/security_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('PIN and live-order confirmation flags behave safely', () async {
    final auth = AuthController();
    await auth.init();
    final sec = SecurityController(auth);
    await sec.init();

    await sec.setPin('1234');
    expect(sec.hasPin, isTrue);
    expect(sec.checkPin('1234'), isTrue);
    expect(sec.checkPin('9999'), isFalse);
    expect(sec.verifyPin('0000'), isFalse);
    expect(sec.verifyPin('1234'), isTrue);

    // Confirmation is opt-in and cleared when app lock is turned off.
    expect(sec.confirmLiveOrders, isFalse);
    await sec.setLockEnabled(true);
    await sec.setConfirmLiveOrders(true);
    expect(sec.confirmLiveOrders, isTrue);

    await sec.disableLock();
    expect(sec.hasPin, isFalse);
    expect(sec.lockEnabled, isFalse);
    expect(sec.confirmLiveOrders, isFalse);

    sec.dispose();
    auth.dispose();
  });
}
