import 'package:path/path.dart' as paths;
import 'package:planchette_core/planchette_core.dart';

import 'document_store.dart';

/// Android's documents with server files beside them: a path under
/// `checkoutRoot`, the private folder where Open Server… keeps the managed
/// copies of remote files, is a file the app owns and goes to the
/// filesystem store, which writes managed copies with their crash-recovery
/// names. Everything else is a system document-provider identity and goes
/// to `providers`, Android's `AndroidDocuments`, which refuses managed
/// writes and paths it did not register; so do its `recoveries`.
final class AndroidWorkspaceDocuments implements DocumentStore, RecoveryCopies {
  AndroidWorkspaceDocuments({
    required this._providers,
    required this._recoveries,
    required String checkoutRoot,
    DocumentStore? files,
  }) : _checkoutRoot = paths.normalize(checkoutRoot),
       _files = files ?? LocalDocumentStore();

  final DocumentStore _providers;
  final RecoveryCopies _recoveries;
  final DocumentStore _files;
  final String _checkoutRoot;

  DocumentStore _for(String path) =>
      paths.isWithin(_checkoutRoot, paths.normalize(path))
      ? _files
      : _providers;

  @override
  Future<TextDocument> load(
    String path, {
    SymlinkPolicy symlinkPolicy = SymlinkPolicy.resolveOnce,
    TextEncoding? encoding,
  }) => _for(path).load(path, symlinkPolicy: symlinkPolicy, encoding: encoding);

  @override
  Future<FileStamp?> stamp(String path) => _for(path).stamp(path);

  @override
  Future<String> canonicalSavePath(String path) =>
      _for(path).canonicalSavePath(path);

  @override
  Future<String?> existingDigest(String path) =>
      _for(path).existingDigest(path);

  @override
  Future<bool> isWriteProtected(String path) =>
      _for(path).isWriteProtected(path);

  @override
  Future<TextDocument> write({
    required String path,
    required String text,
    required TextDocument? source,
    required String? expectedSha256,
    TextDocumentMetadata? metadata,
    DocumentWriteTarget target = DocumentWriteTarget.local,
    int maximumBytes = textDocumentMaximumBytes,
  }) => _for(path).write(
    path: path,
    text: text,
    source: source,
    expectedSha256: expectedSha256,
    metadata: metadata,
    target: target,
    maximumBytes: maximumBytes,
  );

  // Recovery copies are the provider's own: a provider write that failed
  // keeps its original under the app's recovery folder.
  @override
  bool isRecoveryCopy(String path) => _recoveries.isRecoveryCopy(path);

  @override
  Future<void> discardRecovery(String path) =>
      _recoveries.discardRecovery(path);
}
