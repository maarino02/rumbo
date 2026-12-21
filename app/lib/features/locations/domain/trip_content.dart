import 'package:flutter/foundation.dart';

/// What the user sees about their trip outside the app, already written.
@immutable
class TripContent {
  const TripContent({
    required this.title,
    required this.text,
    required this.shortText,
    required this.updatedAt,
    required this.link,
  });

  final String title;
  final String text;

  /// The same in one or two words, for the places where [text] does not fit
  /// (the Dynamic Island of an iPhone). Empty if there is nothing to say yet.
  final String shortText;

  /// When [text] was true: the system shows how long ago that was.
  final DateTime updatedAt;

  /// What opens when the user taps it.
  final Uri link;

  @override
  bool operator ==(Object other) =>
      other is TripContent &&
      other.title == title &&
      other.text == text &&
      other.shortText == shortText &&
      other.updatedAt == updatedAt &&
      other.link == link;

  @override
  int get hashCode => Object.hash(title, text, shortText, updatedAt, link);

  @override
  String toString() => 'TripContent($title, $text, $updatedAt, $link)';
}
