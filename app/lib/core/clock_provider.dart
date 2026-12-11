import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The current time, for the screens that change when a moment passes (a poll
/// that closes). A function and not a value: each call reads the time again.
///
/// `DateTime.now` without parentheses is a tear-off: the function itself, not
/// its result. Tests replace it with one that returns a time they control, so
/// they can move "now" past a deadline without waiting.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
