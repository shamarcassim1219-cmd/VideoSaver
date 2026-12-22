/// Server addresses in one place. Change here, rebuild, done.
class Config {
  /// License server (the vidro-license Worker today). Later it moves to the VPS.
  static const licenseServer = 'https://vidro-license.shamarcassim05.workers.dev';

  /// Bot server. Will point at the VPS once its address is known.
  static const botServer = 'https://bot.zanebot.online';

  // No shared API secret is embedded in the APK. Distributed app secrets can be extracted;
  // sensitive API routes are protected by per-user session tokens and admin routes by ADMIN_KEY.

  /// Public half of the license signing key (ECDSA P-256). Answers that do not verify are ignored.
  static const licensePublicKey =
      'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEzdnCBgI0c933KnTdVgNkyk/0WgDjQrFl+bfjYgW4puKeT5nUS2HbPFGONPp3oeeNDxuABgIXiJSSfi8W8YkoEg==';

  /// WhatsApp number for support and buying keys.
  static const supportWhatsApp = '94703327225';

  static const appName = 'Zanebot';

  /// The web client id of Google sign-in (public, not a secret).
  static const googleClientId = '961476612985-o54uvugbjr0br0r349qujg0pgposv0qe.apps.googleusercontent.com';

  /// Where new versions of the iPhone app are.
  static const iosReleases = 'https://github.com/shamarcassim1219-cmd/zanbotipa/releases/latest';
  static const madeBy = 'Local Team';

  /// Name of the WhatsApp bot, shown in the app (the bot server has its own BOT_NAME setting).
  static const botName = 'ZANEBOT';

  /// Set automatically at build time (see .github/workflows/build.yml) from version: in pubspec.yaml,
  /// so this number can never again drift out of step with the APK that was actually built.
  static const appVersion = '4.0.114';
}
