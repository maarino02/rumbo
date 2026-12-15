/// How long an event lasts unless the organizer says otherwise.
const defaultEventLength = Duration(hours: 2);

/// How long an event without an end time lasts for the app: when it counts as
/// past and when its location window closes. The database accepts no other
/// length for it (`events_open_ended_length`).
const openEndedLength = Duration(hours: 8);
