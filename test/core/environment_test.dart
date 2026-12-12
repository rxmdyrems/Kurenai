import 'package:flutter_test/flutter_test.dart';
import 'package:watch_app/core/discord/discord_config.dart';
import 'package:watch_app/core/environment.dart';

void main() {
  test('cloud services are disabled by default for local-first builds', () {
    expect(Environment.supabaseUrl, isEmpty);
    expect(Environment.supabaseAnonKey, isEmpty);
    expect(Environment.vpsSyncUrl, isEmpty);
    expect(Environment.supabaseConfigured, isFalse);
    expect(Environment.cloudServicesConfigured, isFalse);
  });

  test('Discord Rich Presence is disabled without Kurenai configuration', () {
    expect(DiscordConfig.configured, isFalse);
    expect(DiscordConfig.appLogoUrl, isEmpty);
  });
}
