import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:ghost_keystore/app_lock.dart';
import 'package:seance_core/seance_core.dart';

/// Thrown when the OS keystore reports no master key but an encrypted vault is
/// already on disk.
///
/// The two situations are indistinguishable from the keystore alone — a first
/// run and a keystore that will not hand the key over both read as "nothing
/// there" — and the difference is total: minting a fresh key in the second
/// case makes every stored password and private key permanently
/// undecryptable. So the vault itself is the tiebreaker, and this refuses to
/// start rather than guess.
///
/// On macOS, missing items return no value; permission and interaction
/// errors reach the locked-vault retry path instead. The plugin can also
/// return no value for an unusable payload, so null alone does not prove
/// why the key is unavailable.
class MasterKeyUnavailableException implements Exception {
  const MasterKeyUnavailableException();

  @override
  String toString() =>
      'The vault master key could not be read from the system keystore, but '
      'an encrypted vault already exists. Séance stopped rather than create a '
      'new key, which would make your saved passwords and private keys '
      'unreadable. The keystore returned no master key. Restore the matching '
      'key from a backup of your system credential store before reopening '
      'this vault.';
}

/// Thrown when the OS keystore holds a master key entry that is not a
/// base64-encoded 32-byte key while an encrypted vault is on disk.
///
/// It is the same refusal as its supertype, so every caller that stops on a
/// missing key stops on this too: the entry cannot open the vault, a retry
/// will not repair it, and replacing it would strand every saved secret. The
/// entry is left as found.
class MasterKeyDamagedException extends MasterKeyUnavailableException {
  const MasterKeyDamagedException();

  @override
  String toString() =>
      'The vault master key in the system keystore is damaged: it is not a '
      '32-byte key, so it cannot open the encrypted vault. Séance stopped '
      'rather than replace it, which would make your saved passwords and '
      'private keys unreadable. Restore the matching key from a backup of '
      'your system credential store before reopening this vault.';
}

/// The OS keystore could not be read or written — on Linux that is usually a
/// locked login keyring (auto-login leaves it locked) or a desktop without a
/// Secret Service daemon (gnome-keyring/KWallet) at all. [message] is
/// user-facing.
class KeystoreException implements Exception {
  final String message;
  const KeystoreException(this.message);
  @override
  String toString() => message;
}

/// The vault has no key this session because the OS keystore is unavailable,
/// so secrets can neither be read nor stored until it comes back.
class VaultLockedException implements Exception {
  final String message;
  const VaultLockedException([
    this.message =
        'Saved secrets are unavailable: the OS keyring is locked '
        'or missing. Unlock the login keyring (or install gnome-keyring), '
        'then retry.',
  ]);
  @override
  String toString() => message;
}

/// Whether the OS keystore is reachable right now. Tracked on every access so
/// the app can say "secrets unavailable" and offer a retry instead of dying
/// at bootstrap (the original `KeyringLocked` hard-fail).
enum KeystoreStatus { unknown, available, unavailable }

/// Obtains the 32-byte vault master key using the layered model from the
/// proposal:
///   1. a random key stored in the OS keystore (macOS/iOS Keychain, Windows
///      Credential Manager, Android Keystore, Linux Secret Service), or
///   2. a passphrase-derived key (Argon2id) as the fallback for headless Linux
///      or a lost keystore entry — which is also the sync E2E key.
class MasterKeyManager {
  final FlutterSecureStorage _storage;
  AppLock? _appLock;
  static const _keyName = 'seance.vault.masterKey.v1';

  /// The vault seals with AES-256-GCM, so its key is exactly 32 bytes.
  static const _keyLength = 32;

  /// Last observed keystore health. The bootstrap toast keys off this.
  KeystoreStatus keystoreStatus = KeystoreStatus.unknown;

  /// One-line description of the most recent keystore failure
  /// (e.g. `KeyringLocked`) for display in the retry toast.
  String? lastKeystoreError;

  MasterKeyManager([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // macOS: use the legacy login keychain, not the iOS-style
            // data-protection keychain. The latter requires a
            // keychain-access-groups entitlement — a *restricted*
            // entitlement that macOS only honors for team-signed builds, so
            // an ad-hoc "sign to run locally" app either throws -34018 at
            // the first read (entitlement absent) or refuses to launch at
            // all (entitlement present but unvalidated).
            mOptions: MacOsOptions(usesDataProtectionKeychain: false),
            // Android: the plugin's default deletes the entry on any read
            // error, so one transient Keystore failure would erase the
            // master key. Report the failure and let the caller retry.
            aOptions: AndroidOptions(resetOnError: false),
          );

  /// Installed by the app host. Auth errors stay outside tolerant OS reads.
  void protectCredentialReads(AppLock appLock) => _appLock = appLock;

  void _markAvailable() {
    keystoreStatus = KeystoreStatus.available;
    lastKeystoreError = null;
  }

  void _markUnavailable(Object e) {
    keystoreStatus = KeystoreStatus.unavailable;
    lastKeystoreError = _describe(e);
  }

  /// A compact description of a keystore failure. flutter_secure_storage on
  /// Linux reports libsecret errors as PlatformException(code: message:), so
  /// for the common case ("KeyringLocked"/"KeyringLocked") the code alone is
  /// the whole story.
  static String _describe(Object e) {
    if (e is PlatformException) {
      final msg = e.message;
      return msg != null && msg != e.code ? '${e.code} — $msg' : e.code;
    }
    return e.toString();
  }

  /// Load the device master key from the OS keystore, creating one on first
  /// run. Returns null when the keystore is unavailable right now —
  /// [keystoreStatus]/[lastKeystoreError] say why. Deliberately does NOT
  /// fabricate an ephemeral key: anything encrypted with a key that dies with
  /// the process would be silently orphaned on the next launch, which is a
  /// far worse failure than "secrets are temporarily unavailable".
  ///
  /// [hasExistingVault] is what makes "first run" distinguishable from "the
  /// keystore said no": when an encrypted vault is already on disk, a keystore
  /// that *answers* — reads fine, holds nothing — is one that will not hand
  /// the key over, and minting a fresh one makes every stored password and
  /// private key permanently undecryptable. The probe then throws
  /// [MasterKeyUnavailableException] rather than guess. A read that throws
  /// instead is a keystore that cannot answer at all — the locked-vault null
  /// above, not a refusal: nothing is minted either way.
  ///
  /// An entry that is not a base64-encoded 32-byte key is damaged, which no
  /// retry repairs: with a vault on disk the probe throws
  /// [MasterKeyDamagedException] and leaves the entry alone; without one
  /// nothing was sealed with it, so it is replaced like a missing key.
  ///
  /// Required, not defaulted: a caller that forgot it would mint over the
  /// vault it did not mention, the one mistake that cannot be taken back.
  Future<List<int>?> probeKeystore({required bool hasExistingVault}) async {
    final String? existing;
    try {
      existing = await _storage.read(key: _keyName);
    } catch (e) {
      _markUnavailable(e);
      return null;
    }
    // The keystore answered: reachable, whatever it holds.
    _markAvailable();
    // An empty entry decodes to no bytes: no key, as an absent one.
    if (existing != null && existing.isNotEmpty) {
      final key = _decodeKey(existing);
      if (key != null) return key;
      if (hasExistingVault) throw const MasterKeyDamagedException();
    } else if (hasExistingVault) {
      throw const MasterKeyUnavailableException();
    }
    try {
      final key = secureRandomBytes(_keyLength);
      await _storage.write(key: _keyName, value: base64.encode(key));
      _markAvailable();
      return key;
    } catch (e) {
      _markUnavailable(e);
      return null;
    }
  }

  /// The master key the OS keystore actually holds right now, or null when it
  /// holds none, cannot be read, or holds something that is not a key.
  ///
  /// Unlike [probeKeystore] this never *creates* one, which is what makes it
  /// usable as a witness: a failed [setKeystoreKey] needs to know which key
  /// survived, and a probe that mints a fresh key when it finds none would
  /// answer with a key nothing has ever sealed anything with. Every failure
  /// reads as null — "cannot tell" — which callers must treat as the
  /// conservative case rather than as "empty".
  ///
  /// Deliberately the one read here that reports *nothing* about keystore
  /// health. It is called from inside a catch handling a keystore failure
  /// that has already recorded its own diagnosis, and [_markAvailable] clears
  /// [lastKeystoreError]: a witness that marked would erase the
  /// `KeyringLocked` the write just recorded — the very thing the retry
  /// affordance keys off — because a *read* happened to work a moment later.
  /// Marking unavailable is no better: a row that will not base64-decode is a
  /// data problem, not an outage, and would be reported to every other
  /// consumer as one.
  Future<List<int>?> readKeystoreKey() async {
    try {
      final existing = await _storage.read(key: _keyName);
      // An empty entry decodes to no bytes, which is no key either.
      if (existing == null || existing.isEmpty) return null;
      return _decodeKey(existing);
    } catch (_) {
      return null;
    }
  }

  /// The key a stored entry encodes, or null when it is not base64 of
  /// exactly [_keyLength] bytes.
  static List<int>? _decodeKey(String stored) {
    final List<int> key;
    try {
      key = base64.decode(stored);
    } on FormatException {
      return null;
    }
    return key.length == _keyLength ? key : null;
  }

  /// Whether a master key is stored. Tolerant like [getApiKey]: a keystore
  /// that throws reads as "no key", not as a crash.
  Future<bool> hasKeystoreKey() async {
    try {
      final v = await _storage.read(key: _keyName);
      _markAvailable();
      return v != null;
    } catch (e) {
      _markUnavailable(e);
      return false;
    }
  }

  /// Replace the stored master key (used when sync enrolment switches the
  /// vault to the passphrase-derived key that is shared across devices).
  Future<void> setKeystoreKey(List<int> key) =>
      _write(_keyName, base64.encode(key), what: 'the vault master key');

  /// Store an API key (LLM provider) in the OS keystore under [name]. Never
  /// synced. Throws [KeystoreException] when the keystore is unavailable —
  /// a caller saving user input must be able to say the save failed.
  Future<void> putApiKey(String name, String value) =>
      _write('seance.apikey.$name', value, what: 'the $name key');

  /// Remove an API key: the sync session at sign-out, or a key rolled back
  /// when a later keychain write of a multi-key settings save fails, so sync
  /// never observes half of that save.
  Future<void> deleteApiKey(String name) async {
    try {
      await _storage.delete(key: 'seance.apikey.$name');
      _markAvailable();
    } catch (e) {
      _markUnavailable(e);
      throw KeystoreException(
        'Could not restore the $name key in the OS keyring (${_describe(e)}). '
        'Unlock the login keyring or install gnome-keyring, then try again.',
      );
    }
  }

  Future<void> _write(String key, String value, {required String what}) async {
    try {
      await _storage.write(key: key, value: value);
      _markAvailable();
    } catch (e) {
      _markUnavailable(e);
      throw KeystoreException(
        'Could not save $what to the OS keyring (${_describe(e)}). Unlock '
        'the login keyring or install gnome-keyring, then try again.',
      );
    }
  }

  /// Reads never crash the app on a locked/unavailable keystore; they behave
  /// as "not set" (and update [keystoreStatus] for the UI's retry affordance).
  Future<String?> getApiKey(String name) {
    final lock = _appLock;
    if (lock == null) return _readApiKey(name);
    return lock.read(() => _readApiKey(name));
  }

  /// Read the value a settings transaction may need to restore. Unlike the
  /// tolerant consumer read above, an unavailable keyring is an error: null
  /// must mean "absent" before rollback is allowed to delete the entry.
  Future<String?> readApiKeyForUpdate(String name) {
    final lock = _appLock;
    if (lock == null) return _readApiKeyForUpdate(name);
    return lock.read(() => _readApiKeyForUpdate(name));
  }

  Future<String?> _readApiKeyForUpdate(String name) async {
    try {
      final value = await _storage.read(key: 'seance.apikey.$name');
      _markAvailable();
      return value;
    } catch (e) {
      _markUnavailable(e);
      throw KeystoreException(
        'Could not read the $name key from the OS keyring (${_describe(e)}). '
        'Unlock the login keyring or install gnome-keyring, then try again.',
      );
    }
  }

  Future<String?> _readApiKey(String name) async {
    try {
      final v = await _storage.read(key: 'seance.apikey.$name');
      _markAvailable();
      return v;
    } catch (e) {
      _markUnavailable(e);
      return null;
    }
  }
}
