/// Public compile-time application settings.
class Environment {
  // Cloud auth is disabled unless a Kurenai-owned project is supplied at build time.
  static const String supabaseUrl = String.fromEnvironment(
    'KURENAI_SUPABASE_URL',
    defaultValue: '',
  );
  static const String supabaseAnonKey = String.fromEnvironment(
    'KURENAI_SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  // Keep saved sessions when the auth host changes.
  static const String supabaseSessionStorageKey = 'kurenai-auth-token';

  // Supabase issues auth tokens; all app cloud-data sync uses the VPS.
  static const String vpsSyncUrl = String.fromEnvironment(
    'KURENAI_VPS_SYNC_URL',
    defaultValue: '',
  );

  /// Optional Kurenai-owned Supabase-compatible auth endpoint for VPS routing.
  static const String vpsAuthUrl = String.fromEnvironment(
    'KURENAI_VPS_AUTH_URL',
    defaultValue: '',
  );

  static Uri? get authRoutingManifestUrl {
    final sync = Uri.tryParse(vpsSyncUrl);
    if (sync?.scheme != 'https' ||
        sync?.host.isNotEmpty != true ||
        sync?.userInfo.isNotEmpty == true ||
        sync?.hasQuery == true ||
        sync?.hasFragment == true) {
      return null;
    }
    return sync!.resolve('/auth-routing/v1.json');
  }

  static bool get vpsAuthConfigured {
    final auth = Uri.tryParse(vpsAuthUrl);
    return auth?.scheme == 'https' &&
        auth?.host.isNotEmpty == true &&
        auth?.userInfo.isEmpty == true &&
        auth?.hasQuery == false &&
        auth?.hasFragment == false;
  }

  /// True only when a Kurenai-owned Supabase project is supplied at build time.
  static bool get supabaseConfigured {
    final auth = Uri.tryParse(supabaseUrl);
    return supabaseAnonKey.trim().isNotEmpty &&
        auth?.scheme == 'https' &&
        auth?.host.isNotEmpty == true &&
        auth?.userInfo.isEmpty == true &&
        auth?.hasQuery == false &&
        auth?.hasFragment == false;
  }

  /// Account and cloud-sync stack stays disabled unless both Kurenai-owned
  /// services are configured. Local storage and provider features need neither.
  static bool get cloudServicesConfigured {
    final sync = Uri.tryParse(vpsSyncUrl);
    return supabaseConfigured &&
        sync?.scheme == 'https' &&
        sync?.host.isNotEmpty == true &&
        sync?.userInfo.isEmpty == true &&
        sync?.hasQuery == false &&
        sync?.hasFragment == false;
  }

  /// Firebase analytics, crash reporting and push are opt-in and must use a
  /// Kurenai-owned Firebase project supplied with this build.
  static const bool firebaseEnabled = bool.fromEnvironment(
    'KURENAI_ENABLE_FIREBASE',
    defaultValue: false,
  );

  /// Password-reset landing page.
  /// Password-reset landing. Supabase now drives reset (via the auth `site_url`,
  /// which points at this same page); kept for reference. Not used by the
  /// Supabase AuthCubit, which calls `resetPasswordForEmail`.
  static const String passwordResetUrl = String.fromEnvironment(
    'KURENAI_PASSWORD_RESET_URL',
    defaultValue: '',
  );

  /// Where Supabase sends the user after they tap the reset link. A build-time
  /// page wins when one is configured; otherwise the app's own scheme brings
  /// them straight back into Kurenai, where the new-password screen opens.
  /// The same value must be listed under Authentication → URL Configuration →
  /// Redirect URLs in the Supabase dashboard.
  static String get passwordResetRedirect =>
      passwordResetUrl.trim().isNotEmpty
      ? passwordResetUrl.trim()
      : '$trackerRedirectScheme://reset-password';

  /// Where Google / Spotify OAuth returns after sign-in. Must be listed in
  /// the Supabase redirect allow-list (Authentication → URL Configuration)
  /// alongside `passwordResetRedirect`, and the provider must be enabled in
  /// the dashboard with its client id/secret before [OAuthProvider] sign-in
  /// can succeed — the app only launches the flow.
  static const String oauthRedirect = '$trackerRedirectScheme://auth-callback';

  /// Optional base of Kurenai's website (landing + reset + share pages).
  static const String siteBaseUrl = String.fromEnvironment(
    'KURENAI_SITE_BASE_URL',
    defaultValue: '',
  );

  /// Share links point here. The page opens the app if installed (via the
  /// [openLinkScheme] scheme below), otherwise offers the download. Its domain
  /// uses the same domain as the password-reset page.
  static const String siteOpenUrl = String.fromEnvironment(
    'KURENAI_SITE_OPEN_URL',
    defaultValue: '',
  );

  /// Optional pairing page. Android phone-to-TV pairing is not supported.
  static const String sitePairUrl = String.fromEnvironment(
    'KURENAI_SITE_PAIR_URL',
    defaultValue: '',
  );

  /// The optional "open" page redirects to this Kurenai app's URI scheme.
  static const String openLinkScheme = trackerRedirectScheme;
  static const String openLinkHost = 'open';
  static const String pairLinkHost = 'pair';

  // Provisioned backend ids (see docs / setup).
  static const String databaseId = 'main';
  static const String mylistCollectionId = 'mylist';
  static const String historyCollectionId = 'history';
  static const String watchRoomsCollectionId = 'watch_rooms';
  static const String roomParticipantsCollectionId = 'room_participants';
  static const String roomMessagesCollectionId = 'room_messages';
  static const String avatarsBucketId = 'avatars';
  static const String backupsCollectionId = 'backups';

  // ── Tracker OAuth ──────────────────────────────────────────────────────────
  // All redirects use the Kurenai `kurenai://` scheme; each has its own host with a
  // matching Android intent-filter. Client secrets are embedded where the
  // provider's token exchange requires it (MAL = PKCE, no secret; Simkl needs
  // one) — standard for these APIs and low-risk.
  static const String trackerRedirectScheme = 'kurenai';

  // AniList — implicit grant (token in URL fragment, 1-year, no secret).
  static const String anilistClientId = String.fromEnvironment(
    'KURENAI_ANILIST_CLIENT_ID',
    defaultValue: '',
  );
  static const String anilistRedirectHost = 'anilist-auth';
  static String get anilistRedirectUri =>
      '$trackerRedirectScheme://$anilistRedirectHost';

  // MyAnimeList — OAuth2 PKCE (plain), no client secret.
  static const String malClientId = String.fromEnvironment(
    'KURENAI_MAL_CLIENT_ID',
    defaultValue: '',
  );
  static const String malRedirectHost = 'mal-auth';
  static String get malRedirectUri =>
      '$trackerRedirectScheme://$malRedirectHost';

  // Simkl wants these on EVERY request (url params + a real User-Agent), or
  // the call is invisible in their debug log and they can't help when
  // something breaks. See https://api.simkl.org/conventions/headers.
  static const String simklAppName = 'kurenai';
  static const String simklApiHost = 'api.simkl.com';
  static const String simklDataHost = 'data.simkl.in';

  // Simkl — OAuth2 authorization-code (needs the secret to exchange the code).
  static const String simklClientId = String.fromEnvironment(
    'KURENAI_SIMKL_CLIENT_ID',
    defaultValue: '',
  );
  static const String simklClientSecret = String.fromEnvironment(
    'KURENAI_SIMKL_CLIENT_SECRET',
    defaultValue: '',
  );
  static const String simklRedirectHost = 'simkl-auth';
  static String get simklRedirectUri =>
      '$trackerRedirectScheme://$simklRedirectHost';

  // Back-compat alias (older AniList code referenced this name).
  // ── MangaBaka ────────────────────────────────────────────────────────────
  //
  // Manga/manhwa/manhua only — no anime list, which is why `supportsReading`
  // is the one thing it answers true to.
  //
  // A PUBLIC OAuth client: no secret, PKCE (S256) instead, which is the right
  // shape for an installed app — anything shipped in the APK can be extracted.
  // Endpoints come from https://mangabaka.org/.well-known/openid-configuration
  // (the `.org` host; `api.mangabaka.org/.well-known/*` is 404). MangaBaka's
  // own API docs mention neither OAuth nor tokens, so prefer the discovery
  // document over the docs if they ever disagree.
  static const String mangabakaClientId = String.fromEnvironment(
    'KURENAI_MANGABAKA_CLIENT_ID',
    defaultValue: '',
  );
  static const String mangabakaRedirectHost = 'mangabaka-auth';
  static String get mangabakaRedirectUri =>
      '$trackerRedirectScheme://$mangabakaRedirectHost';
  static const String mangabakaAuthorizeUrl =
      'https://mangabaka.org/auth/oauth2/authorize';
  static const String mangabakaTokenUrl =
      'https://mangabaka.org/auth/oauth2/token';
  static const String mangabakaRevokeUrl =
      'https://mangabaka.org/auth/oauth2/revoke';
  static const String mangabakaApi = 'https://api.mangabaka.org';

  /// `library.write` is an official scope — third-party writes are supported,
  /// not a workaround. `offline_access` is what returns a refresh token.
  /// `openid` is required by `/v1/my/profile`: with the other four granted it
  /// still answered `BAD_REQUEST: Missing required scope`, which is the OIDC
  /// identity scope missing rather than any library permission.
  static const String mangabakaScopes =
      'openid profile library.read library.write offline_access';

  static const String anilistRedirectScheme = trackerRedirectScheme;
}
