import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

/// Raster tiles for every map in the app. Defaults to the OpenStreetMap tile
/// server, which serves apps that send an identifying User-Agent (set below)
/// at modest volume. CARTO's free basemaps are no good any more: without an
/// API key every tile is an "API KEY REQUIRED" placeholder. For high volume,
/// point the app at a paid or self-hosted source at build time, e.g.
///   flutter build apk --dart-define=MAP_TILE_URL=https://tiles.example.com/{z}/{x}/{y}.png
///                     --dart-define=MAP_TILE_ATTRIBUTION="© OpenStreetMap"
const mapTileUrl = String.fromEnvironment(
  'MAP_TILE_URL',
  defaultValue:
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
);
const mapTileAttribution = String.fromEnvironment(
  'MAP_TILE_ATTRIBUTION',
  defaultValue: '© OpenStreetMap contributors',
);
const _userAgent = 'com.citycalls.citycalls_vendor';

/// Test-only: replaces the network tile source (widget tests have no
/// internet). Always null in the app.
@visibleForTesting
TileProvider? debugMapTileProvider;

TileLayer appTileLayer(BuildContext context) => TileLayer(
      urlTemplate: mapTileUrl,
      userAgentPackageName: _userAgent,
      maxNativeZoom: 19,
      tileProvider: debugMapTileProvider,
    );
