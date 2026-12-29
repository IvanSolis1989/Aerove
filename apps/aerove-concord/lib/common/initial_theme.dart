import 'dart:ffi';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aerove_concord/common/print.dart';
import 'package:aerove_concord/common/system.dart';
import 'package:aerove_concord/enum/enum.dart';
import 'package:aerove_concord/models/models.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

const _kibPerMib = 1024;
const _bytesPerMib = _kibPerMib * 1024;

ThemeProps initialThemeForDevice({
  required int? memoryMiB,
  required bool lowRamDevice,
  required int mediaPerformanceClass,
  required bool shaderFilterSupported,
}) {
  final memory = memoryMiB ?? 0;
  if (lowRamDevice ||
      memory < 4 * _kibPerMib ||
      (mediaPerformanceClass != 0 && mediaPerformanceClass < 30)) {
    return defaultThemeProps.copyWith(
      liquidGlass: LiquidGlassMode.none,
      auroraEnabled: false,
    );
  }
  final highTier =
      mediaPerformanceClass >= 33 &&
      memory >= 6 * _kibPerMib &&
      shaderFilterSupported;
  return defaultThemeProps.copyWith(
    liquidGlass: highTier ? LiquidGlassMode.ultra : LiquidGlassMode.standard,
    auroraEnabled: highTier,
  );
}

Future<ThemeProps> resolveInitialTheme({
  required Future<
    ({int? memoryMiB, bool lowRamDevice, int mediaPerformanceClass})
  >
  Function()?
  androidPerformance,
}) async {
  int? memoryMiB;
  var lowRamDevice = false;
  var mediaPerformanceClass = 0;
  if (androidPerformance != null) {
    try {
      (:memoryMiB, :lowRamDevice, :mediaPerformanceClass) =
          await androidPerformance();
    } on MissingPluginException {
      commonPrint.log(
        'Initial appearance device information is unavailable',
        logLevel: LogLevel.warning,
      );
    } on PlatformException catch (error) {
      commonPrint.log(
        'Initial appearance device information failed: ${error.code}',
        logLevel: LogLevel.warning,
      );
    }
  } else {
    memoryMiB = await _desktopMemoryMiB();
  }
  return initialThemeForDevice(
    memoryMiB: memoryMiB,
    lowRamDevice: lowRamDevice,
    mediaPerformanceClass: mediaPerformanceClass,
    shaderFilterSupported: ui.ImageFilter.isShaderFilterSupported,
  );
}

Future<int?> _desktopMemoryMiB() async {
  try {
    if (system.isWindows) return _windowsMemoryMiB();
    if (system.isMacOS) {
      final result = await runSystemProcess('/usr/sbin/sysctl', [
        '-n',
        'hw.memsize',
      ]);
      if (result.exitCode != 0) return null;
      final bytes = int.tryParse(result.stdout.toString().trim());
      return bytes == null ? null : bytes ~/ _bytesPerMib;
    }
    if (system.isLinux) {
      final info = await File('/proc/meminfo').readAsString();
      final kib = RegExp(
        r'^MemTotal:\s+(\d+)\s+kB$',
        multiLine: true,
      ).firstMatch(info)?.group(1);
      return kib == null ? null : int.parse(kib) ~/ _kibPerMib;
    }
  } on Exception catch (error) {
    commonPrint.log(
      'Initial appearance memory probe failed: $error',
      logLevel: LogLevel.warning,
    );
  }
  return null;
}

int? _windowsMemoryMiB() {
  final installedMemory = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Int32 Function(Pointer<Uint64>),
        int Function(Pointer<Uint64>)
      >('GetPhysicallyInstalledSystemMemory');
  final kib = calloc<Uint64>();
  try {
    return installedMemory(kib) == 0 ? null : kib.value ~/ _kibPerMib;
  } finally {
    calloc.free(kib);
  }
}
