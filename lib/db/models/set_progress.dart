import 'package:lego_app/db/models/set_part.dart';

/// Aggregated "how far along is this set" numbers.
///
/// Spare parts are excluded: they are extras and never block a rebuild.
class SetProgress {
  final int totalNeeded;
  final int totalFound;
  final int lostLots;

  const SetProgress({required this.totalNeeded, required this.totalFound, this.lostLots = 0});

  static const empty = SetProgress(totalNeeded: 0, totalFound: 0);

  factory SetProgress.fromParts(Iterable<SetPart> parts) {
    var needed = 0;
    var found = 0;
    var lost = 0;
    for (final part in parts) {
      if (part.isLost) lost++;
      if (part.isSpare) continue;
      needed += part.quantityNeeded;
      found += part.quantityFound.clamp(0, part.quantityNeeded);
    }
    return SetProgress(totalNeeded: needed, totalFound: found, lostLots: lost);
  }

  double get fraction => totalNeeded == 0 ? 0 : (totalFound / totalNeeded).clamp(0.0, 1.0);

  int get percent => (fraction * 100).floor();

  bool get isComplete => totalNeeded > 0 && totalFound >= totalNeeded;

  SetProgress adjustFound(int delta) => SetProgress(
    totalNeeded: totalNeeded,
    totalFound: (totalFound + delta).clamp(0, totalNeeded),
    lostLots: lostLots,
  );
}
