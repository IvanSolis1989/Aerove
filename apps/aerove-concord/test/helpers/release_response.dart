import 'dart:convert';
import 'dart:ffi' show Abi;

import 'package:aerove_concord/common/release_asset.dart';
import 'package:dio/dio.dart';

ResponseBody concordReleaseListResponse(Map<String, dynamic> release) {
  final tag = release['tag_name'];
  return ResponseBody.fromString(
    jsonEncode([
      {
        ...release,
        'draft': false,
        'prerelease': false,
        'assets': [
          if (tag is String) ...[
            {'name': updateChecksumsName(tag)},
            for (final asset in {
              for (final abi in Abi.values)
                ...releaseAssetsFor(abi, replaceable: false),
              for (final abi in Abi.values)
                ?selfUpdateAssetFor(abi, replaceable: true),
            })
              {'name': updateAssetName(tag, asset)},
          ],
        ],
      },
    ]),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}
