import 'dart:async';

import 'package:fl_clash/common/usage_recorder.dart';
import 'package:fl_clash/database/usage.dart';
import 'package:fl_clash/product.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final usageDatabaseProvider = Provider<UsageDatabase>((ref) {
  return UsageDatabase();
});

final usageRecorderProvider = Provider<UsageRecorder>((ref) {
  final recorder = UsageRecorder(ref.watch(usageDatabaseProvider));
  ref.onDispose(() => unawaited(recorder.close()));
  return recorder;
});

final usageLedgerSupportedProvider = Provider<bool>(
  (ref) => usageLedgerSupported(),
);
