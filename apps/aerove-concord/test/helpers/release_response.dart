import 'dart:convert';

import 'package:aerove_concord/common/release_asset.dart';
import 'package:dio/dio.dart';

ResponseBody concordReleaseListResponse(Map<String, dynamic> release) {
  final tag = release['tag_name'];
  return ResponseBody.fromString(
    jsonEncode([
      {
        ...release,
        'draft': false,
        'assets': [
          if (tag is String) {'name': updateChecksumsName(tag)},
        ],
      },
    ]),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}
