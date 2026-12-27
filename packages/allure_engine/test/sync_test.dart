import 'dart:math';

import 'package:allure_engine/allure_engine.dart';
import 'package:test/test.dart';

/// Appareil simulé : contenu, état, et fichiers échangés.
class Device {
  Device(this.name);
  final String name;
  Map<String, Object?> data = {};
  SyncState state = {};

  (Map<String, Object?>, SyncState) send() {
    state = stampChanges(state, data, name);
    return ({...data}, syncStateFromJson(syncStateToJson(state)));
  }

  SyncPlan plan((Map<String, Object?>, SyncState) file) {
    state = stampChanges(state, data, name);
    return planSync(
      mine: data,
      myState: state,
      theirs: file.$1,
      theirState: file.$2,
      device: name,
      join: (k, a, b) => k.startsWith('log')
          ? ({...a! as List, ...b! as List}.toList()..sort())
          : null,
    );
  }

  SyncPlan receive(
    (Map<String, Object?>, SyncState) file, [
    Set<String> theirs = const {},
  ]) {
    final p = plan(file), r = p.resolve(theirs, name);
    for (final e in r.write.entries) {
      e.value == null ? data.remove(e.key) : data[e.key] = e.value;
    }
    state = r.state;
    return p;
  }
}

void main() {
  late Device a, b;
  setUp(() {
    a = Device('a');
    b = Device('b');
    a.data = {'x': 1, 'y': 1};
    b.receive(a.send());
  });

  test('modifications séparées : réunies sans question', () {
    a.data['x'] = 2;
    b.data['y'] = 3;
    b.data['z'] = 1;
    expect(b.receive(a.send()).conflicts, isEmpty);
    expect(a.receive(b.send()).conflicts, isEmpty);
    expect(a.data, {'x': 2, 'y': 3, 'z': 1});
    expect(b.data, a.data);
    expect(a.receive(b.send()).isEmpty, isTrue);
  });

  test('même enregistrement des deux côtés : conflit, puis choix suivi', () {
    a.data['x'] = 2;
    b.data['x'] = 3;
    final file = a.send();
    final p = b.plan(file);
    expect(p.conflicts.single.key, 'x');
    expect((p.conflicts.single.mine, p.conflicts.single.theirs), (3, 2));
    expect(b.data['x'], 3);
    b.receive(file);
    expect(b.data['x'], 3);
    // Le choix fait sur b n'est pas redemandé sur a.
    expect(a.receive(b.send()).conflicts, isEmpty);
    expect(a.data['x'], 3);
  });

  test('version reçue retenue', () {
    a.data['x'] = 2;
    b.data['x'] = 3;
    b.receive(a.send(), {'x'});
    expect(b.data['x'], 2);
    expect(a.receive(b.send()).conflicts, isEmpty);
  });

  test('même changement des deux côtés : pas de conflit', () {
    a.data['x'] = 9;
    b.data['x'] = 9;
    expect(b.receive(a.send()).isEmpty, isTrue);
  });

  test('suppression : suivie, et en conflit si l’autre a modifié', () {
    a.data.remove('x');
    expect(b.receive(a.send()).changes.single.action, SyncAction.remove);
    expect(b.data.containsKey('x'), isFalse);
    a.data.remove('y');
    b.data['y'] = 5;
    final p = b.receive(a.send());
    expect(p.conflicts.single.action, SyncAction.remove);
    expect(b.data['y'], 5);
    a.receive(b.send());
    expect(a.data['y'], 5);
  });

  test('un ancien fichier n’annule rien', () {
    final old = a.send();
    a.data['x'] = 2;
    a.data.remove('y');
    a.send();
    expect(a.receive(old).isEmpty, isTrue);
    expect(a.data, {'x': 2});
  });

  test('historiques réunis', () {
    a.data['log'] = [1];
    b.receive(a.send());
    a.data['log'] = [1, 2];
    b.data['log'] = [1, 3];
    expect(b.receive(a.send()).conflicts, isEmpty);
    a.receive(b.send());
    expect(a.data['log'], [1, 2, 3]);
    expect(b.data, a.data);
  });

  test('fichier retouché ou incomplet : refusé', () {
    final (data, state) = a.send();
    expect(() => b.plan(({...data, 'x': 7}, state)), throwsFormatException);
    expect(() => b.plan(({'x': 1}, state)), throwsFormatException);
    expect(
      () => SyncStamp.fromJson(const {
        'h': '',
        'v': {'a': -1},
      }),
      throwsFormatException,
    );
  });

  test('empreinte : l’ordre des clés ne compte pas', () {
    expect(
      syncHash({
        'a': 1,
        'b': [
          {'d': 1, 'c': 2},
        ],
      }),
      syncHash({
        'b': [
          {'c': 2, 'd': 1},
        ],
        'a': 1,
      }),
    );
  });

  test('trois appareils, échanges au hasard : tous finissent pareils', () {
    for (var seed = 0; seed < 200; seed++) {
      final r = Random(seed);
      final d = [for (final n in 'abc'.split('')) Device(n)];
      d[0].data = {for (var i = 0; i < 4; i++) 'k$i': 0};
      for (var step = 0; step < 30; step++) {
        final x = d[r.nextInt(3)], k = 'k${r.nextInt(6)}';
        if (r.nextInt(3) > 0) {
          r.nextInt(4) == 0 ? x.data.remove(k) : x.data[k] = r.nextInt(50);
        } else {
          final p = x.plan(d[r.nextInt(3)].send());
          x.receive(d[r.nextInt(3)].send(), {
            for (final c in p.conflicts)
              if (r.nextBool()) c.key,
          });
        }
      }
      // Un tour complet, puis redistribution.
      d[1].receive(d[0].send());
      d[2].receive(d[1].send());
      d[0].receive(d[2].send());
      d[1].receive(d[2].send());
      expect(d[0].data, d[2].data, reason: 'graine $seed');
      expect(d[1].data, d[2].data, reason: 'graine $seed');
      expect(d[0].plan(d[1].send()).isEmpty, isTrue, reason: 'graine $seed');
    }
  });
}
