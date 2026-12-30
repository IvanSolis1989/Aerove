import 'dart:io';

import 'package:aerove_concord/enum/enum.dart';
import 'package:path/path.dart';

const _geoNames = {
  'country.mmdb': GeoResource.MMDB,
  'geoip.db': GeoResource.MMDB,
  'geoip.metadb': GeoResource.MMDB,
  'asn.mmdb': GeoResource.ASN,
  'geosite.dat': GeoResource.GEOSITE,
};

/// Matches Concord's case-insensitive lookup in sorted filename order.
Map<GeoResource, String> existingGeoFiles(String homePath) {
  final home = Directory(homePath);
  if (!home.existsSync()) return {};
  final names =
      home
          .listSync(followLinks: false)
          .where((entry) => entry is! Directory)
          .map((entry) => basename(entry.path))
          .toList()
        ..sort();
  final paths = <GeoResource, String>{};
  for (final name in names) {
    if (_geoNames[name.toLowerCase()] case final type?) {
      paths.putIfAbsent(type, () => join(homePath, name));
    }
  }
  return paths..removeWhere((_, path) => !File(path).existsSync());
}
