import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:kurenai/core/app_mode.dart';
import 'package:kurenai/features/onboarding/onboarding_screen.dart';

// First run without a local profile store registered: nothing to ask, so the
// screen hands off by itself after the intro. The full local profile ->
// optional permissions -> initialization flow is covered by the widget tests
// for OnbPermissionsPage / OnboardingInitializeScreen and on-device checks.

void main() {
  setUp(() {
    GetIt.instance.registerSingleton<AppMode>(const AppMode(isTv: false));
  });

  tearDown(() async {
    await GetIt.instance.reset();
  });

  testWidgets('a failed save of the done flag never traps the user', (
    tester,
  ) async {
    // No Hive box is open here, so saving the flag throws.
    var done = false;
    await tester.pumpWidget(
      MaterialApp(home: OnboardingScreen(onDone: () => done = true)),
    );
    expect(done, isFalse);

    await tester.pump(const Duration(milliseconds: 1600));
    await tester.pump();
    expect(done, isTrue);
  });
}
