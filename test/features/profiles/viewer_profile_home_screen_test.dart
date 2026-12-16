import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:hive/hive.dart';
import 'package:kurenai/core/app_mode.dart';
import 'package:kurenai/core/profiles/viewer_profile.dart';
import 'package:kurenai/core/supabase/auth_user.dart';
import 'package:kurenai/core/theme/app_colors.dart';
import 'package:kurenai/features/auth/auth_cubit.dart';
import 'package:kurenai/features/profiles/viewer_profile_home_screen.dart';

void main() {
  late Directory directory;
  late _TestViewerProfileStore profiles;
  late _TestAuthCubit auth;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('profile_home');
    Hive.init(directory.path);
    await ViewerProfileStore.init();
    profiles = _TestViewerProfileStore();
    await profiles.loadForUser();
    auth = _TestAuthCubit();
    await GetIt.instance.reset();
    GetIt.instance
      ..registerSingleton<AppMode>(const AppMode(isTv: false))
      ..registerSingleton<ViewerProfileStore>(profiles)
      ..registerSingleton<AuthCubit>(auth);
  });

  tearDown(() async {
    await auth.close();
    await GetIt.instance.reset();
    await Hive.deleteFromDisk();
    if (await directory.exists()) await directory.delete(recursive: true);
  });

  testWidgets('shows the active profile and actions', (tester) async {
    await tester.pumpWidget(_app(auth));

    final bioPlaceholder = tester.widget<Text>(find.text('Add a bio'));
    expect(bioPlaceholder.style?.fontSize, 14);
    expect(bioPlaceholder.style?.color, AppColors.textTertiary);
    expect(find.text('Home'), findsWidgets);
    expect(find.text('About'), findsNothing);
    expect(find.text('Activity'), findsNothing);
    expect(find.text('Comments'), findsNothing);
    expect(find.text('Leaderboard'), findsNothing);
    expect(find.text('Profiles'), findsNothing);
    expect(find.text('More profile features'), findsNothing);
    expect(find.text('BLEACH'), findsNothing);
    expect(
      find.byKey(const ValueKey('zoro-coming-soon-section')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('zoro-coming-soon-gif')), findsNothing);
    expect(find.text('Remote'), findsNothing);
    expect(find.text('Watched movies'), findsOneWidget);
    expect(find.text('Default extensions'), findsOneWidget);
    expect(find.text('Installed extensions'), findsOneWidget);
    expect(find.text('Extension health'), findsOneWidget);
    expect(find.byTooltip('Edit profile'), findsOneWidget);
    expect(find.byTooltip('Settings'), findsOneWidget);
  });

  testWidgets('profile avatar and name are centered', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(_app(auth));

    final avatar = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == 'Home avatar',
    );
    expect(tester.getCenter(avatar).dx, closeTo(195, 2));
    final profileName = tester.widget<Text>(find.text('Home').last);
    expect(profileName.style?.fontSize, 22);
    expect(tester.getTopLeft(find.text('Home').last).dy, lessThan(400));
  });

  testWidgets('settings is one direct icon, not a menu', (tester) async {
    await tester.pumpWidget(_app(auth));
    expect(find.byTooltip('Profile menu'), findsNothing);
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    expect(find.text('Pair a TV'), findsNothing);
  });

  testWidgets('fits a narrow phone without overflow', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_app(auth));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the active viewer bio without a duplicate profiles row', (
    tester,
  ) async {
    final guest = await tester.runAsync(() => profiles.create('Guest'));
    await profiles.switchTo(guest!.id);
    await tester.runAsync(
      () => profiles.update(guest.id, bio: 'Reading tonight'),
    );
    await tester.pumpWidget(_app(auth));
    expect(find.text('Reading tonight'), findsOneWidget);
    final bio = tester.widget<Text>(find.text('Reading tonight'));
    expect(bio.style?.fontSize, 14);
    expect(bio.style?.color, AppColors.textSecondary);
    expect(find.text('Profiles'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('profile selector opens the existing profile chooser', (
    tester,
  ) async {
    await tester.pumpWidget(_app(auth));
    await tester.tap(find.byKey(const ValueKey('profile-home-switch')));
    await tester.pumpAndSettle();

    expect(find.text("Who's watching?"), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('profile layout', () {
    Future<void> pumpAt(
      WidgetTester tester,
      Size size, {
      double textScale = 1,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData.fromView(
            tester.view,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: _app(auth),
        ),
      );
    }

    testWidgets('shows the four progress counters', (tester) async {
      await pumpAt(tester, const Size(390, 844));
      expect(find.text('Watched movies'), findsOneWidget);
      expect(find.text('Default extensions'), findsOneWidget);
      expect(find.text('Installed extensions'), findsOneWidget);
      expect(find.text('Extension health'), findsOneWidget);
    });

    testWidgets('no overflow at 320x640 with text scale 2.0', (tester) async {
      await pumpAt(tester, const Size(320, 640), textScale: 2);
      await tester.ensureVisible(find.text('Extension health'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('no overflow at 1280x720', (tester) async {
      await pumpAt(tester, const Size(1280, 720));
      await tester.ensureVisible(find.text('Extension health'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets(
    'signed-out profile shows the local profile with edit, no sign-in',
    (tester) async {
      await tester.pumpWidget(_app(auth));
      expect(find.text('Home'), findsWidgets);

      auth.signOut();
      await tester.pumpAndSettle();

      expect(find.text('Sign in'), findsNothing);
      expect(find.text('Home'), findsWidgets);
      expect(find.byTooltip('Edit profile'), findsOneWidget);

      await tester.tap(find.byTooltip('Edit profile'));
      await tester.pumpAndSettle();
      expect(find.text('Edit profile'), findsOneWidget);
    },
  );
}

Widget _app(_TestAuthCubit auth) => BlocProvider<AuthCubit>.value(
  value: auth,
  child: const MaterialApp(home: ViewerProfileHomeScreen()),
);

class _TestViewerProfileStore extends ViewerProfileStore {
  @override
  Future<void> switchTo(String profileId) async {
    active.value = profiles.firstWhere((profile) => profile.id == profileId);
    revision.value++;
  }
}

class _TestAuthCubit extends Cubit<AuthState> implements AuthCubit {
  _TestAuthCubit()
    : super(
        const AuthState(
          status: AuthStatus.authenticated,
          user: AuthUser(
            id: 'user-1',
            name: 'Test user',
            email: 'test@example.com',
          ),
        ),
      );

  void signOut() => emit(const AuthState(status: AuthStatus.unauthenticated));

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
