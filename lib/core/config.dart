/// Server addresses in one place. Change here, rebuild, done.
class Config {
  /// License server (the vidro-license Worker today). Later it moves to the VPS.
  static const licenseServer = 'https://vidro-license.shamarcassim05.workers.dev';

  /// Bot server. Will point at the VPS once its address is known.
  static const botServer = 'https://bot.handloom.online';

  /// Must match APP_KEY on the bot server (sent as the x-app-key header).
  static const botAppKey = 'ThinalishamarTSTEAM@2008/12/8';

  /// Public half of the license signing key (ECDSA P-256). Answers that do not verify are ignored.
  static const licensePublicKey =
      'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEzdnCBgI0c933KnTdVgNkyk/0WgDjQrFl+bfjYgW4puKeT5nUS2HbPFGONPp3oeeNDxuABgIXiJSSfi8W8YkoEg==';

  /// WhatsApp number for support and buying keys.
  static const supportWhatsApp = '94703327225';

  static const appName = 'Zanebot';
  static const madeBy = 'ZEN TEAM';

  /// Name of the WhatsApp bot, shown in the app (the bot server has its own BOT_NAME setting).
  static const botName = 'ZANEBOT';

  /// Keep in step with version: in pubspec.yaml.
  static const appVersion = '2.7.2';
}
