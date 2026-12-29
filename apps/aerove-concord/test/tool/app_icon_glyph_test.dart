import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

XmlElement _path(String file) =>
    XmlDocument.parse(File(file).readAsStringSync())
        .findAllElements('path')
        .single;

void main() {
  test('notification, tile and themed launcher share the AEROVE ribbon', () {
    final master = _path('assets_source/images/icon/glyph.svg')
        .getAttribute('d');
    for (final path in [
      'android/app/src/main/res/drawable/ic_launcher_monochrome.xml',
      'android/service/src/main/res/drawable/ic.xml',
      'android/service/src/main/res/drawable/ic_service.xml',
    ]) {
      final vector = _path(path);
      expect(vector.getAttribute('android:pathData'), master, reason: path);
      expect(vector.getAttribute('android:fillColor'), '#FFFFFF', reason: path);
    }
  });

  test('the bundled icon and Windows application use the same artwork', () {
    expect(
      File('assets/images/icon.ico').readAsBytesSync(),
      orderedEquals(
        File('windows/runner/resources/app_icon.ico').readAsBytesSync(),
      ),
    );
  });
}
