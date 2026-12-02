import 'package:rumbo/features/events/domain/event.dart';

/// The link that invites to an event: the web page `/invite/` of the app,
/// with the code as a query parameter.
///
/// The trailing slash matters: on GitHub Pages `invite/` is a real folder
/// with its own page, and `/invite` would answer with a redirect first.
String inviteLink(String webUrl, String code) =>
    Uri.parse('$webUrl/invite/')
        .replace(queryParameters: {'code': code})
        .toString();

/// The text copied to share an invitation: the title tells what it is about,
/// since the preview of the link is the same for every event.
String inviteMessage(String webUrl, Event event) =>
    'Te invito a «${event.title}» en Rumbo: '
    '${inviteLink(webUrl, event.inviteCode)}';
