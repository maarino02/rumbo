import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens a link outside the app: in the app that handles it (Maps, Calendar)
/// or in the browser. A provider, like `clockProvider`, so that widget tests
/// can replace it with one that only records the link.
final linkLauncherProvider = Provider<Future<bool> Function(Uri)>(
  (ref) =>
      (url) => launchUrl(url, mode: LaunchMode.externalApplication),
);
