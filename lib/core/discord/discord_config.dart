/// Discord Rich Presence config.
///
/// Rich Presence remains disabled until Kurenai supplies an application ID at
/// build time. Optional icon URLs must also be Kurenai-owned.
class DiscordConfig {
  DiscordConfig._();

  /// Kurenai-owned Discord Application ID. Empty until Kurenai registers one.
  static const String applicationId = String.fromEnvironment(
    'KURENAI_DISCORD_APPLICATION_ID',
    defaultValue: '0',
  );

  /// Rich-Presence art-asset key for a named portal upload (optional). We
  /// prefer [appLogoUrl] via the external-assets API so browsing doesn't
  /// fall back to Discord's question-mark placeholder when `logo` isn't
  /// uploaded in the Developer Portal.
  static const String appLogoAsset = 'logo';

  /// Optional Kurenai-hosted square icon; blank until one is configured.
  static const String appLogoUrl = String.fromEnvironment(
    'KURENAI_DISCORD_APP_LOGO_URL',
    defaultValue: '',
  );

  static const String appName = 'Kurenai';

  /// Discord API base (v10).
  static const String api = 'https://discord.com/api/v10';

  static const String gatewayUrl =
      'wss://gateway.discord.gg/?v=10&encoding=json';

  /// True once a real Application ID has been set.
  static bool get configured =>
      applicationId.length >= 17 && applicationId != '0';
}
