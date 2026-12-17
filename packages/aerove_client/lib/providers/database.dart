import 'dart:async';
import 'dart:io';

import 'package:fl_clash/common/rule_sql_journal.dart';

import 'package:collection/collection.dart';
import 'package:drift/drift.dart' show Value;
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/database/database.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/database.g.dart';

class _RuleProfileSerialLease {
  _RuleProfileSerialLease(this.owner);
  final Profiles owner;
  bool active = true;
}

Future<void> withRollback<T>({
  required T snapshot,
  required FutureOr<void> Function() action,
  required void Function(T snapshot) rollback,
}) async {
  try {
    await action();
  } catch (e, s) {
    rollback(snapshot);
    Error.throwWithStackTrace(e, s);
  }
}

Future<void> _persistOptimistically<T>(
  T previous,
  T next,
  T Function() read,
  void Function(T value) write,
  FutureOr<void> Function() action,
) async {
  write(next);
  try {
    await action();
  } catch (e, s) {
    if (identical(read(), next)) {
      write(previous);
    }
    Error.throwWithStackTrace(e, s);
  }
}

void _reportReread(Object error, StackTrace stackTrace) {
  commonPrint.log(
    'Database read-back failed: ${compactError(error)}, $stackTrace',
    logLevel: LogLevel.warning,
  );
}

void _reportOptimisticFailure(Object error, StackTrace stackTrace) {
  commonPrint.log(
    'Optimistic database write failed: ${compactError(error)}, $stackTrace',
    logLevel: LogLevel.warning,
  );
  dialogs.showNotifier(
    currentAppLocalizations.databaseWriteFailedTip,
    level: MessageLevel.error,
  );
}

/// Read-backs landing while a write is in flight can predate the write and
/// would briefly undo its optimistic value, so they wait for [idle]. One
/// turned away may carry a write made outside the notifier, so the rows are
/// read again once the writes settle.
int _databasePendingWrites = 0;
int databaseWriteGeneration = 0;
Completer<void>? _databaseWritesIdle;
Future<void> waitForDatabaseWrites() async {
  while (_databasePendingWrites != 0) {
    await _databaseWritesIdle!.future;
  }
}

class _Writes {
  final void Function() _reread;
  var _pending = 0;
  var _missed = false;

  _Writes(this._reread);

  bool get idle => _pending == 0;

  bool admit() {
    _missed |= !idle;
    return idle;
  }

  Future<void> track(Future<void> Function() write) async {
    _pending++;
    if (_databasePendingWrites++ == 0) _databaseWritesIdle = Completer<void>();
    databaseWriteGeneration++;
    try {
      await write();
    } finally {
      _pending--;
      databaseWriteGeneration++;
      if (--_databasePendingWrites == 0) {
        _databaseWritesIdle!.complete();
        _databaseWritesIdle = null;
      }
      if (idle && _missed) {
        _missed = false;
        _reread();
      }
    }
  }
}

mixin OptimisticMixin<T> on AsyncNotifierMixin<T> {
  late final _writes = _Writes(_reread);
  Future<T> Function()? _query;

  Stream<T> settled(Stream<T> rows, Future<T> Function() query) {
    _query = query;
    return rows.where((_) => _writes.admit());
  }

  void _reread() {
    _query?.call().then((rows) {
      if (ref.mounted && _writes.admit()) {
        value = rows;
      }
    }, onError: _reportReread);
  }

  void optimistic(T next, FutureOr<void> Function() action) {
    unawaited(
      optimisticAsync(next, action).catchError(_reportOptimisticFailure),
    );
  }

  Future<void> optimisticAsync(T next, FutureOr<void> Function() action) {
    return _writes.track(
      () => _persistOptimistically(
        value,
        next,
        () => value,
        (v) => value = v,
        action,
      ),
    );
  }
}

@riverpod
Stream<List<Profile>> profilesStream(Ref ref) {
  return database.profilesDao.query().watch();
}

@riverpod
Stream<Set<String>> customGroupNames(Ref ref) {
  return database.proxyGroupsDao.names().watch().map(Set.of);
}

class _ProfileUiWrites {
  final pending = <int>{};
  final committed = <int, Profile>{};
  final latest = <int, Profile>{};
}

@Riverpod(keepAlive: true)
class Profiles extends _$Profiles {
  late final _writes = _Writes(_reread);

  @override
  List<Profile> build() {
    ref.listen(profilesStreamProvider, (_, next) {
      if (_writes.admit()) {
        state = next.value ?? [];
      }
    });
    return ref.read(profilesStreamProvider).value ?? [];
  }

  void _reread() {
    database.profilesDao.query().get().then((rows) {
      if (ref.mounted && _writes.admit()) {
        state = rows;
      }
    }, onError: _reportReread);
  }

  void _optimistic(List<Profile> next, FutureOr<void> Function() action) {
    unawaited(
      _optimisticAsync(next, action).catchError(_reportOptimisticFailure),
    );
  }

  var _queue = Future<void>.value();
  final _ruleSerialKey = Object();
  bool get _ownsRuleSerial {
    final lease = Zone.current[_ruleSerialKey];
    return lease is _RuleProfileSerialLease &&
        lease.active &&
        identical(lease.owner, this);
  }

  Future<T> withRulePublicationSerial<T>(Future<T> Function() operation) {
    if (_ownsRuleSerial) return operation();
    final run = _queue.then((_) async {
      final lease = _RuleProfileSerialLease(this);
      try {
        return await runZoned(operation, zoneValues: {_ruleSerialKey: lease});
      } finally {
        lease.active = false;
      }
    });
    _queue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  /// Writes run in turn and each writes the rows as the state holds them then,
  /// so a put issued before a rewrite landed writes it along, not over it.
  Future<void> _serial(Future<void> Function() write) {
    if (_ownsRuleSerial) return write();
    final run = _queue.then((_) => write());
    _queue = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  Future<void> _putLatest(
    Iterable<int> ids, {
    void Function(Profile profile)? onWritten,
  }) async {
    for (final id in ids) {
      if (state.getProfile(id) case final profile?) {
        await database.profiles.put(profile.toCompanion());
        onWritten?.call(profile);
      }
    }
  }

  _ProfileUiWrites? _pendingUi;

  bool _sameUi(Profile left, Profile right) =>
      left.currentGroupName == right.currentGroupName &&
      const SetEquality<String>().equals(left.unfoldSet, right.unfoldSet);

  void _rollbackUi(_ProfileUiWrites batch) {
    if (!ref.mounted) return;
    state = [
      for (final profile in state)
        if (batch.latest[profile.id] case final latest?
            when _sameUi(profile, latest))
          profile.copyWith(
            currentGroupName: batch.committed[profile.id]!.currentGroupName,
            unfoldSet: batch.committed[profile.id]!.unfoldSet,
          )
        else
          profile,
    ];
  }

  /// No timer: an in-flight write keeps only the latest pending UI intent.
  void _putUi(List<Profile> next, Profile previous, Profile updated) {
    final existing = _pendingUi;
    final batch = existing ?? _ProfileUiWrites();
    batch.committed.putIfAbsent(updated.id, () => previous);
    batch.latest[updated.id] = updated;
    batch.pending.add(updated.id);
    if (existing == null) _pendingUi = batch;
    state = next;
    if (existing != null) return;
    unawaited(
      _writes
          .track(
            () => _serial(() async {
              try {
                while (batch.pending.isNotEmpty) {
                  final ids = batch.pending.toList();
                  batch.pending.clear();
                  await _putLatest(
                    ids,
                    onWritten: (profile) {
                      batch.committed[profile.id] = profile;
                    },
                  );
                }
              } catch (error, stack) {
                // Roll back only our UI fields before the next serial write begins.
                _rollbackUi(batch);
                Error.throwWithStackTrace(error, stack);
              } finally {
                if (identical(_pendingUi, batch)) _pendingUi = null;
              }
            }),
          )
          .catchError(_reportOptimisticFailure),
    );
  }

  Future<void> _optimisticAsync(
    List<Profile> next,
    FutureOr<void> Function() action,
  ) {
    return _writes.track(
      () => _persistOptimistically(
        state,
        next,
        () => state,
        (v) => state = v,
        action,
      ),
    );
  }

  Profile labeled(Profile profile) => state.optimizeLabel(profile);

  Future<bool> setSelectedProxy(
    int profileId,
    String groupName,
    String proxyName, {
    bool Function()? isCurrent,
    bool optimistic = false,
  }) async {
    bool current() => ref.mounted && (isCurrent?.call() ?? true);
    if (!current()) return false;
    final previous = state.getProfile(profileId);
    if (previous == null) return false;
    final selection = {...previous.selectedMap, groupName: proxyName};
    if (optimistic) {
      state = state.copyAndPut(
        previous.copyWith(selectedMap: selection),
        (item) => item.id == profileId,
      );
    }
    var written = false;
    try {
      await _writes.track(
        () => _serial(() async {
          if (!current()) return;
          final observed = state.getProfile(profileId);
          if (observed == null) return;
          Profile? committed;
          await database.transaction(() async {
            final stored = await database.profilesDao.get(profileId);
            if (stored == null ||
                !current() ||
                state.getProfile(profileId) == null)
              return;
            final selectedMap = {...stored.selectedMap, groupName: proxyName};
            await (database.update(database.profiles)
                  ..where((table) => table.id.equals(profileId)))
                .write(ProfilesCompanion(selectedMap: Value(selectedMap)));
            committed = stored.copyWith(selectedMap: selectedMap);
          });
          final saved = committed;
          if (saved == null) return;
          written = true;
          if (!ref.mounted) return;
          state = [
            for (final item in state)
              if (item.id == profileId)
                item.copyWith(
                  selectedMap:
                      optimistic &&
                          !const MapEquality<String, String>().equals(
                            item.selectedMap,
                            selection,
                          )
                      ? item.selectedMap
                      : saved.selectedMap,
                  overrides: item.overrides == observed.overrides
                      ? saved.overrides
                      : item.overrides,
                )
              else
                item,
          ];
        }),
      );
      return written;
    } catch (_) {
      if (optimistic && current()) {
        state = [
          for (final item in state)
            if (item.id == profileId &&
                const MapEquality<String, String>().equals(
                  item.selectedMap,
                  selection,
                ))
              item.copyWith(selectedMap: previous.selectedMap)
            else
              item,
        ];
      }
      rethrow;
    }
  }

  /// A new provider label follows into custom profiles whatever path set it.
  void put(Profile profile) {
    unawaited(
      _put(profile, coalesceUi: true).catchError(_reportOptimisticFailure),
    );
  }

  Future<T> _withProfileFileOwner<T>(
    PreparedProfileFile? preparedFile,
    Future<T> Function() operation,
  ) async {
    if (preparedFile == null) return operation();
    final owner = RuleSqlJournalOwner(
      database,
      Directory(await appPath.homeDirPath),
    );
    return owner.exclusive(() async {
      await owner.recover();
      return operation();
    });
  }

  Future<void> _profileFileTransaction(
    int profileId, {
    PreparedProfileFile? preparedFile,
    void Function()? beforePublish,
    void Function()? rollbackFile,
    required Future<void> Function() write,
  }) async {
    if (preparedFile == null) {
      try {
        await database.transaction(() async {
          await write();
          beforePublish?.call();
        });
      } catch (_) {
        rollbackFile?.call();
        rethrow;
      }
      return;
    }
    final original = preparedFile.original;
    if (original == null) throw StateError('Profile input target is missing');
    final owner = RuleSqlJournalOwner(
      database,
      Directory(await appPath.homeDirPath),
    );
    await owner.exclusive(() async {
      await owner.publishProfile(
        profileId: profileId,
        files: [
          RuleSqlFileChange(preparedFile.target.path, preparedFile.stage.path),
          RuleSqlFileChange(
            original.path,
            await preparedFile.originalStage?.exists() == true
                ? preparedFile.originalStage!.path
                : null,
          ),
        ],
        transaction: (publish, finishSql) => database.transaction(() async {
          await write();
          beforePublish?.call();
          await publish();
          await finishSql();
        }),
      );
    });
  }

  Future<void> putCommitted(
    Profile profile, {
    PreparedProfileFile? preparedFile,
    void Function()? publishFile,
    void Function()? rollbackFile,
  }) => _withProfileFileOwner(
    preparedFile,
    () => _put(
      profile,
      coalesceUi: false,
      preparedFile: preparedFile,
      publishFile: publishFile,
      rollbackFile: rollbackFile,
    ),
  );

  Future<void> _put(
    Profile profile, {
    required bool coalesceUi,
    PreparedProfileFile? preparedFile,
    void Function()? publishFile,
    void Function()? rollbackFile,
  }) async {
    Future<void> persist(Future<void> Function() write) async {
      if (publishFile == null && preparedFile == null) return write();
      await _profileFileTransaction(
        profile.id,
        preparedFile: preparedFile,
        beforePublish: publishFile,
        rollbackFile: rollbackFile,
        write: write,
      );
    }

    final newProfile = labeled(profile);
    final previous = state.getProfile(profile.id);
    if (newProfile == previous && publishFile == null && preparedFile == null)
      return;
    if (coalesceUi &&
        previous != null &&
        newProfile.copyWith(
              currentGroupName: previous.currentGroupName,
              unfoldSet: previous.unfoldSet,
            ) ==
            previous) {
      _putUi(
        state.copyAndPut(newProfile, (item) => item.id == newProfile.id),
        previous,
        newProfile,
      );
      return;
    }
    final previousLabel = previous?.realLabel;
    // A new profile goes where the query sorts it, so the read-back after the
    // write does not move it.
    var next = previous == null
        ? ([...state]..insert(
            lowerBound(state, newProfile, compare: ProfilesDao.compare),
            newProfile,
          ))
        : state.copyAndPut(newProfile, (item) => item.id == newProfile.id);
    if (newProfile.type == ProfileType.custom ||
        previousLabel == null ||
        previousLabel == newProfile.realLabel) {
      return _optimisticAsync(
        next,
        () => _serial(() => persist(() => _putLatest([newProfile.id]))),
      );
    }
    final names = {previousLabel: newProfile.realLabel};
    final users = [
      for (final item in next)
        if (item.type == ProfileType.custom)
          if (item.copyWith(
                overrides: item.overrides.renamedProxyProviders(names),
              )
              case final user when user != item)
            user,
    ];
    for (final user in users) {
      next = next.copyAndPut(user, (item) => item.id == user.id);
    }
    return _optimisticAsync(
      next,
      () => _serial(
        () => persist(
          () => database.transaction(() async {
            await database.proxyGroupsDao.renameUse(
              await database.profilesDao.customIds().get(),
              oldName: previousLabel,
              newName: newProfile.realLabel,
            );
            await _putLatest([
              for (final user in users) user.id,
              newProfile.id,
            ]);
          }),
        ),
      ),
    );
  }

  Future<Profile> publishUpdate(
    Profile updated, {
    required Profile? original,
    required bool Function() isCurrent,
    PreparedProfileFile? preparedFile,
    required void Function() publishFile,
    required void Function() rollbackFile,
  }) => _withProfileFileOwner(
    preparedFile,
    () => _publishUpdate(
      updated,
      original: original,
      isCurrent: isCurrent,
      preparedFile: preparedFile,
      publishFile: publishFile,
      rollbackFile: rollbackFile,
    ),
  );

  Future<Profile> _publishUpdate(
    Profile updated, {
    required Profile? original,
    required bool Function() isCurrent,
    PreparedProfileFile? preparedFile,
    required void Function() publishFile,
    required void Function() rollbackFile,
  }) async {
    Profile? committed;
    bool sameSource(Profile? before, Profile? after) => before == null
        ? after == null
        : after != null &&
              before.type == after.type &&
              before.url == after.url &&
              before.ageSecretKey == after.ageSecretKey &&
              before.lastUpdateDate == after.lastUpdateDate;
    T choose<T>(T before, T proposed, T current) =>
        const DeepCollectionEquality().equals(before, current)
        ? proposed
        : current;
    Profile metadata(Profile before, Profile proposed, Profile current) =>
        current.copyWith(
          label: choose(before.label, proposed.label, current.label),
          currentGroupName: choose(
            before.currentGroupName,
            proposed.currentGroupName,
            current.currentGroupName,
          ),
          autoUpdateDuration: choose(
            before.autoUpdateDuration,
            proposed.autoUpdateDuration,
            current.autoUpdateDuration,
          ),
          autoUpdate: choose(
            before.autoUpdate,
            proposed.autoUpdate,
            current.autoUpdate,
          ),
          trustInbounds: choose(
            before.trustInbounds,
            proposed.trustInbounds,
            current.trustInbounds,
          ),
          selectedMap: choose(
            before.selectedMap,
            proposed.selectedMap,
            current.selectedMap,
          ),
          unfoldSet: choose(
            before.unfoldSet,
            proposed.unfoldSet,
            current.unfoldSet,
          ),
          extendType: choose(
            before.extendType,
            proposed.extendType,
            current.extendType,
          ),
          scriptId: choose(
            before.scriptId,
            proposed.scriptId,
            current.scriptId,
          ),
          matchTarget: choose(
            before.matchTarget,
            proposed.matchTarget,
            current.matchTarget,
          ),
          order: choose(before.order, proposed.order, current.order),
          overrides: choose(
            before.overrides,
            proposed.overrides,
            current.overrides,
          ),
        );
    await _writes.track(
      () => _serial(() async {
        checkUpdateCurrent(isCurrent);
        Profile? previous;
        late Profile next;
        var renamed = false;
        var names = <String, String>{};
        var sourceConflict = false;
        Profile? authoritative;
        try {
          await _profileFileTransaction(
            updated.id,
            preparedFile: preparedFile,
            beforePublish: publishFile,
            rollbackFile: rollbackFile,
            write: () async {
              checkUpdateCurrent(isCurrent);
              final stored = await database.profilesDao.get(updated.id);
              final observed = state.getProfile(updated.id);
              previous = observed;
              if (!sameSource(original, stored)) {
                sourceConflict = true;
                authoritative = stored;
                throw const UpdateCancelledException();
              }
              if (!sameSource(original, observed))
                throw const UpdateCancelledException();
              // Stored values are authoritative. Preserve later state intent, then
              // apply only proposed metadata fields unchanged since this baseline.
              final baseline = original;
              final persisted = stored ?? updated;
              final current = baseline == null
                  ? persisted
                  : metadata(baseline, persisted, observed ?? persisted);
              final desired = baseline == null
                  ? updated
                  : metadata(baseline, updated, current);
              next = labeled(
                desired.copyWith(
                  type: updated.type,
                  url: updated.url,
                  ageSecretKey: updated.ageSecretKey,
                  subscriptionInfo: updated.subscriptionInfo,
                  lastUpdateDate: updated.lastUpdateDate,
                ),
              );
              if (observed != null && observed.realLabel != next.realLabel) {
                renamed = true;
                names = {observed.realLabel: next.realLabel};
                await database.proxyGroupsDao.renameUse(
                  await database.profilesDao.customIds().get(),
                  oldName: observed.realLabel,
                  newName: next.realLabel,
                );
                for (final user in state) {
                  if (user.type != ProfileType.custom) continue;
                  await database.profiles.put(
                    user
                        .copyWith(
                          overrides: user.overrides.renamedProxyProviders(
                            names,
                          ),
                        )
                        .toCompanion(),
                  );
                }
              }
              await database.profiles.put(next.toCompanion());
              next = (await database.profilesDao.get(updated.id))!;
              checkUpdateCurrent(isCurrent);
            },
          );
        } catch (_) {
          if (sourceConflict &&
              ref.mounted &&
              sameSource(original, state.getProfile(updated.id))) {
            final actual = authoritative;
            state = actual == null
                ? state.where((item) => item.id != updated.id).toList()
                : state.copyAndPut(actual, (item) => item.id == updated.id);
          }
          rethrow;
        }
        committed = next;
        if (!ref.mounted) return;
        if (previous == null) {
          state = [...state]
            ..insert(
              lowerBound(state, next, compare: ProfilesDao.compare),
              next,
            );
          return;
        }
        state = [
          for (final item in state)
            if (item.id == updated.id &&
                original != null &&
                sameSource(original, item))
              metadata(original, next, item).copyWith(
                type: next.type,
                url: next.url,
                ageSecretKey: next.ageSecretKey,
                subscriptionInfo: next.subscriptionInfo,
                lastUpdateDate: next.lastUpdateDate,
              )
            else if (item.type == ProfileType.custom && renamed)
              item.copyWith(
                overrides: item.overrides.renamedProxyProviders(names),
              )
            else
              item,
        ];
      }),
    );
    return committed!;
  }

  /// Applies the changes [body] returns to the state too, so a put landing
  /// before the rows read back writes them rather than the profile as it was.
  Future<void> rewriteCustom(
    Future<Map<int, Profile Function(Profile profile)>> Function() body, {
    void Function()? beforeCommit,
    Future<void> Function()? finishSql,
  }) {
    return _writes.track(() async {
      (List<Profile>, List<Profile>)? applied;
      try {
        await _serial(
          () => database.transaction(() async {
            final changes = await body();
            final current = state;
            final next = [
              for (final item in current) changes[item.id]?.call(item) ?? item,
            ];
            applied = (current, next);
            state = next;
            for (final (index, item) in next.indexed) {
              if (item != current[index]) {
                await database.profiles.put(item.toCompanion());
              }
            }
            for (final MapEntry(key: id, value: change) in changes.entries) {
              if (current.getProfile(id) != null) {
                continue;
              }
              if (await database.profilesDao.get(id) case final row?) {
                if (change(row) case final changed when changed != row) {
                  await database.profiles.put(changed.toCompanion());
                }
              }
            }
            await finishSql?.call();
            beforeCommit?.call();
          }),
        );
      } catch (e, s) {
        if (applied case (
          final previous,
          final next,
        ) when identical(state, next)) {
          state = previous;
        }
        Error.throwWithStackTrace(e, s);
      }
    });
  }

  Future<void> del(int id) {
    return _optimisticAsync(
      state.where((e) => e.id != id).toList(),
      () => _serial(() => database.deleteProfile(id)),
    );
  }

  void updateProfile(int profileId, Profile Function(Profile profile) builder) {
    final index = state.indexWhere((element) => element.id == profileId);
    if (index == -1) return;
    final built = builder(state[index]);
    final oldOptions = state[index].overrides.proxyProviders;
    final newProfile = built.copyWith(
      overrides: built.overrides.copyWith(
        proxyProviders: {
          for (final entry in built.overrides.proxyProviders.entries)
            entry.key: entry.value.withNativeEditsSince(oldOptions[entry.key]),
        },
      ),
    );
    if (newProfile == state[index]) return;
    final next = List<Profile>.from(state);
    next[index] = newProfile;
    _optimistic(next, () => _serial(() => _putLatest([profileId])));
  }

  void reorder(List<Profile> profiles) {
    final next = List<Profile>.from(profiles);
    final moved = <int>[];
    next.forEachIndexed((index, item) {
      if (item.order != index) {
        next[index] = item.copyWith(order: index);
        moved.add(item.id);
      }
    });
    _optimistic(
      next,
      () => _serial(() => database.transaction(() => _putLatest(moved))),
    );
  }

  @override
  bool updateShouldNotify(List<Profile> previous, List<Profile> next) {
    return !profileListEquality.equals(previous, next);
  }
}

@riverpod
class Scripts extends _$Scripts with AsyncNotifierMixin, OptimisticMixin {
  @override
  Stream<List<Script>> build() {
    final query = database.scriptsDao.query();
    return settled(query.watch(), query.get);
  }

  @override
  List<Script> get value => state.value ?? [];

  void put(Script script) {
    final next = List<Script>.from(value);
    final index = next.indexWhere((item) => item.id == script.id);
    if (index != -1) {
      next[index] = script;
    } else {
      next.add(script);
    }
    optimistic(next, () => database.scripts.put(script.toCompanion()));
  }

  void del(int id) {
    final next = List<Script>.from(value);
    final index = next.indexWhere((item) => item.id == id);
    if (index == -1) return;
    next.removeAt(index);
    optimistic(next, () => database.scripts.remove((t) => t.id.equals(id)));
  }

  void order(int oldIndex, int newIndex) {
    final next = value.copyAndReorder(oldIndex, newIndex);
    final changed = <ScriptsCompanion>[];
    next.forEachIndexed((index, item) {
      if (item.order != index) {
        next[index] = item.copyWith(order: index);
        changed.add(item.toCompanion(index));
      }
    });
    optimistic(next, () => database.scriptsDao.putAll(changed));
  }

  @override
  bool updateShouldNotify(
    AsyncValue<List<Script>> previous,
    AsyncValue<List<Script>> next,
  ) {
    return !scriptListEquality.equals(previous.value, next.value);
  }
}

@riverpod
class ClashProviders extends _$ClashProviders
    with AsyncNotifierMixin, OptimisticMixin {
  @override
  Stream<List<ClashProvider>> build() {
    final query = database.clashProvidersDao.query();
    return settled(query.watch(), query.get);
  }

  @override
  List<ClashProvider> get value => state.value ?? [];

  Future<void> _ruleWrite(
    Future<void> Function() write, {
    bool recover = true,
  }) async {
    final owner = RuleSqlJournalOwner(
      database,
      Directory(await appPath.homeDirPath),
    );
    await owner.exclusive(() async {
      if (recover) await owner.recover();
      await write();
    });
  }

  Future<void> put(
    ClashProvider provider, {
    ClashProvider? previous,
    Future<void> Function()? beforePersist,
    void Function()? beforeCommit,
    Future<void> Function()? finishSql,
  }) => _ruleWrite(
    () => _putOwned(
      provider,
      previous: previous,
      beforePersist: beforePersist,
      beforeCommit: beforeCommit,
      finishSql: finishSql,
    ),
    recover: beforePersist == null && beforeCommit == null && finishSql == null,
  );

  Future<void> _putOwned(
    ClashProvider provider, {
    ClashProvider? previous,
    Future<void> Function()? beforePersist,
    void Function()? beforeCommit,
    Future<void> Function()? finishSql,
  }) {
    final next = List<ClashProvider>.from(value);
    final index = next.indexWhere((item) => item.id == provider.id);
    final renamedFrom = previous != null && previous.label != provider.label
        ? previous.label
        : index != -1 && next[index].label != provider.label
        ? next[index].label
        : null;
    if (index != -1) {
      next[index] = provider;
    } else {
      next.add(provider);
    }
    if (renamedFrom == null) {
      return optimisticAsync(next, () async {
        if (beforePersist == null &&
            beforeCommit == null &&
            finishSql == null) {
          await database.clashProviders.put(provider.toCompanion());
        } else {
          await database.transaction(() async {
            await beforePersist?.call();
            await database.clashProviders.put(provider.toCompanion());
            await finishSql?.call();
            beforeCommit?.call();
          });
        }
      });
    }
    final names = {renamedFrom: provider.label};
    return optimisticAsync(next, () {
      Future<void> persist() => ref
          .read(profilesProvider.notifier)
          .rewriteCustom(
            () async {
              await beforePersist?.call();
              final profileIds = await database.profilesDao.customIds().get();
              await database.rulesDao.renameRuleProvider(
                profileIds,
                oldName: renamedFrom,
                newName: provider.label,
              );
              await database.clashProviders.put(provider.toCompanion());
              return {
                for (final id in profileIds)
                  id: (profile) => profile.copyWith(
                    overrides: profile.overrides.renamedRuleSets(names),
                  ),
              };
            },
            beforeCommit: beforeCommit,
            finishSql: finishSql,
          );
      return persist();
    });
  }

  Future<void> del(int id) => _ruleWrite(() => _delOwned(id));

  Future<void> _delOwned(int id) {
    final next = List<ClashProvider>.from(value);
    final index = next.indexWhere((item) => item.id == id);
    if (index == -1) return Future.value();
    next.removeAt(index);
    return optimisticAsync(
      next,
      () => database.clashProviders.remove((t) => t.id.equals(id)),
    );
  }

  void order(int oldIndex, int newIndex) {
    final requested = value
        .copyAndReorder(oldIndex, newIndex)
        .map((item) => item.id)
        .toList();
    unawaited(
      _ruleWrite(
        () => _orderOwned(requested),
      ).catchError(_reportOptimisticFailure),
    );
  }

  Future<void> _orderOwned(List<int> requested) {
    final current = {for (final item in value) item.id: item};
    if (current.length != requested.length ||
        requested.any((id) => !current.containsKey(id)))
      throw const UpdateCancelledException();
    final next = [for (final id in requested) current[id]!];
    final changed = <ClashProvidersCompanion>[];
    next.forEachIndexed((index, item) {
      if (item.order != index) {
        next[index] = item.copyWith(order: index);
        changed.add(item.toCompanion(index));
      }
    });
    return optimisticAsync(
      next,
      () => database.clashProvidersDao.putAll(changed),
    );
  }

  @override
  bool updateShouldNotify(
    AsyncValue<List<ClashProvider>> previous,
    AsyncValue<List<ClashProvider>> next,
  ) {
    return !clashProviderListEquality.equals(previous.value, next.value);
  }
}

@Riverpod(keepAlive: true)
class IconSets extends _$IconSets with AsyncNotifierMixin, OptimisticMixin {
  @override
  Stream<List<IconSet>> build() {
    final query = database.iconSetsDao.query();
    return settled(query.watch(), query.get);
  }

  @override
  List<IconSet> get value => state.value ?? [];

  void put(IconSet iconSet) {
    final next = List<IconSet>.from(value);
    final index = next.indexWhere((item) => item.id == iconSet.id);
    if (index != -1) {
      next[index] = iconSet;
    } else {
      next.add(iconSet);
    }
    optimistic(next, () => database.iconSets.put(iconSet.toCompanion()));
  }

  void del(int id) {
    optimistic(
      value.where((item) => item.id != id).toList(),
      () => database.iconSets.remove((t) => t.id.equals(id)),
    );
  }

  void order(int oldIndex, int newIndex) {
    final next = value.copyAndReorder(oldIndex, newIndex);
    final changed = <IconSetsCompanion>[];
    next.forEachIndexed((index, item) {
      if (item.order != index) {
        next[index] = item.copyWith(order: index);
        changed.add(item.toCompanion(index));
      }
    });
    optimistic(next, () => database.iconSetsDao.putAll(changed));
  }

  @override
  bool updateShouldNotify(
    AsyncValue<List<IconSet>> previous,
    AsyncValue<List<IconSet>> next,
  ) {
    return !iconSetListEquality.equals(previous.value, next.value);
  }
}

mixin RuleListMixin on OptimisticMixin<List<Rule>> {
  Future<void> persistRule(Rule rule);

  @override
  List<Rule> get value => state.value ?? [];

  @override
  bool updateShouldNotify(
    AsyncValue<List<Rule>> previous,
    AsyncValue<List<Rule>> next,
  ) {
    return !ruleListEquality.equals(previous.value, next.value);
  }

  void put(Rule rule) {
    final newRule = rule.autoOrder(rule, null, value.firstOrNull?.order);
    optimistic(
      value.copyAndPut(newRule, (rule) => rule.id == newRule.id),
      () => persistRule(newRule),
    );
  }

  void putAll(List<Rule> rules) {
    if (rules.isEmpty) {
      return;
    }
    final orders = indexing.generateNKeysBetween(
      null,
      value.firstOrNull?.order,
      rules.length,
    );
    final newRules = [
      for (final (index, rule) in rules.indexed)
        rule.copyWith(order: orders[index]),
    ];
    optimistic(
      [...newRules, ...value],
      () => database.transaction(() async {
        for (final rule in newRules) {
          await persistRule(rule);
        }
      }),
    );
  }

  void delAll(Iterable<int> ruleIds) {
    final ids = ruleIds.toSet();
    optimistic(
      value.where((item) => !ids.contains(item.id)).toList(),
      () => database.rulesDao.delRules(ids),
    );
  }

  void insertAfterEach(Map<int, Rule> copies) {
    final previous = value;
    final next = <Rule>[];
    final inserted = <Rule>[];
    for (final (index, rule) in previous.indexed) {
      next.add(rule);
      if (copies[rule.id] case final copy?) {
        final placed = copy.copyWith(
          order: indexing.generateKeyBetween(
            rule.order,
            previous.safeGet(index + 1)?.order,
          ),
        );
        next.add(placed);
        inserted.add(placed);
      }
    }
    if (inserted.isEmpty) {
      return;
    }
    optimistic(
      next,
      () => database.transaction(() async {
        for (final rule in inserted) {
          await persistRule(rule);
        }
      }),
    );
  }

  void order(int oldIndex, int newIndex) {
    final item = value[oldIndex];
    final nextItems = value.copyAndReorder(oldIndex, newIndex);
    final newOrder = indexing.generateKeyBetween(
      nextItems.safeGet(newIndex - 1)?.order,
      nextItems.safeGet(newIndex + 1)?.order,
    )!;
    nextItems[newIndex] = item.copyWith(order: newOrder);
    optimistic(
      nextItems,
      () => database.rulesDao.order(ruleId: item.id, order: newOrder),
    );
  }
}

@riverpod
class GlobalRules extends _$GlobalRules
    with AsyncNotifierMixin, OptimisticMixin, RuleListMixin {
  @override
  Stream<List<Rule>> build() {
    final query = database.rulesDao.queryGlobalRules();
    return settled(query.watch(), query.get);
  }

  @override
  Future<void> persistRule(Rule rule) => database.rulesDao.putRule(rule);
}

@riverpod
Stream<int> profileGroupsCount(Ref ref, int profileId) {
  return database.proxyGroupsDao.profileGroupsCount(profileId).watchSingle();
}

/// What the standard extension adds to a profile, or a custom profile's rules.
@riverpod
class ProfileRules extends _$ProfileRules
    with AsyncNotifierMixin, OptimisticMixin, RuleListMixin {
  @override
  Stream<List<Rule>> build(int profileId) {
    final query = database.rulesDao.queryProfileRules(profileId);
    return settled(query.watch(), query.get);
  }

  @override
  Future<void> persistRule(Rule rule) =>
      database.rulesDao.putRule(rule, profileId: profileId);

  void setAll(List<Rule> rules) {
    final orders = indexing.generateNKeys(rules.length);
    optimistic(
      [
        for (final (index, rule) in rules.indexed)
          rule.copyWith(order: orders[index]),
      ],
      () => database.batch(
        (b) => database.rulesDao.setProfileRulesWithBatch(profileId, b, rules),
      ),
    );
  }
}

/// Unless [group] says the name is a group's, a profile whose own group takes
/// either name is left alone: there the name stands for that group.
Future<Profile Function(Profile profile)?> _renameProxyIn(
  int profileId, {
  required String oldName,
  required String newName,
  bool group = false,
}) async {
  final groups = await database.proxyGroupsDao.query(profileId).get();
  if (!group &&
      groups.any((item) => item.name == oldName || item.name == newName)) {
    return null;
  }
  final names = {oldName: newName};
  await database.proxyGroupsDao.rewrite(
    groups,
    (item) => item.renamedProxies(names),
  );
  await database.rulesDao.renameRuleTarget(
    profileId,
    oldName: oldName,
    newName: newName,
  );
  await database.proxyDialersDao.renameTarget(
    profileId,
    oldName: oldName,
    newName: newName,
  );
  final members = {
    for (final item in groups) item.name: item.proxies ?? const <String>[],
  };
  return (Profile profile) => profile
      .copyWith(overrides: profile.overrides.renamedProxies(names))
      .renamedPicks(names, members: members, groups: group);
}

Future<Profile Function(Profile)?> _includeGroupLibraryNodes(
  int profileId,
  Iterable<ProxyGroup> groups,
) async {
  final profiles = await database.profilesDao.query().get();
  final profile = profiles
      .where((profile) => profile.id == profileId)
      .singleOrNull;
  final scope = profile?.overrides.scopedCustomProxyIds;
  if (profile == null || scope == null) return null;
  final nodes = await database.customProxiesDao.query().get();
  final owned = {
    for (final profile in profiles) ...profile.overrides.ownedCustomProxyIds,
  };
  final existingNames = {
    for (final node in nodes)
      if (scope.contains(node.id))
        profile.overrides.proxyAliases[node.id] ?? node.name,
  };
  final added = <int>[];
  for (final name in {for (final group in groups) ...?group.proxies}) {
    if (existingNames.contains(name)) continue;
    final matches = nodes
        .where((node) => node.name == name && !owned.contains(node.id))
        .toList();
    if (matches.length > 1)
      throw StateError('profile.group.proxies: ambiguous library node');
    if (matches.isNotEmpty) added.add(matches.single.id);
  }
  if (added.isEmpty) return null;
  return (Profile current) => current.copyWith.overrides(
    scopedCustomProxyIds: {
      ...?current.overrides.scopedCustomProxyIds,
      ...added,
    }.toList(),
  );
}

@riverpod
class ProxyGroups extends _$ProxyGroups
    with AsyncNotifierMixin, OptimisticMixin {
  @override
  Stream<List<ProxyGroup>> build(int profileId) {
    final query = database.proxyGroupsDao.query(profileId);
    return settled(query.watch(), query.get);
  }

  @override
  bool updateShouldNotify(
    AsyncValue<List<ProxyGroup>> previous,
    AsyncValue<List<ProxyGroup>> next,
  ) {
    return !proxyGroupsEquality.equals(previous.value, next.value);
  }

  void delAll(Iterable<int> proxyGroupIds) {
    final ids = proxyGroupIds.toSet();
    optimistic(
      value.where((item) => !ids.contains(item.id)).toList(),
      () => database.proxyGroupsDao.delAll(ids),
    );
  }

  bool put(ProxyGroup proxyGroup) {
    final previous = value;
    final index = previous.indexWhere((item) => item.id == proxyGroup.id);
    if (previous.any(
      (item) => item.name == proxyGroup.name && item.id != proxyGroup.id,
    )) {
      return false;
    }
    final renamedFrom = index != -1 && previous[index].name != proxyGroup.name
        ? previous[index].name
        : null;
    final icon = proxyGroup.icon?.value;
    final next = [
      for (final item in previous)
        renamedFrom == null
            ? item
            : item.renamedProxies({renamedFrom: proxyGroup.name}),
    ];
    final ProxyGroup nextProxyGroup;
    if (index != -1) {
      nextProxyGroup = proxyGroup;
      next[index] = nextProxyGroup;
    } else {
      final lastOrder = previous.map((item) => item.order).nonNulls.lastOrNull;
      nextProxyGroup = proxyGroup.copyWith(
        order: indexing.generateKeyBetween(lastOrder, null),
      );
      next.add(nextProxyGroup);
    }
    Future<void> write() async {
      if (icon != null) {
        await database.iconRecordsDao.put(icon);
      }
      await database.proxyGroups.put(nextProxyGroup.toCompanion(profileId));
    }

    optimistic(
      next,
      () => ref.read(profilesProvider.notifier).rewriteCustom(() async {
        final rename = renamedFrom == null
            ? null
            : await _renameProxyIn(
                profileId,
                oldName: renamedFrom,
                newName: nextProxyGroup.name,
                group: true,
              );
        final include = await _includeGroupLibraryNodes(profileId, [
          nextProxyGroup,
        ]);
        await write();
        return {
          if (rename != null || include != null)
            profileId: (Profile current) {
              var next = rename?.call(current) ?? current;
              next = include?.call(next) ?? next;
              if (renamedFrom != null)
                next = next.copyWith.overrides(
                  filterManualMembers: {
                    for (final entry
                        in next.overrides.filterManualMembers.entries)
                      entry.key: [
                        for (final name in entry.value)
                          name == renamedFrom ? nextProxyGroup.name : name,
                      ],
                  },
                );
              return next;
            },
        };
      }),
    );
    return true;
  }

  void setAll(List<ProxyGroup> proxyGroups) {
    final orders = indexing.generateNKeys(proxyGroups.length);
    final next = [
      for (final (index, proxyGroup) in proxyGroups.indexed)
        proxyGroup.copyWith(profileId: profileId, order: orders[index]),
    ];
    optimistic(
      next,
      () => ref.read(profilesProvider.notifier).rewriteCustom(() async {
        final include = await _includeGroupLibraryNodes(profileId, next);
        await database.batch(
          (b) => database.proxyGroupsDao.setProfileGroupsWithBatch(
            profileId,
            b,
            next,
          ),
        );
        return {if (include != null) profileId: include};
      }),
    );
  }

  void insertAfterEach(Map<int, ProxyGroup> copies) {
    final previous = value;
    final next = <ProxyGroup>[];
    final inserted = <ProxyGroup>[];
    for (final (index, proxyGroup) in previous.indexed) {
      next.add(proxyGroup);
      if (copies[proxyGroup.id] case final copy?) {
        final placed = copy.copyWith(
          order: indexing.generateKeyBetween(
            proxyGroup.order,
            previous.safeGet(index + 1)?.order,
          ),
        );
        next.add(placed);
        inserted.add(placed);
      }
    }
    if (inserted.isEmpty) {
      return;
    }
    optimistic(
      next,
      () => database.transaction(() async {
        for (final proxyGroup in inserted) {
          await database.proxyGroups.put(proxyGroup.toCompanion(profileId));
        }
      }),
    );
  }

  void order(int oldIndex, int newIndex) {
    final item = value[oldIndex];
    final nextItems = value.copyAndReorder(oldIndex, newIndex);
    final newOrder = indexing.generateKeyBetween(
      nextItems.safeGet(newIndex - 1)?.order,
      nextItems.safeGet(newIndex + 1)?.order,
    )!;
    nextItems[newIndex] = item.copyWith(order: newOrder);
    optimistic(
      nextItems,
      () => database.proxyGroupsDao.order(
        profileId,
        proxyGroup: item,
        order: newOrder,
      ),
    );
  }

  @override
  List<ProxyGroup> get value => state.value ?? [];
}

@riverpod
class CustomProxies extends _$CustomProxies
    with AsyncNotifierMixin, OptimisticMixin {
  @override
  Stream<List<CustomProxy>> build() {
    final query = database.customProxiesDao.query();
    return settled(query.watch(), query.get);
  }

  @override
  bool updateShouldNotify(
    AsyncValue<List<CustomProxy>> previous,
    AsyncValue<List<CustomProxy>> next,
  ) {
    return !customProxiesEquality.equals(previous.value, next.value);
  }

  @override
  List<CustomProxy> get value => state.value ?? [];

  void delAll(Iterable<int> ids) {
    final idSet = ids.toSet();
    optimistic(
      value.where((item) => !idSet.contains(item.id)).toList(),
      () => ref.read(profilesProvider.notifier).rewriteCustom(() async {
        await database.customProxiesDao.delAll(idSet);
        return {
          for (final profile in await database.profilesDao.query().get())
            if (profile.overrides.scopedCustomProxyIds != null)
              profile.id: (Profile current) => current.copyWith.overrides(
                scopedCustomProxyIds: current.overrides.scopedCustomProxyIds!
                    .where((id) => !idSet.contains(id))
                    .toList(),
                ownedCustomProxyIds: current.overrides.ownedCustomProxyIds
                    .difference(idSet),
                proxyAliases: {
                  for (final entry in current.overrides.proxyAliases.entries)
                    if (!idSet.contains(entry.key)) entry.key: entry.value,
                },
              ),
        };
      }),
    );
  }

  void put(CustomProxy proxy) => _put(proxy);

  void putForProfile(CustomProxy proxy, int profileId) =>
      _put(proxy, profileId: profileId);

  void _put(CustomProxy proxy, {int? profileId}) {
    final previous = value;
    final index = previous.indexWhere((item) => item.id == proxy.id);
    final renamedFrom = index != -1 && previous[index].name != proxy.name
        ? previous[index].name
        : null;
    final next = List<CustomProxy>.from(previous);
    final CustomProxy nextProxy;
    if (index != -1) {
      nextProxy = proxy;
      next[index] = nextProxy;
    } else {
      final lastOrder = previous.map((item) => item.order).nonNulls.lastOrNull;
      nextProxy = proxy.copyWith(
        order: indexing.generateKeyBetween(lastOrder, null),
      );
      next.add(nextProxy);
    }
    optimistic(
      next,
      () => ref.read(profilesProvider.notifier).rewriteCustom(() async {
        final changes = <int, Profile Function(Profile)>{};
        final profiles = await database.profilesDao.query().get();
        if (renamedFrom != null) {
          for (final profile in profiles.where(
            (profile) => profile.type == ProfileType.custom,
          )) {
            final scope = profile.overrides.scopedCustomProxyIds;
            if (scope != null && !scope.contains(nextProxy.id) ||
                profile.overrides.proxyAliases.containsKey(nextProxy.id))
              continue;
            final change = await _renameProxyIn(
              profile.id,
              oldName: renamedFrom,
              newName: nextProxy.name,
            );
            changes[profile.id] = (current) {
              final next = change?.call(current) ?? current;
              return next.copyWith.overrides(
                filterManualMembers: {
                  for (final entry
                      in next.overrides.filterManualMembers.entries)
                    entry.key: [
                      for (final name in entry.value)
                        name == renamedFrom ? nextProxy.name : name,
                    ],
                },
              );
            };
          }
        }
        if (profileId != null) {
          final owner = profiles
              .where(
                (profile) =>
                    profile.id == profileId &&
                    profile.type == ProfileType.custom,
              )
              .singleOrNull;
          if (owner == null)
            throw StateError(
              'customProxy.profileId: editing profile is missing',
            );
          if (owner.overrides.scopedCustomProxyIds != null) {
            final previousChange = changes[profileId];
            changes[profileId] = (current) {
              final next = previousChange?.call(current) ?? current;
              return next.copyWith.overrides(
                scopedCustomProxyIds: {
                  ...?next.overrides.scopedCustomProxyIds,
                  nextProxy.id,
                }.toList(),
                ownedCustomProxyIds: {
                  ...next.overrides.ownedCustomProxyIds,
                  if (index == -1) nextProxy.id,
                },
              );
            };
          }
        }
        await database.customProxies.put(nextProxy.toCompanion());
        return changes;
      }),
    );
  }

  void putAll(List<CustomProxy> proxies) {
    if (proxies.isEmpty) {
      return;
    }
    final previous = value;
    final orders = indexing.generateNKeysBetween(
      previous.map((item) => item.order).nonNulls.lastOrNull,
      null,
      proxies.length,
    );
    final added = [
      for (final (index, proxy) in proxies.indexed)
        proxy.copyWith(order: orders[index]),
    ];
    optimistic(
      [...previous, ...added],
      () => database.batch(
        (b) => database.customProxiesDao.putAllWithBatch(b, added),
      ),
    );
  }

  /// Upserts the kept rows, since a deleted one takes its dialers with it.
  void setAll(List<CustomProxy> proxies) {
    final orders = indexing.generateNKeys(proxies.length);
    final next = [
      for (final (index, proxy) in proxies.indexed)
        proxy.copyWith(order: orders[index]),
    ];
    final ids = {for (final proxy in next) proxy.id};
    final removed = {
      for (final proxy in value)
        if (!ids.contains(proxy.id)) proxy.id,
    };
    optimistic(
      next,
      () => database.transaction(() async {
        await database.batch(
          (b) => database.customProxiesDao.putAllWithBatch(b, next),
        );
        await database.customProxiesDao.delAll(removed);
      }),
    );
  }

  void order(int oldIndex, int newIndex) {
    final item = value[oldIndex];
    final nextItems = value.copyAndReorder(oldIndex, newIndex);
    final newOrder = indexing.generateKeyBetween(
      nextItems.safeGet(newIndex - 1)?.order,
      nextItems.safeGet(newIndex + 1)?.order,
    )!;
    nextItems[newIndex] = item.copyWith(order: newOrder);
    optimistic(
      nextItems,
      () => database.customProxiesDao.order(proxy: item, order: newOrder),
    );
  }
}

@riverpod
class ProxyDialers extends _$ProxyDialers
    with AsyncNotifierMixin, OptimisticMixin {
  @override
  Stream<Map<int, String>> build(int profileId) {
    final query = database.proxyDialersDao.query(profileId);
    Map<int, String> targets(List<ProxyDialer> items) => {
      for (final item in items) item.proxyId: item.target,
    };
    return settled(query.watch().map(targets), () => query.get().then(targets));
  }

  @override
  bool updateShouldNotify(
    AsyncValue<Map<int, String>> previous,
    AsyncValue<Map<int, String>> next,
  ) {
    return !const MapEquality<int, String>().equals(previous.value, next.value);
  }

  @override
  Map<int, String> get value => state.value ?? const {};

  void set(int proxyId, String? target) {
    final next = Map<int, String>.from(value);
    if (target == null) {
      next.remove(proxyId);
    } else {
      next[proxyId] = target;
    }
    optimistic(
      next,
      () => database.proxyDialersDao.set(profileId, proxyId, target),
    );
  }

  void setAll(Map<int, String> dialers) {
    optimistic(
      dialers,
      () => database.batch(
        (b) => database.proxyDialersDao.setProfileDialersWithBatch(
          profileId,
          b,
          dialers,
        ),
      ),
    );
  }
}

@riverpod
class ProfileDisabledRuleIds extends _$ProfileDisabledRuleIds
    with AsyncNotifierMixin, OptimisticMixin {
  @override
  List<int> get value => state.value ?? [];

  @override
  Stream<List<int>> build(int profileId) {
    final query = database.rulesDao.queryDisabledRuleIds(profileId);
    return settled(query.watch(), query.get);
  }

  @override
  bool updateShouldNotify(
    AsyncValue<List<int>> previous,
    AsyncValue<List<int>> next,
  ) {
    return !intListEquality.equals(previous.value, next.value);
  }

  void del(int ruleId) {
    optimistic(
      value.where((item) => item != ruleId).toList(),
      () => database.rulesDao.delDisabled(profileId, ruleId),
    );
  }

  void put(int ruleId) {
    final next = List<int>.from(value);
    if (!next.contains(ruleId)) {
      next.insert(0, ruleId);
    }
    optimistic(next, () => database.rulesDao.putDisabled(profileId, ruleId));
  }
}
