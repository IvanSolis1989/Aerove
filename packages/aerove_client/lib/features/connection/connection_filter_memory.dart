import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

extension ConnectionFilterMemory on WidgetRef {
  RecordFilterProps? savedConnectionFilters(ConnectionFilterSegment segment) =>
      read(appSettingProvider).connectionFilters[segment];

  void saveConnectionFilters(
    ConnectionFilterSegment segment,
    RecordFilterProps props,
  ) {
    final notifier = read(appSettingProvider.notifier);
    if (notifier.value.connectionFilters[segment] == props) {
      return;
    }
    notifier.update(
      (state) => state.copyWith(
        connectionFilters: {...state.connectionFilters, segment: props},
      ),
    );
  }

  void clearSavedConnectionFilters(ConnectionFilterSegment segment) {
    final notifier = read(appSettingProvider.notifier);
    if (!notifier.value.connectionFilters.containsKey(segment)) {
      return;
    }
    notifier.update((state) {
      final next = {...state.connectionFilters}..remove(segment);
      return state.copyWith(connectionFilters: next);
    });
  }
}
