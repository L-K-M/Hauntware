import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as paths;
import 'package:planchette_editor/planchette_editor.dart';

import '../l10n/app_localizations.dart';
import 'json_file.dart';
import 'save_as_folders.dart';
import 'template_strings.dart';

export 'save_as_folders.dart' show SaveAsFolders;

/// What quitting does with documents that have unsaved changes (A2).
enum UnsavedOnQuit {
  /// Quit without asking, and restore the open windows and their unsaved
  /// changes at the next launch from a journal kept on this device.
  keep,

  /// Ask "Save changes?" for each unsaved document, and keep no journal.
  ask,
}

/// What the user chose, as one immutable value.
///
/// Everything here survives a restart, so it is deliberately small and
/// deliberately tolerant: a settings file that is missing, hand-edited or from a
/// newer version must never stop the app from opening. [fromJson] falls back to
/// the default for anything it cannot make sense of rather than throwing.
final class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.fontSize = defaultFontSize,
    this.indentation = const Indentation.spaces(),
    this.fontFamily,
    this.ligatures = EditorLigatures.on,
    this.recentTextTools = const [],
    this.recentDocuments = const [],
    this.saveOptions = const TextSaveOptions(),
    this.sidebarVisible = true,
    this.sidebarWidth = defaultSidebarWidth,
    this.unsavedOnQuit = UnsavedOnQuit.keep,
    this.saveAsFolders = const SaveAsFolders(),
    this.appLock = false,
    this.checkForUpdates = true,
  });

  /// Bounds a stored size so a bad file cannot make the editor unreadable.
  /// The range is View › Zoom's, shared with the host apps' editors, so
  /// every size it reaches can be stored.
  static const int minimumFontSize = EditorTextSize.minimum;
  static const int maximumFontSize = EditorTextSize.maximum;
  static const int defaultFontSize = EditorTextSize.standard;

  /// A stored indentation width outside this range is not one.
  static const int maximumIndentWidth = 16;

  /// The browser's minimum and default widths. The split view caps the
  /// rendered width to the window, including on a smaller display.
  static const double minimumSidebarWidth = 160;
  static const double defaultSidebarWidth = 300;

  final ThemeMode themeMode;
  final int fontSize;

  /// The indentation for documents that neither use nor mandate one yet, such
  /// as a new document. A file's own indentation, and a format that requires
  /// tabs, still win: this is the editor's `indentationPreference`.
  final Indentation indentation;

  /// A family to try before the editor's own face, as Settings › Text ›
  /// Font or a hand-edited settings file names it ('Fira Code'). Null means
  /// the editor's face.
  final String? fontFamily;

  /// Whether the document's font draws ligatures such as `->`.
  final EditorLigatures ligatures;

  /// The Recent text-tool runs, as [TextToolHistory.encode] wrote them.
  /// Kept opaque: the editor package owns the shape, and entries with a
  /// non-default text option never reach it.
  final List<Object?> recentTextTools;

  /// Files opened or saved on this device, most recent first, for File ›
  /// Open Recent and the empty window. Absolute local paths only, at most
  /// [maximumRecentDocuments]; [withRecentDocument] keeps both rules.
  final List<String> recentDocuments;

  /// How many files Open Recent remembers.
  static const int maximumRecentDocuments = 20;

  /// These settings with [path] first in [recentDocuments], moved there if
  /// it was already listed, and the oldest entry dropped past the limit.
  AppSettings withRecentDocument(String path) => copyWith(
    recentDocuments: [
      path,
      ...recentDocuments.where((listed) => listed != path),
    ].take(maximumRecentDocuments).toList(growable: false),
  );

  /// These settings without [path] in [recentDocuments].
  AppSettings withoutRecentDocument(String path) => copyWith(
    recentDocuments: [
      for (final listed in recentDocuments)
        if (listed != path) listed,
    ],
  );

  /// Opt-in whitespace cleanup. Both choices default off.
  final TextSaveOptions saveOptions;

  /// Whether the folder-workspace browser shows beside the editor. Hiding
  /// it never closes the workspace, so this survives a restart as a mere
  /// layout choice.
  final bool sidebarVisible;

  /// The folder-workspace browser's width as the user last settled it, in
  /// logical pixels. New windows and a relaunch start from it.
  final double sidebarWidth;

  /// Whether quitting keeps unsaved changes for the next launch or asks.
  final UnsavedOnQuit unsavedOnQuit;

  /// Where Save As opens for a document without a folder of its own. Kept
  /// on this device with Open Recent, and cleared with it.
  final SaveAsFolders saveAsFolders;

  /// Whether the app opens behind the app lock and locks again after a
  /// while in the background. Off unless the user turned it on; only
  /// [SettingsController.saveAppLock] changes it, after the lock's own
  /// device authentication.
  final bool appLock;

  /// Whether a launch asks GitHub, once, whether a newer suite release
  /// exists, as the sibling apps do; nothing is downloaded until the user
  /// chooses to update. On unless the user turned it off; only
  /// [SettingsController.saveCheckForUpdates] changes it.
  final bool checkForUpdates;

  AppSettings copyWith({
    ThemeMode? themeMode,
    int? fontSize,
    Indentation? indentation,
    String? Function()? fontFamily,
    EditorLigatures? ligatures,
    List<Object?>? recentTextTools,
    List<String>? recentDocuments,
    TextSaveOptions? saveOptions,
    bool? sidebarVisible,
    double? sidebarWidth,
    UnsavedOnQuit? unsavedOnQuit,
    SaveAsFolders? saveAsFolders,
    bool? appLock,
    bool? checkForUpdates,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    fontSize: fontSize ?? this.fontSize,
    indentation: indentation ?? this.indentation,
    fontFamily: fontFamily == null ? this.fontFamily : fontFamily(),
    ligatures: ligatures ?? this.ligatures,
    recentTextTools: recentTextTools ?? this.recentTextTools,
    recentDocuments: recentDocuments ?? this.recentDocuments,
    saveOptions: saveOptions ?? this.saveOptions,
    sidebarVisible: sidebarVisible ?? this.sidebarVisible,
    sidebarWidth: sidebarWidth ?? this.sidebarWidth,
    unsavedOnQuit: unsavedOnQuit ?? this.unsavedOnQuit,
    saveAsFolders: saveAsFolders ?? this.saveAsFolders,
    appLock: appLock ?? this.appLock,
    checkForUpdates: checkForUpdates ?? this.checkForUpdates,
  );

  Map<String, Object?> toJson() => {
    'themeMode': themeMode.name,
    'fontSize': fontSize,
    'indent': {
      'usesTabs': indentation.style == IndentStyle.tabs,
      'size': indentation.width,
    },
    'trimTrailingWhitespaceOnSave':
        saveOptions.trailingWhitespace == TrailingWhitespacePolicy.trim,
    'ensureFinalNewline': saveOptions.finalNewline == FinalNewlinePolicy.ensure,
    if (fontFamily != null) 'fontFamily': fontFamily,
    'ligatures': ligatures.name,
    if (recentTextTools.isNotEmpty) 'recentTextTools': recentTextTools,
    if (recentDocuments.isNotEmpty) 'recentDocuments': recentDocuments,
    // The defaults need no keys: an older file stays valid unchanged.
    if (!sidebarVisible) 'sidebarVisible': false,
    if (sidebarWidth != defaultSidebarWidth) 'sidebarWidth': sidebarWidth,
    if (unsavedOnQuit != UnsavedOnQuit.keep)
      'unsavedOnQuit': unsavedOnQuit.name,
    if (!saveAsFolders.isEmpty) 'saveAsFolders': saveAsFolders.toJson(),
    if (appLock) 'appLock': true,
    if (!checkForUpdates) 'checkForUpdates': false,
  };

  /// Read a stored document, falling back field by field. One bad value costs
  /// that value, not the whole file.
  static AppSettings fromJson(Map<String, Object?>? json) {
    if (json == null) return const AppSettings();
    const fallback = AppSettings();
    final family = json['fontFamily'];
    return AppSettings(
      themeMode: _themeMode(json['themeMode']) ?? fallback.themeMode,
      fontSize: _fontSize(json['fontSize']) ?? fallback.fontSize,
      indentation: _indentation(json['indent']) ?? fallback.indentation,
      fontFamily: family is String && family.trim().isNotEmpty
          ? family.trim()
          : null,
      ligatures: EditorLigatures.named(json['ligatures']),
      recentTextTools: json['recentTextTools'] is List
          ? List<Object?>.of(json['recentTextTools'] as List)
          : const [],
      recentDocuments: _recentDocuments(json['recentDocuments']),
      saveOptions: _saveOptions(json),
      sidebarVisible: json['sidebarVisible'] is bool
          ? json['sidebarVisible'] as bool
          : fallback.sidebarVisible,
      sidebarWidth:
          _sidebarWidth(json['sidebarWidth']) ?? fallback.sidebarWidth,
      unsavedOnQuit: json['unsavedOnQuit'] == UnsavedOnQuit.ask.name
          ? UnsavedOnQuit.ask
          : fallback.unsavedOnQuit,
      saveAsFolders: SaveAsFolders.fromJson(json['saveAsFolders']),
      appLock: _appLock(json['appLock']),
      // Only a stored `false` turns the check off: an absent key, as in
      // every file written before it existed, or a damaged one reads as
      // on, the default.
      checkForUpdates: json['checkForUpdates'] != false,
    );
  }

  /// An absent key, as in every file written before the lock existed,
  /// reads as off. Any other value than `false` reads as on, so a damaged
  /// value never drops a lock the user turned on.
  static bool _appLock(Object? value) => switch (value) {
    null || false => false,
    _ => true,
  };

  static ThemeMode? _themeMode(Object? value) => switch (value) {
    'system' => ThemeMode.system,
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => null,
  };

  static int? _fontSize(Object? value) =>
      value is int && value >= minimumFontSize && value <= maximumFontSize
      ? value
      : null;

  static Indentation? _indentation(Object? value) {
    if (value is! Map) return null;
    final size = value['size'];
    final usesTabs = value['usesTabs'];
    if (size is! int ||
        size < 1 ||
        size > maximumIndentWidth ||
        usesTabs is! bool) {
      return null;
    }
    return usesTabs ? Indentation.tabs(width: size) : Indentation.spaces(size);
  }

  /// Both flags default off. A missing key, or one that is not a bool,
  /// keeps that flag off rather than failing the whole file.
  static TextSaveOptions _saveOptions(Map<String, Object?> json) {
    final trim = json['trimTrailingWhitespaceOnSave'];
    final newline = json['ensureFinalNewline'];
    return TextSaveOptions(
      trailingWhitespace: trim == true
          ? TrailingWhitespacePolicy.trim
          : TrailingWhitespacePolicy.preserve,
      finalNewline: newline == true
          ? FinalNewlinePolicy.ensure
          : FinalNewlinePolicy.preserve,
    );
  }

  /// Keeps the absolute paths, in order and without repeats, up to the
  /// limit. A relative or non-string entry from a hand edit is dropped:
  /// reopening it would depend on the working directory.
  static List<String> _recentDocuments(Object? value) {
    if (value is! List) return const [];
    final kept = <String>[];
    for (final entry in value) {
      if (entry is! String || !paths.isAbsolute(entry)) continue;
      if (kept.contains(entry)) continue;
      kept.add(entry);
      if (kept.length == maximumRecentDocuments) break;
    }
    return List.unmodifiable(kept);
  }

  static double? _sidebarWidth(Object? value) {
    if (value is! num) return null;
    final width = value.toDouble();
    return width.isFinite && width >= minimumSidebarWidth ? width : null;
  }

  @override
  bool operator ==(Object other) =>
      other is AppSettings &&
      other.themeMode == themeMode &&
      other.fontSize == fontSize &&
      other.indentation == indentation &&
      other.fontFamily == fontFamily &&
      other.ligatures == ligatures &&
      other.saveOptions == saveOptions &&
      other.sidebarVisible == sidebarVisible &&
      other.sidebarWidth == sidebarWidth &&
      other.unsavedOnQuit == unsavedOnQuit &&
      other.saveAsFolders == saveAsFolders &&
      other.appLock == appLock &&
      other.checkForUpdates == checkForUpdates &&
      _listsEqual(other.recentTextTools, recentTextTools) &&
      _listsEqual(other.recentDocuments, recentDocuments);

  /// The list is JSON-shaped (it is what [TextToolHistory.encode] wrote),
  /// so its canonical encoding is the deep comparison.
  static bool _listsEqual(List<Object?> a, List<Object?> b) =>
      jsonEncode(a) == jsonEncode(b);

  // The same canonical encoding [_listsEqual] compares — equal lists must
  // hash equal, and hashing the list's maps directly would not see them.
  @override
  int get hashCode => Object.hash(
    themeMode,
    fontSize,
    indentation,
    fontFamily,
    ligatures,
    saveOptions,
    sidebarVisible,
    sidebarWidth,
    unsavedOnQuit,
    saveAsFolders,
    appLock,
    checkForUpdates,
    jsonEncode(recentTextTools),
    Object.hashAll(recentDocuments),
  );
}

/// Where the user's choices live. Abstract so tests can supply their own.
abstract interface class SettingsStore {
  /// The stored settings, or null when there are none to be had. A file that
  /// cannot be read is absent as far as callers are concerned.
  Future<AppSettings?> load();

  Future<void> save(AppSettings settings);
}

/// A [SettingsStore] that can say what its last [SettingsStore.load] found
/// wrong, such as a damaged file it kept aside.
abstract interface class SettingsLoadReport {
  /// What the load found wrong, or null when it found nothing to report.
  SettingsLoadIssue? get loadIssue;
}

/// A settings file that could not be used, so the defaults took over. The
/// controller words it for the user.
final class SettingsLoadIssue {
  const SettingsLoadIssue({this.keptAs});

  /// Where a damaged file was moved aside, or null when it stayed put.
  final String? keptAs;

  @override
  bool operator ==(Object other) =>
      other is SettingsLoadIssue && other.keptAs == keptAs;

  @override
  int get hashCode => keptAs.hashCode;
}

/// The settings file, wherever the platform says a per-user application keeps
/// one.
final class LocalSettingsStore implements SettingsStore, SettingsLoadReport {
  LocalSettingsStore(this.file, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  @override
  SettingsLoadIssue? get loadIssue => _loadIssue;
  SettingsLoadIssue? _loadIssue;

  /// `settings.json` in the platform's per-user configuration directory. With
  /// no such directory to be found, the settings last for this session only.
  static SettingsStore defaultLocation() =>
      switch (defaultFilePath('settings.json')) {
        final path? => LocalSettingsStore(File(path)),
        null => _SessionSettingsStore(),
      };

  final File file;

  @override
  Future<AppSettings?> load() async {
    // `load` is called from `main()` before `runApp`, so anything it lets
    // escape is the reason the application refuses to open. A file that is
    // missing, unreadable, or not settings at all is worth starting over from
    // rather than refusing to start.
    _loadIssue = null;
    try {
      if (!await file.exists()) return null;
      final Object? decoded;
      try {
        decoded = jsonDecode(await file.readAsString());
      } on FormatException {
        await _keepDamaged();
        return null;
      }
      if (decoded is! Map) {
        await _keepDamaged();
        return null;
      }
      return AppSettings.fromJson(Map<String, Object?>.from(decoded));
    } on Exception {
      // Unreadable rather than damaged (permissions, a locked file, bytes
      // that are not text): say so, but leave the file where it is.
      _loadIssue = const SettingsLoadIssue();
      return null;
    }
  }

  /// Moves a file that is not settings JSON aside as
  /// `settings.json.corrupt-<UTC time>` before the defaults take over, as
  /// the siblings do, so the next save cannot overwrite a hand edit with a
  /// typo in it. Best effort: a file that cannot be moved is left alone, and
  /// the app still opens.
  Future<void> _keepDamaged() async {
    final stamp = _clock()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('.', '');
    final aside = '${file.path}.corrupt-$stamp';
    try {
      await file.rename(aside);
      _loadIssue = SettingsLoadIssue(keptAs: aside);
    } on FileSystemException {
      _loadIssue = const SettingsLoadIssue();
    }
  }

  /// Writes beside the file and renames over it, so a crash mid-write leaves
  /// the previous settings rather than a truncated file that would read as
  /// none at all.
  @override
  Future<void> save(AppSettings settings) =>
      writeJsonFileAtomically(file, settings.toJson());

  /// The per-user application path for [fileName], wherever the platform
  /// says one belongs — `null` when there is no such place. Shared with the
  /// files Planchette keeps beside `settings.json`, like `window_state.json`.
  static String? defaultFilePath(String fileName) {
    final environment = Platform.environment;
    if (Platform.isMacOS) {
      if (environment['HOME'] case final home? when home.isNotEmpty) {
        return '$home/Library/Application Support/Planchette/$fileName';
      }
    }
    if (Platform.isWindows) {
      if (environment['APPDATA'] case final appData? when appData.isNotEmpty) {
        return '$appData\\Planchette\\$fileName';
      }
    }
    // The XDG base directory spec says to ignore a relative value, which
    // would otherwise put the settings under the working directory.
    if (environment['XDG_CONFIG_HOME'] case final config?
        when paths.isAbsolute(config)) {
      return '$config/planchette/$fileName';
    }
    if (environment['HOME'] case final home? when home.isNotEmpty) {
      return '$home/.config/planchette/$fileName';
    }
    return null;
  }
}

/// Settings kept in memory, for a system with nowhere to store them.
final class _SessionSettingsStore implements SettingsStore {
  AppSettings? _settings;

  @override
  Future<AppSettings?> load() async => _settings;

  @override
  Future<void> save(AppSettings settings) async => _settings = settings;
}

/// A setting that had to reach the disk did not; [message] is the
/// worded failure [SettingsController.error] shows too.
final class SettingsNotSavedException implements Exception {
  const SettingsNotSavedException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The live settings, kept saved as they change.
final class SettingsController extends ChangeNotifier {
  SettingsController({
    required this.store,
    AppSettings initial = const AppSettings(),
    AppLocalizations Function()? strings,
  }) : _value = initial,
       _strings = strings ?? templateStrings;

  final SettingsStore store;

  /// The strings [error] is worded in, read when it is made.
  final AppLocalizations Function() _strings;
  AppSettings _value;
  String? _error;

  /// The newest value not yet handed to the store. Never more than one write
  /// is in flight, so a slow store cannot land an older value after a newer
  /// one, and values chosen during a write collapse into the newest, so a
  /// slider dragged through twenty sizes writes two files, not twenty.
  AppSettings? _unsaved;

  /// Completes when the running drain has written everything queued.
  Future<void> _pending = Future<void>.value();
  bool _writing = false;

  AppSettings get value => _value;

  /// Why the last save failed, until one succeeds or [clearError].
  String? get error => _error;

  /// Adopt what was stored, or the defaults when there was nothing usable.
  ///
  /// A store that throws is treated as having nothing, for the same reason
  /// [LocalSettingsStore.load] swallows its own failures: this runs before the
  /// first frame and a settings file must never be able to stop the app.
  Future<void> load() async {
    try {
      _value = await store.load() ?? const AppSettings();
    } on Exception {
      _value = const AppSettings();
    }
    if (store case final SettingsLoadReport report) {
      _error = switch (report.loadIssue) {
        null => null,
        SettingsLoadIssue(keptAs: final path?) =>
          _strings().settingsUnreadableKept(path),
        SettingsLoadIssue() => _strings().settingsUnreadable,
      };
    }
    notifyListeners();
  }

  /// Apply [next] and save it. An identical value does nothing at all, so a
  /// dialog that writes back its starting values costs nothing.
  ///
  /// A failed write is reported through [error] rather than thrown: this is
  /// called from menus and a dialog, and a setting the user just chose is
  /// worth keeping for the session even when the disk said no.
  Future<void> update(AppSettings next) {
    if (next == _value) return Future<void>.value();
    _value = next;
    notifyListeners();
    _unsaved = next;
    // A running drain picks the value up; starting a second one would write
    // concurrently.
    if (!_writing) _pending = _drain();
    return _pending;
  }

  Future<void> _drain() async {
    _writing = true;
    try {
      for (var value = _unsaved; value != null; value = _unsaved) {
        _unsaved = null;
        await _persist(value);
      }
    } finally {
      _writing = false;
    }
  }

  /// Stores [enabled] as the app lock setting and waits until it is on
  /// disk, for the lock's controller: unlike [update], a failed write
  /// throws, and the value in force goes back to what it was, so the
  /// lock never runs in a mode the next launch would not read back.
  Future<void> saveAppLock(bool enabled) async {
    if (_value.appLock == enabled) return;
    await update(_value.copyWith(appLock: enabled));
    // update() shares the running drain; flush() waits for the write
    // that carries this value, or a newer one that carries it too.
    await flush();
    if (_error == null) return;
    _value = _value.copyWith(appLock: !enabled);
    notifyListeners();
    throw SettingsNotSavedException(_error!);
  }

  /// Stores [enabled] as the update check's setting and waits until it is
  /// on disk, for the update check's controller: like [saveAppLock], a
  /// failed write throws, and the value in force goes back to what it was.
  Future<void> saveCheckForUpdates(bool enabled) async {
    if (_value.checkForUpdates == enabled) return;
    await update(_value.copyWith(checkForUpdates: enabled));
    await flush();
    if (_error == null) return;
    _value = _value.copyWith(checkForUpdates: !enabled);
    notifyListeners();
    throw SettingsNotSavedException(_error!);
  }

  /// Wait for every write [update] has started. A test asserts on the store
  /// after this, and a caller can await it before the app exits.
  Future<void> flush() => _pending;

  void clearError() {
    if (_error == null) return;
    _error = null;
    notifyListeners();
  }

  /// Write [value], not whatever the field holds by the time this runs.
  Future<void> _persist(AppSettings value) async {
    try {
      await store.save(value);
      if (_error != null) clearError();
    } on Exception catch (error) {
      final detail = error is FileSystemException
          ? error.osError?.message ?? error.message
          : '$error';
      _error = _strings().settingsSaveFailed(detail);
      notifyListeners();
    }
  }
}
