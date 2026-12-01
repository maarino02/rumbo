import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The Supabase client, initialized in `main.dart`.
///
/// Repositories read it through this provider instead of using
/// `Supabase.instance` directly, so tests can replace it.
final supabaseClientProvider = Provider<SupabaseClient>(
  (ref) => Supabase.instance.client,
);
