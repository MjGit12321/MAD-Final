import 'dart:collection';

const standardStockLengths = {'BARREL-PIPE-S20': 6000, 'BARS-SQUARE-05': 6000};

typedef StockCut = ({int panel, int millimetres});

List<List<StockCut>> planStock(int length, List<StockCut> cuts) {
  if (length <= 0)
    throw ArgumentError.value(
      length,
      'length',
      'Stock length must be positive.',
    );
  final full = <List<StockCut>>[];
  final residual = <StockCut>[];
  for (final cut in cuts) {
    if (cut.panel < 1 || cut.millimetres <= 0 || cut.millimetres > length) {
      throw ArgumentError.value(
        cut,
        'cut',
        'Cuts must fit a whole stock piece and belong to a panel.',
      );
    }
    if (cut.millimetres == length) {
      full.add([cut]);
    } else {
      residual.add(cut);
    }
  }
  residual.sort((a, b) {
    final byLength = b.millimetres.compareTo(a.millimetres);
    return byLength == 0 ? a.panel.compareTo(b.panel) : byLength;
  });
  final bestFit = _bestFit(length, residual);
  if (residual.length > 16 || bestFit.length < 2) return [...full, ...bestFit];

  final required = residual.fold<int>(0, (sum, cut) => sum + cut.millimetres);
  final lowerBound = (required + length - 1) ~/ length;
  for (var count = lowerBound; count < bestFit.length; count++) {
    final bars = List.generate(count, (_) => <StockCut>[]);
    final free = List.filled(count, length);
    if (_fitExactly(residual, 0, bars, free)) return [...full, ...bars];
  }
  return [...full, ...bestFit];
}

bool _fitExactly(
  List<StockCut> cuts,
  int index,
  List<List<StockCut>> bars,
  List<int> free,
) {
  if (index == cuts.length) return true;
  final cut = cuts[index];
  final tried = <int>{};
  for (var i = 0; i < free.length; i++) {
    final capacity = free[i];
    if (capacity < cut.millimetres || !tried.add(capacity)) continue;
    free[i] -= cut.millimetres;
    bars[i].add(cut);
    if (_fitExactly(cuts, index + 1, bars, free)) return true;
    bars[i].removeLast();
    free[i] = capacity;
  }
  return false;
}

List<List<StockCut>> _bestFit(int length, List<StockCut> ordered) {
  final available = SplayTreeMap<int, List<List<StockCut>>>();
  final bars = <List<StockCut>>[];
  for (final cut in ordered) {
    final capacity = available.firstKeyAfter(cut.millimetres - 1);
    final int remainder;
    final List<StockCut> bar;
    if (capacity == null) {
      bar = [];
      bars.add(bar);
      remainder = length - cut.millimetres;
    } else {
      final candidates = available[capacity]!;
      bar = candidates.removeLast();
      if (candidates.isEmpty) available.remove(capacity);
      remainder = capacity - cut.millimetres;
    }
    bar.add(cut);
    if (remainder > 0) (available[remainder] ??= []).add(bar);
  }
  return bars;
}

/// Split centavos by weight and give the remainder to the largest fractions.
List<int> allocateAmount(int amount, List<int> weights) {
  final sum = weights.fold(0, (total, weight) => total + weight);
  if (sum == 0) return List.filled(weights.length, 0);
  final divisor = BigInt.from(sum);
  final shares = <int>[];
  final fractions = <({int index, BigInt remainder})>[];
  for (final (index, weight) in weights.indexed) {
    final numerator = BigInt.from(amount) * BigInt.from(weight);
    shares.add((numerator ~/ divisor).toInt());
    fractions.add((index: index, remainder: numerator % divisor));
  }
  fractions.sort((a, b) {
    final byRemainder = b.remainder.compareTo(a.remainder);
    return byRemainder == 0 ? a.index.compareTo(b.index) : byRemainder;
  });
  final remainder =
      amount - shares.fold<int>(0, (total, share) => total + share);
  for (final share in fractions.take(remainder)) {
    shares[share.index]++;
  }
  return shares;
}
