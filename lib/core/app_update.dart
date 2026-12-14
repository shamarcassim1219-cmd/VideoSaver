import 'config.dart';
import 'lang.dart';
import 'strings2.dart';
import 'updater.dart';

/// Zanebot's updater: newest Zanebot from the license Worker, texts in the app language.
final appUpdater = Updater(
  worker: Config.licenseServer,
  app: 'msbot',
  appName: Config.appName,
  text: (key, fallback, [args = const {}]) => moreStrings.containsKey(key) ? tr(key, args) : fallback,
);
