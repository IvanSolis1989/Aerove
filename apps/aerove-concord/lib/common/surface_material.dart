import 'dart:ui' show ImageFilter;

/// Saved appearance tiers shared by the theme configuration and UI surfaces.
enum LiquidGlassMode { none, standard, ultra }

/// Resolves the material for this renderer without altering the saved choice.
LiquidGlassMode effectiveSurfaceMaterial(
  LiquidGlassMode saved, {
  required bool highContrast,
}) {
  if (highContrast) return LiquidGlassMode.none;
  if (saved == LiquidGlassMode.ultra && !ImageFilter.isShaderFilterSupported) {
    return LiquidGlassMode.standard;
  }
  return saved;
}
