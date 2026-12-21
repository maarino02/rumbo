import 'package:rumbo/features/locations/data/trip_status.dart';
import 'package:rumbo/features/locations/domain/trip_content.dart';

/// Writes down what would be shown outside the app.
class FakeTripStatus implements TripStatus {
  /// `start`, `update` and `end`, in order.
  final calls = <String>[];

  /// The content of the last `start` or `update`.
  TripContent? content;

  @override
  Future<void> start(TripContent content) async => _show('start', content);

  @override
  Future<void> update(TripContent content) async => _show('update', content);

  @override
  Future<void> end() async {
    calls.add('end');
    content = null;
  }

  void _show(String call, TripContent content) {
    calls.add(call);
    this.content = content;
  }
}
