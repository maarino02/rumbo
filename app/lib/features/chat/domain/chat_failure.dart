/// Why reading or changing the chat of an event failed.
enum ChatFailure implements Exception {
  /// The user wrote too many messages in the last minute. It works again
  /// after waiting.
  tooMany,

  /// The database does not take messages of the user in this event: they are
  /// no longer a member, or the event was deleted.
  notMember,

  /// The message is blank or too long.
  invalidMessage,

  /// The message to delete is no longer there, or the user cannot see it.
  /// Row-Level Security does not tell these apart, on purpose.
  notFound,

  /// The server could not be reached.
  network,

  /// Any other error.
  unknown,
}
