import 'package:meta/meta.dart';

/// Historique annuler/rétablir de documents immuables.
@immutable
class History<T> {
  const History(this.present, {this.past = const [], this.future = const []});
  final T present;
  final List<T> past, future;

  static const limit = 100;

  bool get canUndo => past.isNotEmpty;
  bool get canRedo => future.isNotEmpty;

  History<T> push(T next) => History(
    next,
    past: [...past.skip(past.length >= limit ? 1 : 0), present],
  );

  History<T> undo() => canUndo
      ? History(
          past.last,
          past: past.sublist(0, past.length - 1),
          future: [present, ...future],
        )
      : this;

  History<T> redo() => canRedo
      ? History(
          future.first,
          past: [...past, present],
          future: future.sublist(1),
        )
      : this;
}
