import ActivityKit
import SwiftUI
import WidgetKit

/// The trip of the user on the lock screen and in the Dynamic Island (ADR-0007).
///
/// It runs in the extension, a program apart from the app: it only knows what the app sends in
/// `TripAttributes`.
@main
struct TripActivityWidget: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TripAttributes.self) { context in
      TripView(state: context.state, isStale: context.isStale)
        .padding()
        .widgetURL(context.attributes.link)
    } dynamicIsland: { context in
      DynamicIsland {
        // When the user holds the island.
        DynamicIslandExpandedRegion(.bottom) {
          TripView(state: context.state, isStale: context.isStale)
        }
      } compactLeading: {
        TripIcon()
      } compactTrailing: {
        Text(context.state.shortText)
      } minimal: {
        // When it shares the island with another app.
        TripIcon()
      }
      .widgetURL(context.attributes.link)
    }
  }
}

private struct TripView: View {
  let state: TripAttributes.ContentState

  /// No update has come for a while: the text may no longer be true.
  let isStale: Bool

  var body: some View {
    HStack(spacing: 12) {
      TripIcon()
        .font(.title2)
      VStack(alignment: .leading, spacing: 2) {
        Text(state.title)
          .font(.headline)
          .lineLimit(1)
        Text(state.text)
          .font(.subheadline)
          .opacity(isStale ? 0.5 : 1)
        Text("Actualizado a las \(state.updatedAt, style: .time)")
          .font(.caption)
          .foregroundColor(.secondary)
      }
      Spacer(minLength: 0)
    }
  }
}

private struct TripIcon: View {
  var body: some View {
    Image(systemName: "location.fill")
      // The seed color of lib/app/theme.dart.
      .foregroundColor(Color(red: 0.90, green: 0.32, blue: 0))
      .accessibilityLabel("En camino")
  }
}
