import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rumbo/core/data/supabase_client_provider.dart';
import 'package:rumbo/features/notifications/domain/notifications_failure.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final pushDevicesRepositoryProvider = Provider<PushDevicesRepository>(
  (ref) => PushDevicesRepository(ref.watch(supabaseClientProvider)),
);

/// The devices where the user receives notifications, as the server knows
/// them.
class PushDevicesRepository {
  PushDevicesRepository(this._client);

  final SupabaseClient _client;

  /// Sends the notifications of the signed-in user to this device too. If it
  /// belonged to another account, it stops receiving theirs.
  Future<void> register(String installationId) => _guard(
    () => _client.rpc<void>(
      'register_device',
      params: {'fid': installationId, 'platform': kIsWeb ? 'web' : 'android'},
    ),
  );

  /// Stops sending notifications to this device. Does nothing if it is not
  /// registered, or belongs to another account (Row-Level Security).
  Future<void> delete(String installationId) => _guard(
    () => _client
        .from('push_devices')
        .delete()
        .eq('installation_id', installationId),
  );

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on PostgrestException catch (_, stackTrace) {
      Error.throwWithStackTrace(NotificationsFailure.unknown, stackTrace);
    } on Exception catch (_, stackTrace) {
      // Anything else comes from the HTTP request itself.
      Error.throwWithStackTrace(NotificationsFailure.network, stackTrace);
    }
  }
}
