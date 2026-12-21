import ActivityKit
import Foundation

/// What the Live Activity shows. In both targets: the app sends it, and the extension draws it.
@available(iOS 16.2, *)
struct TripAttributes: ActivityAttributes {
  /// What changes during the trip. Dart writes the texts (`TripContent`).
  struct ContentState: Codable, Hashable {
    let title: String
    let text: String
    let shortText: String
    let updatedAt: Date
  }

  /// What opens when the user taps it. It stays the same for the whole trip.
  let link: URL
}
