// Bridge for code shared with BikeMap SJC, which imports `app_state.dart`
// for [AppState] and the global [supabase] client.
import 'package:supabase_flutter/supabase_flutter.dart';

export 'services/app_state.dart';

SupabaseClient get supabase => Supabase.instance.client;
