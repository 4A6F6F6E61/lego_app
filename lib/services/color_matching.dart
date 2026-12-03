import 'package:lego_app/api/models/color.dart';
import 'package:lego_app/api/services/brickognize_api.dart';

/// Whether the Rebrickable color [colorId] is the color Brickognize [detected] in a photo.
///
/// Names are compared normalized ("Light Bluish Gray" == "light-bluish_gray"); the id is a fallback for colors missing
/// from [colors].
bool colorMatchesPrediction(int colorId, BrickognizeColor? detected, Map<int, LegoColor> colors) {
  if (detected == null) return false;
  final target = normalizeColorName(detected.name);
  if (target.isNotEmpty && colors[colorId]?.normalizedName == target) return true;
  return detected.id == '$colorId';
}
