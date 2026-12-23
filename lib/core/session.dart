import '../screens/blocked_screen.dart';
import 'account_api.dart';
import 'nav.dart';

/// Shown on the log in page after this phone was logged out by another device.
String loginNote = '';
bool _leaving = false;

/// Every answer of our server passes here first. It can say two things that are about the whole app, not one page:
/// "stopped in Shamar", and "another device is logged in with this account now".
void serverSaid(Map<String, dynamic> j) {
  if (j['error'] == 'paused') {
    if (!appBlocked) blockApp(BlockKind.stopped, message: (j['message'] ?? '').toString());
    return;
  }
  if (j['out'] == true && AccountApi.I.loggedIn && !_leaving) {
    _leaving = true;
    AccountApi.I.logout().whenComplete(() {
      _leaving = false;
      loginNote = (j['message'] ?? '').toString();
      restartApp();
    });
  }
}
