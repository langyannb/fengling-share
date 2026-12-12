import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../browse/browse_providers.dart';
import '../core/provider_retry.dart';
import '../models/rewards.dart';

final inviteInfoProvider = FutureProvider.autoDispose<InviteInfo>(
  retry: noProviderRetry,
  (ref) => ref.watch(fenglingApiProvider).inviteInfo(),
);

final tasksProvider = FutureProvider.autoDispose<TasksData>(
  retry: noProviderRetry,
  (ref) => ref.watch(fenglingApiProvider).tasks(),
);
