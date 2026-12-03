import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:lego_app/api/models/color.dart';
import 'package:lego_app/api/services/brickognize_api.dart';
import 'package:lego_app/db/models/lego_set.dart';
import 'package:lego_app/db/models/set_part.dart';
import 'package:lego_app/services/color_matching.dart';

void main() {
  group('Brickognize Models & Parsing Tests', () {
    test('BrickognizeItem.fromJson parses item correctly', () {
      final json = {
        'id': '3001',
        'name': 'Brick 2 x 4',
        'img_url': 'https://storage.googleapis.com/brickognize-static/thumbnails/v2.23/part/3001/0.webp',
        'category': 'Brick',
        'type': 'part',
        'score': 0.840456,
        'external_sites': [
          {
            'name': 'bricklink',
            'url': 'https://www.bricklink.com/v2/catalog/catalogitem.page?P=3001',
          },
        ],
      };

      final item = BrickognizeItem.fromJson(json);
      expect(item.id, '3001');
      expect(item.name, 'Brick 2 x 4');
      expect(item.category, 'Brick');
      expect(item.type, 'part');
      expect(item.score, closeTo(0.84, 0.01));
      expect(item.externalSites.length, 1);
      expect(item.externalSites.first.name, 'bricklink');
      expect(item.externalSites.first.url, contains('3001'));
    });

    test('BrickognizeColor.fromJson parses color correctly', () {
      final json = {
        'id': '85',
        'name': 'Dark Bluish Gray',
        'score': 0.6638,
      };

      final color = BrickognizeColor.fromJson(json);
      expect(color.id, '85');
      expect(color.name, 'Dark Bluish Gray');
      expect(color.score, closeTo(0.66, 0.01));
    });

    test('BrickognizeBoundingBox.fromJson parses coordinates correctly', () {
      final json = {
        'left': 5.98,
        'upper': 6.45,
        'right': 291.53,
        'lower': 213.25,
        'image_width': 300.0,
        'image_height': 224.0,
        'score': 0.937,
      };

      final box = BrickognizeBoundingBox.fromJson(json);
      expect(box.left, closeTo(5.98, 0.01));
      expect(box.imageWidth, 300.0);
      expect(box.score, closeTo(0.937, 0.001));
    });

    test('BrickognizePredictionResult.fromJson parses full prediction payload', () {
      final json = {
        'listing_id': 'res-f73bc486',
        'bounding_box': {
          'left': 1.0,
          'upper': 2.0,
          'right': 30.0,
          'lower': 40.0,
          'image_width': 100.0,
          'image_height': 100.0,
          'score': 0.95,
        },
        'items': [
          {
            'id': '3001',
            'name': 'Brick 2 x 4',
            'img_url': 'https://example.com/3001.webp',
            'category': 'Brick',
            'type': 'part',
            'score': 0.92,
            'external_sites': [],
          },
          {
            'id': '3002',
            'name': 'Brick 2 x 3',
            'img_url': 'https://example.com/3002.webp',
            'category': 'Brick',
            'type': 'part',
            'score': 0.45,
            'external_sites': [],
          },
        ],
        'colors': [
          {
            'id': '85',
            'name': 'Dark Bluish Gray',
            'score': 0.75,
          },
        ],
      };

      final result = BrickognizePredictionResult.fromJson(json);
      expect(result.listingId, 'res-f73bc486');
      expect(result.items.length, 2);
      expect(result.items[0].id, '3001');
      expect(result.items[1].id, '3002');
      expect(result.colors.length, 1);
      expect(result.colors[0].name, 'Dark Bluish Gray');
      expect(result.boundingBox, isNotNull);
    });
  });

  group('BrickognizeApi HTTP Client Tests', () {
    test('predict calls predict endpoint and parses results successfully', () async {
      final mockClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, contains('/predict/parts/'));
        expect(request.url.queryParameters['predict_color'], 'true');

        final responseBody = jsonEncode({
          'listing_id': 'test-123',
          'items': [
            {
              'id': '3001',
              'name': 'Brick 2 x 4',
              'img_url': 'https://example.com/3001.webp',
              'category': 'Brick',
              'type': 'part',
              'score': 0.94,
              'external_sites': [
                {
                  'name': 'bricklink',
                  'url': 'https://www.bricklink.com/v2/catalog/catalogitem.page?P=3001',
                },
              ],
            },
          ],
          'colors': [
            {'id': '4', 'name': 'Red', 'score': 0.88},
          ],
        });

        return http.Response(responseBody, 200, headers: {'content-type': 'application/json'});
      });

      final api = BrickognizeApi(client: mockClient);
      final result = await api.predict(
        imageBytes: Uint8List.fromList([1, 2, 3, 4]),
        filename: 'brick.jpg',
      );

      expect(result.listingId, 'test-123');
      expect(result.items.length, 1);
      expect(result.items.first.id, '3001');
      expect(result.items.first.name, 'Brick 2 x 4');
      expect(result.colors.first.name, 'Red');
    });

    test('predict handles empty items response gracefully', () async {
      final mockClient = MockClient((request) async {
        return http.Response(
          jsonEncode({'listing_id': 'empty-1', 'items': [], 'colors': []}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final api = BrickognizeApi(client: mockClient);
      final result = await api.predict(
        imageBytes: Uint8List.fromList([0, 0, 0]),
        filename: 'empty.png',
      );

      expect(result.items, isEmpty);
      expect(result.colors, isEmpty);
    });
  });

  group('PartSetMatch', () {
    final set = LegoSet(
      id: 'set-1',
      userId: 'user-1',
      setNum: '10497-1',
      name: 'Galaxy Explorer',
      createdAt: DateTime(2024),
      status: LegoSetStatus.currentlyBuilding,
    );

    SetPart part(int id, {required int needed, required int found}) => SetPart(
      id: id,
      setId: 'set-1',
      userId: 'user-1',
      partNum: '3001',
      colorId: id,
      quantityNeeded: needed,
      quantityFound: found,
      isSpare: false,
      isLost: false,
    );

    test('totals quantities across colors', () {
      final match = PartSetMatch(set: set, parts: [part(1, needed: 4, found: 1), part(2, needed: 2, found: 2)]);
      expect(match.totalQuantityNeeded, 6);
      expect(match.totalQuantityFound, 3);
      expect(match.isFullyFound, isFalse);
    });

    test('isFullyFound when every variant is complete', () {
      final match = PartSetMatch(set: set, parts: [part(1, needed: 4, found: 4), part(2, needed: 2, found: 2)]);
      expect(match.isFullyFound, isTrue);
    });

    test('copyWith replaces the parts only', () {
      final match = PartSetMatch(set: set, parts: [part(1, needed: 4, found: 1)]);
      final updated = match.copyWith(parts: [part(1, needed: 4, found: 4)]);
      expect(updated.set, same(set));
      expect(updated.isFullyFound, isTrue);
      expect(match.isFullyFound, isFalse);
    });
  });

  group('colorMatchesPrediction', () {
    final colors = {
      4: const LegoColor(id: 4, name: 'Red', rgb: 'C91A09', isTransparent: false),
      71: const LegoColor(id: 71, name: 'Light Bluish Gray', rgb: 'A0A5A9', isTransparent: false),
    };

    test('matches normalized color names', () {
      const detected = BrickognizeColor(id: '86', name: 'light-bluish_gray', score: 0.9);
      expect(colorMatchesPrediction(71, detected, colors), isTrue);
      expect(colorMatchesPrediction(4, detected, colors), isFalse);
    });

    test('falls back to the id when the color is unknown', () {
      const detected = BrickognizeColor(id: '1050', name: 'Mystery', score: 0.5);
      expect(colorMatchesPrediction(1050, detected, colors), isTrue);
    });

    test('is false without a prediction', () {
      expect(colorMatchesPrediction(4, null, colors), isFalse);
    });
  });

  group('LegoColor', () {
    test('parses the hex value into a swatch color', () {
      const red = LegoColor(id: 4, name: 'Red', rgb: 'C91A09', isTransparent: false);
      expect(red.color.toARGB32(), 0xFFC91A09);
    });

    test('falls back to gray for malformed hex', () {
      const broken = LegoColor(id: 0, name: 'Broken', rgb: 'zzz', isTransparent: false);
      expect(broken.color.toARGB32(), 0xFF9CA3AF);
    });
  });
}
