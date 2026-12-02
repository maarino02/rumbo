import 'package:flutter/foundation.dart';
import 'package:rumbo/app/routes.dart';

/// Whether to offer "Abrir en la app": only in the browser of a phone, the
/// only place where the app may be installed next to the web page. In the
/// app itself, or on a computer, there is nothing to open.
bool canOpenInApp({required bool isWeb, required TargetPlatform platform}) =>
    isWeb &&
    (platform == TargetPlatform.android || platform == TargetPlatform.iOS);

/// The link that opens the invitation in the app: the custom scheme
/// registered in `AndroidManifest.xml` and `Info.plist`. The host `app` is
/// only there so that the path is not empty.
Uri appInviteUri(String code) =>
    Uri.parse('rumbo://app${AppRoutes.inviteWithCode(code)}');
