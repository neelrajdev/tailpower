import 'package:material_ui/material_ui.dart';

class TailPowerColors {
  const TailPowerColors({
    required this.isDark,
    required this.bg,
    required this.glass,
    required this.glassStrong,
    required this.well,
    required this.border,
    required this.specular,
    required this.text,
    required this.muted,
    required this.danger,
    required this.dangerSoft,
    required this.amber,
    required this.amberSoft,
    required this.green,
    required this.greenSoft,
    required this.blue,
    required this.blueSoft,
    required this.ambient1,
    required this.ambient2,
    required this.ambient3,
  });

  final bool isDark;
  final Color bg;
  final Color glass;
  final Color glassStrong;
  final Color well;
  final Color border;
  final Color specular;
  final Color text;
  final Color muted;
  final Color danger;
  final Color dangerSoft;
  final Color amber;
  final Color amberSoft;
  final Color green;
  final Color greenSoft;
  final Color blue;
  final Color blueSoft;
  final Color ambient1;
  final Color ambient2;
  final Color ambient3;

  static const dark = TailPowerColors(
    isDark: true,
    bg: Color(0xFF090B0F),
    glass: Color(0x9E181C23),
    glassStrong: Color(0xCC20252E),
    well: Color(0x14FFFFFF),
    border: Color(0x1EFFFFFF),
    specular: Color(0x24FFFFFF),
    text: Color(0xFFF2F4F8),
    muted: Color(0xFF97A1B2),
    danger: Color(0xFFF05256),
    dangerSoft: Color(0x2EE05256),
    amber: Color(0xFFF4AD31),
    amberSoft: Color(0x2EF4AD31),
    green: Color(0xFF34D074),
    greenSoft: Color(0x2934D074),
    blue: Color(0xFF60A5FA),
    blueSoft: Color(0x2E60A5FA),
    ambient1: Color(0x2BF05256),
    ambient2: Color(0x293B82F6),
    ambient3: Color(0x1DF4AD31),
  );

  static const light = TailPowerColors(
    isDark: false,
    bg: Color(0xFFE9EDF3),
    glass: Color(0xB8FFFFFF),
    glassStrong: Color(0xE0FFFFFF),
    well: Color(0x100F172A),
    border: Color(0x1C0F172A),
    specular: Color(0xD9FFFFFF),
    text: Color(0xFF0F131A),
    muted: Color(0xFF525C6E),
    danger: Color(0xFFDC2626),
    dangerSoft: Color(0x1FDC2626),
    amber: Color(0xFFC26D08),
    amberSoft: Color(0x24D97706),
    green: Color(0xFF15803D),
    greenSoft: Color(0x2216A34A),
    blue: Color(0xFF1D4ED8),
    blueSoft: Color(0x1E2563EB),
    ambient1: Color(0x18DC2626),
    ambient2: Color(0x1C2563EB),
    ambient3: Color(0x16D97706),
  );

  static TailPowerColors of(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }
}

ThemeData buildTailPowerTheme(Brightness brightness) {
  final c = brightness == Brightness.dark
      ? TailPowerColors.dark
      : TailPowerColors.light;
  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    scaffoldBackgroundColor: c.bg,
    colorScheme: ColorScheme.fromSeed(
      seedColor: c.blue,
      brightness: brightness,
      surface: c.glassStrong,
      error: c.danger,
    ),
    textTheme: ThemeData(brightness: brightness).textTheme.apply(
      bodyColor: c.text,
      displayColor: c.text,
    ),
  );
}
