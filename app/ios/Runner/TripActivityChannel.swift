import ActivityKit
import Flutter

/// The trip of the user in a Live Activity (ADR-0007). Dart decides what it says and when
/// (`ChannelTripStatus`): this only passes it on to the system.
enum TripActivityChannel {
  static func register(with messenger: FlutterBinaryMessenger) {
    if #available(iOS 16.2, *) {
      // If the app was closed during a trip, its Live Activity is still there.
      TripActivity.endAll()
    }
    let channel = FlutterMethodChannel(
      name: "io.github.maarino02.rumbo/trip", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      // On older versions the position is shared all the same, with nothing to see outside.
      guard #available(iOS 16.2, *) else {
        result(nil)
        return
      }
      do {
        switch call.method {
        case "start":
          try TripActivity.start(TripArguments(call.arguments))
        case "update":
          TripActivity.update(try TripArguments(call.arguments))
        case "end":
          TripActivity.endAll()
        default:
          result(FlutterMethodNotImplemented)
          return
        }
        result(nil)
      } catch {
        result(
          FlutterError(code: "live_activity", message: error.localizedDescription, details: nil))
      }
    }
  }
}

/// What Dart sends with `start` and `update`.
@available(iOS 16.2, *)
private struct TripArguments {
  struct Unexpected: Error {}

  let state: TripAttributes.ContentState
  let link: URL

  init(_ arguments: Any?) throws {
    guard let values = arguments as? [String: Any],
      let title = values["title"] as? String,
      let text = values["text"] as? String,
      let shortText = values["shortText"] as? String,
      let updatedAt = values["updatedAt"] as? NSNumber,
      let linkText = values["link"] as? String,
      let link = URL(string: linkText)
    else { throw Unexpected() }
    state = TripAttributes.ContentState(
      title: title,
      text: text,
      shortText: shortText,
      // Milliseconds in Dart, seconds here.
      updatedAt: Date(timeIntervalSince1970: updatedAt.doubleValue / 1000))
    self.link = link
  }

  var content: ActivityContent<TripAttributes.ContentState> {
    // After this time without news it is drawn as out of date, also if the app was closed.
    // Like `LiveLocation.outOfDateAfter`.
    ActivityContent(state: state, staleDate: state.updatedAt.addingTimeInterval(2 * 60))
  }
}

@available(iOS 16.2, *)
private enum TripActivity {
  /// iOS only allows this with the app in front.
  static func start(_ trip: TripArguments) throws {
    endAll()
    // The user can turn them off in the settings: that is not a failure.
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    _ = try Activity.request(
      attributes: TripAttributes(link: trip.link), content: trip.content, pushType: nil)
  }

  static func update(_ trip: TripArguments) {
    // There is one at most. None if the user swiped it away: it does not come back.
    let activities = Activity<TripAttributes>.activities
    let content = trip.content
    Task {
      for activity in activities {
        await activity.update(content)
      }
    }
  }

  static func endAll() {
    // Read now and not in the task, which runs later: it could end the next trip.
    let activities = Activity<TripAttributes>.activities
    Task {
      for activity in activities {
        // Without this policy it would stay on the lock screen for up to four hours.
        await activity.end(nil, dismissalPolicy: .immediate)
      }
    }
  }
}
