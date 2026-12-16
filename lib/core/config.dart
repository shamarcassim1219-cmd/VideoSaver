/// Server addresses in one place. Change here, rebuild, done.
class Config {
  /// License server (the vidro-license Worker today). Later it moves to the VPS.
  static const licenseServer = 'https://vidro-license.shamarcassim05.workers.dev';

  /// Bot server. Will point at the VPS once its address is known.
  static const botServer = 'https://bot.handloom.online';

  /// Must match APP_KEY on the bot server (sent as the x-app-key header).
  /// Kept as XOR-obfuscated bytes rather than a plain string literal, so a quick `strings` scan of the
  /// compiled app (or the AOT snapshot) does not turn it up directly. This does not stop someone who
  /// actually decompiles/runs the app - only the trivial "grep the binary" extraction.
  static const _keyBytes = [
    0x0e, 0x54, 0xf8, 0x79, 0x0c, 0x36, 0x55, 0xe2, 0x7f, 0x0c, 0x37, 0x5d, 0xe3, 0x43, 0x3e, 0x0e,
    0x79, 0xd0, 0x5a, 0x2d, 0x68, 0x0c, 0xa1, 0x2f, 0x42, 0x6b, 0x0e, 0xbe, 0x2f,
  ];
  static const _keyPad = [0x5a, 0x3c, 0x91, 0x17, 0x6d];
  static String get botAppKey => String.fromCharCodes(
        List.generate(_keyBytes.length, (i) => _keyBytes[i] ^ _keyPad[i % _keyPad.length]),
      );

  /// Public half of the license signing key (ECDSA P-256). Answers that do not verify are ignored.
  static const licensePublicKey =
      'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEzdnCBgI0c933KnTdVgNkyk/0WgDjQrFl+bfjYgW4puKeT5nUS2HbPFGONPp3oeeNDxuABgIXiJSSfi8W8YkoEg==';

  /// WhatsApp number for support and buying keys.
  static const supportWhatsApp = '94703327225';

  static const appName = 'Zanebot';
  static const madeBy = 'ZEN TEAM';

  /// Name of the WhatsApp bot, shown in the app (the bot server has its own BOT_NAME setting).
  static const botName = 'ZANEBOT';

  /// Set automatically at build time (see .github/workflows/build.yml) from version: in pubspec.yaml,
  /// so this number can never again drift out of step with the APK that was actually built.
  static const appVersion = '4.0.88';
}
