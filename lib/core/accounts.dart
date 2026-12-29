import 'package:flutter/foundation.dart';

import 'bot_api.dart';

/// One account that is logged in on this phone. [id] = the WhatsApp number, or the Telegram login.
class Acc {
  final String id, token, name;
  const Acc(this.id, this.token, [this.name = '']);
}

/// Up to [max] WhatsApp and [max] Telegram accounts; one of each is the one the app shows.
class Accounts {
  static const max = 3;

  /// Goes up each time another account is put on the screen.
  static final switched = ValueNotifier<int>(0);
}
