import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/realtime_service.dart';
import 'auth_providers.dart';

final realtimeServiceProvider = Provider<RealtimeService>((ref) {
  final service = RealtimeService(ref.watch(apiClientProvider));
  ref.onDispose(service.disconnect);
  return service;
});
