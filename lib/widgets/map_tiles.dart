import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

/// Raster tiles for every map in the app. Defaults to CARTO Voyager
/// (OpenStreetMap data) — the public tile.openstreetmap.org server throttles
/// and blocks app traffic. For high volume, point the app at a paid or
/// self-hosted source at build time, e.g.
///   flutter build apk --dart-define=MAP_TILE_URL=https://tiles.example.com/{z}/{x}/{y}.png
///                     --dart-define=MAP_TILE_ATTRIBUTION="© OpenStreetMap"
const mapTileUrl = String.fromEnvironment(
  'MAP_TILE_URL',
  defaultValue:
      'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png',
);
const mapTileAttribution = String.fromEnvironment(
  'MAP_TILE_ATTRIBUTION',
  defaultValue: '© OpenStreetMap · © CARTO',
);
const _userAgent = 'com.citycalls.citycalls_vendor';

/// Test-only: replaces the network tile source (widget tests have no
/// internet). Always null in the app.
@visibleForTesting
TileProvider? debugMapTileProvider;

TileLayer appTileLayer(BuildContext context) => TileLayer(
      urlTemplate: mapTileUrl,
      subdomains: const ['a', 'b', 'c', 'd'],
      retinaMode: RetinaMode.isHighDensity(context),
      userAgentPackageName: _userAgent,
      maxNativeZoom: 19,
      tileProvider: debugMapTileProvider,
    );
