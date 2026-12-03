// Integration test for shared profiles against a *local* Supabase stack (the Super project) with the
// `shared_profiles` migration applied. Skipped unless the local API URL and anon key are passed in:
//
//   cd ../Super && supabase start && supabase migration up
//   flutter test test/profiles_local_supabase_test.dart \
//     --dart-define=SUPABASE_LOCAL_URL=http://127.0.0.1:54321 --dart-define=SUPABASE_LOCAL_ANON_KEY=<anon key>
//
// It creates throwaway users named profiles-it-*@example.test.
import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:lego_app/data/lego_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _url = String.fromEnvironment('SUPABASE_LOCAL_URL');
const _anonKey = String.fromEnvironment('SUPABASE_LOCAL_ANON_KEY');

// A 1×1 PNG.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==');

Future<(SupabaseClient, LegoRepository)> _signUp(String displayName) async {
  final client = SupabaseClient(_url, _anonKey, authOptions: const AuthClientOptions(autoRefreshToken: false, authFlowType: AuthFlowType.implicit));
  final id = Random().nextInt(1 << 32);
  await client.auth.signUp(
    email: 'profiles-it-$id@example.test',
    password: 'test-password-$id',
    data: {'display_name': displayName},
  );
  return (client, LegoRepository(client: client));
}

void main() {
  final skip = _url.isEmpty || _anonKey.isEmpty ? 'needs SUPABASE_LOCAL_URL and SUPABASE_LOCAL_ANON_KEY' : null;

  test('profiles: created on sign-up, editable, unique usernames, avatars', () async {
    final (alice, aliceRepo) = await _signUp('  Alice Local  ');
    final (bob, bobRepo) = await _signUp('Bob');
    addTearDown(() async {
      await alice.dispose();
      await bob.dispose();
    });

    // The trigger created the profile from the sign-up metadata.
    final created = await aliceRepo.fetchProfile();
    expect(created?.displayName, 'Alice Local');
    expect(created?.username, isNull);

    final username = 'alice_${Random().nextInt(1 << 30)}';
    final updated = await aliceRepo.updateProfile(displayName: 'Alice', username: username);
    expect(updated.displayName, 'Alice');
    expect(updated.username, username);

    await expectLater(
      bobRepo.updateProfile(displayName: 'Bob', username: username),
      throwsA(isA<RepositoryException>().having((e) => e.message, 'message', contains('taken'))),
    );

    // Avatars: public URL works, replacing removes the old file, removing clears everything.
    final first = await aliceRepo.uploadAvatar(_png, extension: 'png');
    final response = await http.get(Uri.parse(first.avatarUrl!));
    expect(response.statusCode, 200);
    expect(response.headers['content-type'], 'image/png');

    await Future<void>.delayed(const Duration(milliseconds: 5)); // distinct file name
    final second = await aliceRepo.uploadAvatar(_png, extension: 'png');
    expect(second.avatarUrl, isNot(first.avatarUrl));
    final files = await alice.storage.from('avatars').list(path: alice.auth.currentUser!.id);
    expect(files.map((f) => f.name), [second.avatarUrl!.split('/').last]);

    // Bob can see Alice's profile but cannot write into her avatar folder.
    final seenByBob = await bob.schema('public').from('profiles').select().eq('id', alice.auth.currentUser!.id).single();
    expect(seenByBob['username'], username);
    await expectLater(
      bob.storage.from('avatars').uploadBinary('${alice.auth.currentUser!.id}/evil.png', _png),
      throwsA(isA<StorageException>()),
    );

    final cleared = await aliceRepo.removeAvatar();
    expect(cleared.avatarUrl, isNull);
    expect(await alice.storage.from('avatars').list(path: alice.auth.currentUser!.id), isEmpty);
  }, skip: skip);
}
