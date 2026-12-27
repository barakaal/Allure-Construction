import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

/// Réunion de deux versions d'un même projet, sans serveur ni ancêtre commun.
///
/// Chaque enregistrement porte un vecteur : combien de fois chaque appareil
/// l'a modifié. Une version qui a vu tout ce que l'autre a vu la remplace;
/// deux versions qui s'ignorent sont un conflit, que l'utilisateur tranche.
/// L'heure des appareils ne sert jamais à décider.

/// État d'un enregistrement : empreinte du contenu, vide s'il est supprimé.
@immutable
class SyncStamp {
  const SyncStamp(this.hash, this.seen);

  factory SyncStamp.fromJson(Map<String, Object?> j) {
    final seen = (j['v']! as Map).cast<String, Object?>();
    if (seen.length > 64) throw const FormatException('Trop d’appareils');
    return SyncStamp(j['h']! as String, {
      for (final e in seen.entries)
        e.key: switch (e.value) {
          final int n when n > 0 && n < 1 << 40 => n,
          _ => throw const FormatException('Compteur invalide'),
        },
    });
  }

  final String hash;
  final Map<String, int> seen;
  bool get deleted => hash.isEmpty;

  SyncStamp bump(String device, [String? hash]) =>
      SyncStamp(hash ?? this.hash, {...seen, device: (seen[device] ?? 0) + 1});

  /// Vrai si cette version connaît tout ce que [o] connaît.
  bool covers(SyncStamp o) =>
      o.seen.entries.every((e) => (seen[e.key] ?? 0) >= e.value);

  SyncStamp join(SyncStamp o, String hash) => SyncStamp(hash, {
    ...seen,
    for (final e in o.seen.entries)
      e.key: (seen[e.key] ?? 0) > e.value ? seen[e.key]! : e.value,
  });

  Map<String, Object?> toJson() => {'h': hash, 'v': seen};
}

typedef SyncState = Map<String, SyncStamp>;
typedef SyncRecords = Map<String, Object?>;

SyncState syncStateFromJson(Map<String, Object?> j) => {
  for (final e in j.entries)
    e.key: SyncStamp.fromJson((e.value! as Map).cast<String, Object?>()),
};

Map<String, Object?> syncStateToJson(SyncState s) => {
  for (final e in s.entries) e.key: e.value.toJson(),
};

Object? _sorted(Object? v) => switch (v) {
  final Map<Object?, Object?> m => {
    for (final k in m.keys.cast<String>().toList()..sort()) k: _sorted(m[k]),
  },
  final List<Object?> l => [for (final x in l) _sorted(x)],
  _ => v,
};

/// Empreinte indépendante de l'ordre des clés.
String syncHash(Object? record) =>
    sha256.convert(utf8.encode(jsonEncode(_sorted(record)))).toString();

/// Met [state] à jour d'après [records], en comptant au nom de [device] ce
/// qui a changé depuis la dernière fois, suppressions comprises.
SyncState stampChanges(SyncState state, SyncRecords records, String device) {
  final next = <String, SyncStamp>{};
  for (final MapEntry(:key, :value) in records.entries) {
    final hash = syncHash(value), old = state[key];
    next[key] = old == null
        ? SyncStamp(hash, {device: 1})
        : old.hash == hash
        ? old
        : old.bump(device, hash);
  }
  for (final MapEntry(:key, :value) in state.entries) {
    if (!next.containsKey(key)) {
      next[key] = value.deleted ? value : value.bump(device, '');
    }
  }
  return next;
}

enum SyncAction { add, change, remove }

/// Ce que la réunion ferait d'un enregistrement.
@immutable
class SyncChange {
  const SyncChange(this.key, this.action, this.mine, this.theirs);
  final String key;
  final SyncAction action;

  /// Contenus; `null` si l'enregistrement est absent ou supprimé.
  final Object? mine, theirs;
}

/// Réunion préparée : rien n'est appliqué avant [resolve].
@immutable
class SyncPlan {
  const SyncPlan._(this.changes, this.conflicts, this._state, this._stamps);

  /// Changements reçus sans contradiction.
  final List<SyncChange> changes;

  /// Modifiés des deux côtés sans s'être vus.
  final List<SyncChange> conflicts;
  final SyncState _state;
  final Map<String, (SyncStamp, SyncStamp)> _stamps;
  bool get isEmpty => changes.isEmpty && conflicts.isEmpty;

  /// Enregistrements à écrire (`null` : à supprimer) et nouvel état.
  /// [theirs] : conflits où la version reçue l'emporte.
  ({SyncRecords write, SyncState state}) resolve(
    Set<String> theirs,
    String device,
  ) {
    final write = <String, Object?>{for (final c in changes) c.key: c.theirs};
    final state = {..._state};
    for (final c in conflicts) {
      final (a, b) = _stamps[c.key]!;
      final take = theirs.contains(c.key);
      if (take) write[c.key] = c.theirs;
      // Le choix compte comme une modification : il s'impose à l'autre
      // appareil à la prochaine réunion au lieu d'y rouvrir le conflit.
      state[c.key] = a.join(b, take ? b.hash : a.hash).bump(device);
    }
    return (write: write, state: state);
  }
}

/// Compare la version locale et la version reçue. [join] réunit deux contenus
/// qui se complètent (un historique), au lieu d'en faire un conflit.
///
/// Lève [FormatException] si le fichier reçu ne concorde pas avec ses
/// empreintes.
SyncPlan planSync({
  required SyncRecords mine,
  required SyncState myState,
  required SyncRecords theirs,
  required SyncState theirState,
  required String device,
  Object? Function(String key, Object? mine, Object? theirs)? join,
}) {
  for (final e in theirs.entries) {
    if (theirState[e.key]?.hash != syncHash(e.value)) {
      throw FormatException('Contenu modifié hors de l’application : ${e.key}');
    }
  }
  final changes = <SyncChange>[], conflicts = <SyncChange>[];
  final state = {...myState}, stamps = <String, (SyncStamp, SyncStamp)>{};
  for (final MapEntry(:key, value: b) in theirState.entries) {
    if (!b.deleted && !theirs.containsKey(key)) {
      throw FormatException('Enregistrement manquant : $key');
    }
    final a = myState[key], x = mine[key], y = theirs[key];
    if (a == null) {
      state[key] = b;
      if (!b.deleted) changes.add(SyncChange(key, SyncAction.add, null, y));
      continue;
    }
    if (a.hash == b.hash) {
      state[key] = a.join(b, a.hash);
      continue;
    }
    final change = SyncChange(
      key,
      b.deleted
          ? SyncAction.remove
          : a.deleted
          ? SyncAction.add
          : SyncAction.change,
      x,
      y,
    );
    final newer = b.covers(a), older = a.covers(b);
    if (newer && !older) {
      state[key] = b;
      changes.add(change);
    } else if (newer == older) {
      final both = a.deleted || b.deleted ? null : join?.call(key, x, y);
      if (both != null) {
        state[key] = a.join(b, syncHash(both)).bump(device);
        changes.add(SyncChange(key, SyncAction.change, x, both));
      } else {
        stamps[key] = (a, b);
        conflicts.add(change);
      }
    }
  }
  return SyncPlan._(changes, conflicts, state, stamps);
}
