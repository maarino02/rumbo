import 'package:flutter/foundation.dart';

/// What the user sees about their trip outside the app, already written.
@immutable
class TripContent {
  const TripContent({
    required this.title,
    required this.text,
    required this.updatedAt,
    required this.link,
  });

  final String title;
  final String text;

  /// When [text] was true: the system shows how long ago that was.
  final DateTime updatedAt;

  /// What opens when the user taps it.
  final Uri link;

  @override
  bool operator ==(Object other) =>
      other is TripContent &&
      other.title == title &&
      other.text == text &&
      other.updatedAt == updatedAt &&
      other.link == link;

  @override
  int get hashCode => Object.hash(title, text, updatedAt, link);

  @override
  String toString() => 'TripContent($title, $text, $updatedAt, $link)';
}
