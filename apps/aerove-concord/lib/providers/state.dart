import 'dart:async';
import 'dart:collection';

import 'package:collection/collection.dart';
import 'package:aerove_concord/common/common.dart';
import 'package:aerove_concord/common/mitm_module_file.dart';
import 'package:aerove_concord/core/core.dart';
import 'package:aerove_concord/database/database.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/custom_profile_issues.dart';
import 'package:aerove_concord/models/custom_proxy_names.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:aerove_concord/ui/ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart'
    show EqualUnmodifiableListView;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'app.dart';
import 'config.dart';
import 'core.dart';
import 'database.dart';
import 'mitm.dart';
import 'tailnet.dart';

part 'generated/state.g.dart';
part 'state/proxies.dart';
part 'state/navigation.dart';
part 'state/system.dart';
part 'state/theme.dart';
part 'state/profile.dart';
part 'state/custom.dart';
