/// The longest message the database accepts, in characters.
const maxMessageLength = 1000;

/// How many characters of [text] count for [maxMessageLength], without the
/// spaces around it.
///
/// `runes` are the Unicode code points, what PostgreSQL counts.
/// `String.length` counts UTF-16 units, as in JavaScript: 2 for most emojis.
int messageLength(String text) => text.trim().runes.length;

/// [text] as it is sent, without the spaces around it, or `null` if it is
/// blank or too long.
String? messageBody(String text) => switch (messageLength(text)) {
  0 || > maxMessageLength => null,
  _ => text.trim(),
};
