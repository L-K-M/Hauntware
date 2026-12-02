import 'package:flutter_test/flutter_test.dart';
import 'package:planchette_app/services/android_workspace_documents.dart';
import 'package:planchette_app/services/document_store.dart';

import 'document_workspace_test.dart' show MemoryDocuments, document;

/// The provider's recovery copies, as a set.
final class _Recoveries implements RecoveryCopies {
  final copies = <String>{};
  final discarded = <String>[];

  @override
  bool isRecoveryCopy(String path) => copies.contains(path);

  @override
  Future<void> discardRecovery(String path) async => discarded.add(path);
}

/// On Android, Open Server…'s managed copies are files the app owns, under
/// its private checkout folder, while every other document is a system
/// document-provider identity: each goes to the store that can handle it.
void main() {
  const root = '/data/user/0/ch.lkmc.planchette/files/workspaces/checkouts';
  const checkout = '$root/server-1/notes.txt';
  const provider = 'content://com.android.providers/document/42';
  late MemoryDocuments files;
  late MemoryDocuments providers;
  late _Recoveries recoveries;
  late AndroidWorkspaceDocuments store;

  setUp(() {
    files = MemoryDocuments();
    providers = MemoryDocuments();
    recoveries = _Recoveries();
    store = AndroidWorkspaceDocuments(
      providers: providers,
      recoveries: recoveries,
      checkoutRoot: root,
      files: files,
    );
  });

  test('a managed copy reads and writes as a file', () async {
    files.files[checkout] = document('notes.txt', 'remote text');

    expect((await store.load(checkout)).text, 'remote text');
    expect(await store.stamp(checkout), isNotNull);
    await store.write(
      path: checkout,
      text: 'edited',
      source: null,
      expectedSha256: 'baseline',
      target: DocumentWriteTarget.managedRemote,
    );

    expect(files.writes.single.path, checkout);
    expect(providers.writes, isEmpty);
  });

  test('a provider document goes to the provider', () async {
    providers.files[provider] = document('42', 'picked text');

    expect((await store.load(provider)).text, 'picked text');
    await store.write(
      path: provider,
      text: 'saved',
      source: null,
      expectedSha256: 'baseline',
    );

    expect(providers.writes.single.path, provider);
    expect(files.writes, isEmpty);
  });

  test('only a path inside the checkout folder is a managed copy', () async {
    // Both stores hold every path, so the answer says which one was asked.
    for (final path in [
      checkout,
      // A sibling folder sharing the name's start, the folder itself, and
      // a path that climbs out of it are the provider's.
      '$root-old/notes.txt',
      root,
      '$root/../catalog/servers.json',
    ]) {
      files.files[path] = document('file', 'file');
      providers.files[path] = document('provider', 'provider');
    }

    expect((await store.load(checkout)).text, 'file');
    for (final path in [
      '$root-old/notes.txt',
      root,
      '$root/../catalog/servers.json',
    ]) {
      expect((await store.load(path)).text, 'provider', reason: path);
    }
  });

  test('recovery copies are the provider\'s', () async {
    recoveries.copies.add('/recovery/1');

    expect(store.isRecoveryCopy('/recovery/1'), isTrue);
    await store.discardRecovery('/recovery/1');
    expect(recoveries.discarded, ['/recovery/1']);
  });
}
