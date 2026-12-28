import 'dart:developer' as dev;

import 'package:lego_app/api.dart';
import 'package:lego_app/api/models/color.dart';
import 'package:lego_app/api/models/theme.dart';
import 'package:lego_app/providers/settings.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'rebrickable_providers.g.dart';

/// All Rebrickable colors by id.
///
/// Errors are propagated instead of returning a partial map: this provider is kept alive, so swallowing a network
/// error used to cache an empty palette until the app restarted. Riverpod retries failed providers automatically.
@Riverpod(keepAlive: true)
Future<Map<int, LegoColor>> colors(Ref ref) async {
  final apiKey = await ref.watch(rebrickableApiKeyProvider.future);
  if (apiKey == null || apiKey.isEmpty) return const {};

  final colors = <int, LegoColor>{};
  for (var page = 1; ; page++) {
    final response = await legoApi.colorsList(apiKey: apiKey, page: page, pageSize: 1000);
    for (final json in response['results'] as List) {
      final color = LegoColor.fromJson(json as Map<String, dynamic>);
      colors[color.id] = color;
    }
    final next = response['next'];
    if (next == null || next == '') break;
  }
  dev.log('Fetched ${colors.length} colors from Rebrickable');
  return colors;
}

/// All Rebrickable themes by id (used to show theme names and filter sets by theme).
@Riverpod(keepAlive: true)
Future<Map<int, LegoTheme>> themes(Ref ref) async {
  final apiKey = await ref.watch(rebrickableApiKeyProvider.future);
  if (apiKey == null || apiKey.isEmpty) return const {};

  final themes = <int, LegoTheme>{};
  for (var page = 1; ; page++) {
    final response = await legoApi.themesList(apiKey: apiKey, page: page, pageSize: 1000);
    for (final json in response['results'] as List) {
      final theme = LegoTheme.fromJson(json as Map<String, dynamic>);
      themes[theme.id] = theme;
    }
    final next = response['next'];
    if (next == null || next == '') break;
  }
  dev.log('Fetched ${themes.length} themes from Rebrickable');
  return themes;
}
