import 'dart:async';
import 'dart:convert';

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/git/git_service.dart';
import '../../core/git/issue_host.dart';
import '../../data/providers.dart';
import '../project/project_config.dart';
import '../specs/prototype/prototype_thumbnails.dart';
import '../specs/spec_service.dart';
import 'issue_availability.dart';
import 'issue_body.dart' show linkIssueSpecFile;
import 'issue_screens.dart' show GitIssueScreensGit, issueScreensCommitMessage;
import 'issue_state_watcher.dart' show issueStateWatcherProvider;
import 'issue_sync_body.dart';

/// SPEC-116 R11–R15 · the issue follows the spec.
///
/// - A save of a linked spec by the app: with `atualizar-corpo`, the body
///   is rebuilt after 2 minutes without new saves; without it, the header
///   offers "Atualizar a issue" (on demand, the same thing).
/// - A commit that reached the remote touching the spec, its
///   `docs/mockups/spec-NNN/` or the paths of its `## Telas`: new or
///   changed screens replace only the `## Telas` section of the issue
///   (always); after the merge, the links go to the default branch.
/// - A body edited by hand is never overwritten: a comment says what
///   changed.
/// - At most once per minute per spec.

enum IssueSyncTrigger { save, remote, manual }

// --- requirements and the change summary (R14) ------------------------------

final _reqStart = RegExp(
  r'^\s*(?:[-*+]|\d+[.)])\s+(?:\[[ xX]\]\s+)?\**(R\d+)\**\b\s*[·:.\-–—]?\s*(.*)$',
);
final _heading = RegExp(r'^\s*#{1,6}\s');

/// Each requirement of the `## Requisitos` section of [text] with its whole
/// text (its line and the lines under it, up to the next requirement or
/// heading), whitespace collapsed.
Map<String, String> requirementBlocks(String text) {
  final section = SpecDocument.parse(text).section('Requisitos') ?? '';
  final out = <String, String>{};
  String? id;
  final buf = StringBuffer();
  void flush() {
    if (id != null && !out.containsKey(id)) {
      out[id!] = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    }
    id = null;
    buf.clear();
  }

  for (final line in section.split('\n')) {
    final m = _reqStart.firstMatch(line);
    if (m != null) {
      flush();
      id = m.group(1);
      buf.write(m.group(2));
      continue;
    }
    if (_heading.hasMatch(line)) {
      flush();
      continue;
    }
    if (id != null) buf.write(' $line');
  }
  flush();
  return out;
}

/// What changed between two syncs (R14).
@immutable
class IssueChangeSummary {
  const IssueChangeSummary({
    this.added = const [],
    this.changed = const [],
    this.removed = const [],
    this.newScreens = const [],
    this.changedScreens = const [],
  });

  final List<String> added;
  final List<String> changed;
  final List<String> removed;

  /// Repository paths.
  final List<String> newScreens;
  final List<String> changedScreens;

  bool get hasRequirements =>
      added.isNotEmpty || changed.isNotEmpty || removed.isNotEmpty;
  bool get hasScreens => newScreens.isNotEmpty || changedScreens.isNotEmpty;
  bool get isEmpty => !hasRequirements && !hasScreens;

  static String _list(List<String> items) => items.length == 1
      ? items.single
      : '${items.sublist(0, items.length - 1).join(', ')} e ${items.last}';

  static String _ids(List<String> ids, String one, String many) =>
      '${_list(ids)} ${ids.length == 1 ? one : many}';

  /// "1 tela nova", "2 telas trocadas".
  static String screensCount(int n, {required bool isNew}) => isNew
      ? '$n ${n == 1 ? 'tela nova' : 'telas novas'}'
      : '$n ${n == 1 ? 'tela trocada' : 'telas trocadas'}';

  /// "R3 e R5 mudaram, R7 entrou; 2 telas novas".
  String get headline {
    final reqs = [
      if (changed.isNotEmpty) _ids(changed, 'mudou', 'mudaram'),
      if (added.isNotEmpty) _ids(added, 'entrou', 'entraram'),
      if (removed.isNotEmpty) _ids(removed, 'saiu', 'saíram'),
    ].join(', ');
    final screens = [
      if (newScreens.isNotEmpty) screensCount(newScreens.length, isNew: true),
      if (changedScreens.isNotEmpty)
        screensCount(changedScreens.length, isNew: false),
    ].join(', ');
    return [
      if (reqs.isNotEmpty) reqs,
      if (screens.isNotEmpty) screens,
    ].join('; ');
  }
}

int _reqOrder(String id) => int.tryParse(id.substring(1)) ?? 0;

/// The requirements new, changed and removed from [before] to [after].
IssueChangeSummary requirementChanges(
  Map<String, String> before,
  Map<String, String> after, {
  List<String> newScreens = const [],
  List<String> changedScreens = const [],
}) {
  List<String> sorted(Iterable<String> ids) =>
      ids.toList()..sort((a, b) => _reqOrder(a).compareTo(_reqOrder(b)));
  return IssueChangeSummary(
    added: sorted(after.keys.where((k) => !before.containsKey(k))),
    changed: sorted(
      after.keys.where((k) => before.containsKey(k) && before[k] != after[k]),
    ),
    removed: sorted(before.keys.where((k) => !after.containsKey(k))),
    newScreens: newScreens,
    changedScreens: changedScreens,
  );
}

/// The comment of a body the app replaced (R11, R14).
String specUpdatedComment(
  IssueChangeSummary s,
  Map<String, String> reqs, {
  required bool manual,
}) => [
  '**Spec atualizada: ${s.headline}.**',
  [
    for (final id in [...s.changed, ...s.added]) '- $id · ${reqs[id] ?? ''}',
    for (final id in s.removed) '- $id · saiu',
    for (final path in [...s.newScreens, ...s.changedScreens])
      '- ${p.basename(path)}',
  ].join('\n'),
  manual
      ? 'Corpo trocado pelo app ("Atualizar a issue").'
      : 'Corpo trocado pelo app (`atualizar-corpo: true`).',
].where((l) => l.isNotEmpty).join('\n\n');

/// The comment of a body edited by hand, which the app did not replace
/// (R11, P8).
String handEditedComment(IssueChangeSummary s, {String? specUrl}) => [
  '**A spec mudou; o corpo da issue foi editado à mão, então não foi '
      'trocado.**',
  'Mudanças: ${s.headline}.${specUrl == null ? '' : ' [Ver a spec]($specUrl)'}',
].join('\n\n');

/// The comment of the screens that arrived later (R12).
String screensUpdatedComment(
  List<String> newScreens,
  List<String> changedScreens, {
  String? sha,
}) {
  final head = [
    if (newScreens.isNotEmpty)
      '${newScreens.length} ${newScreens.length == 1 ? 'nova' : 'novas'}',
    if (changedScreens.isNotEmpty)
      '${changedScreens.length} '
          '${changedScreens.length == 1 ? 'trocada' : 'trocadas'}',
  ].join(', ');
  return [
    '**Telas atualizadas: $head.**',
    [
      for (final path in newScreens) '- ${p.basename(path)}',
      for (final path in changedScreens) '- ${p.basename(path)} (trocada)',
    ].join('\n'),
    'Só a seção Telas foi trocada.'
        '${sha == null ? '' : ' Commit `${sha.substring(0, sha.length < 7 ? sha.length : 7)}`.'}',
  ].join('\n\n');
}

// --- screens (R10, R12) -----------------------------------------------------

const _screenExts = {'.png', '.jpg', '.jpeg', '.webp', '.html'};

/// `docs/mockups/spec-116` for `SPEC-116`.
String mockupsDirOf(Spec spec) => 'docs/mockups/${spec.code.toLowerCase()}';

/// The repository paths cited by the `## Telas` section of [text] (the spec
/// at [specPath]), in order; empty without the section.
List<String> screensCitedBy(String text, String specPath) {
  final section = SpecDocument.parse(text).section('Telas');
  if (section == null) return const [];
  final out = <String>[];
  for (final m in RegExp(r'\]\(([^)\s]+)\)').allMatches(section)) {
    final link = m.group(1)!;
    if (link.contains('://') || link.startsWith('#')) continue;
    if (!_screenExts.contains(p.extension(link).toLowerCase())) continue;
    final path = p.posix.normalize(
      p.posix.join(p.posix.dirname(specPath), link),
    );
    if (!out.contains(path)) out.add(path);
  }
  return out;
}

/// The screens of the issue among the files of the remote commit
/// ([files], path → blob): the ones cited in `## Telas`, in its order, or
/// the first level of `docs/mockups/spec-NNN/` by name (R10).
List<String> issueScreens(Spec spec, String text, Map<String, String> files) {
  final cited = screensCitedBy(text, spec.path);
  if (cited.isNotEmpty) {
    return [
      for (final c in cited)
        if (files.containsKey(c)) c,
    ];
  }
  final dir = mockupsDirOf(spec);
  return [
    for (final f in files.keys)
      if (p.posix.dirname(f) == dir &&
          _screenExts.contains(p.extension(f).toLowerCase()))
        f,
  ]..sort();
}

// --- what the last sync sent -------------------------------------------------

@immutable
class IssueSyncRecord {
  const IssueSyncRecord({
    this.reqs,
    this.screens = const {},
    this.remoteSha,
    this.linkRef,
    this.lastRun,
    this.pending = false,
    this.openSinceDone,
  });

  /// Requirements by ID at the last body the app sent; null = never.
  final Map<String, String>? reqs;

  /// Screens (path → blob) the issue has.
  final Map<String, String> screens;

  /// The last remote commit seen touching the spec or its screens.
  final String? remoteSha;

  /// The ref of the links: the default branch once switched (R13).
  final String? linkRef;
  final DateTime? lastRun;

  /// The spec changed since the last update (without `atualizar-corpo`):
  /// the header shows "Atualizar a issue".
  final bool pending;

  /// First check that saw the spec concluded and the issue open (R21).
  final DateTime? openSinceDone;

  IssueSyncRecord copyWith({
    Map<String, String>? reqs,
    Map<String, String>? screens,
    String? remoteSha,
    String? linkRef,
    DateTime? lastRun,
    bool? pending,
    DateTime? Function()? openSinceDone,
  }) => IssueSyncRecord(
    reqs: reqs ?? this.reqs,
    screens: screens ?? this.screens,
    remoteSha: remoteSha ?? this.remoteSha,
    linkRef: linkRef ?? this.linkRef,
    lastRun: lastRun ?? this.lastRun,
    pending: pending ?? this.pending,
    openSinceDone: openSinceDone == null ? this.openSinceDone : openSinceDone(),
  );

  String encode() => jsonEncode({
    'reqs': ?reqs,
    if (screens.isNotEmpty) 'screens': screens,
    'remoteSha': ?remoteSha,
    'linkRef': ?linkRef,
    if (lastRun != null) 'lastRun': lastRun!.toUtc().toIso8601String(),
    if (pending) 'pending': true,
    if (openSinceDone != null)
      'openSinceDone': openSinceDone!.toUtc().toIso8601String(),
  });

  static IssueSyncRecord decode(String? raw) {
    if (raw == null || raw.isEmpty) return const IssueSyncRecord();
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      Map<String, String>? map(Object? o) => o is Map
          ? {for (final e in o.entries) '${e.key}': '${e.value}'}
          : null;
      DateTime? at(Object? o) => o is String ? DateTime.tryParse(o) : null;
      return IssueSyncRecord(
        reqs: map(m['reqs']),
        screens: map(m['screens']) ?? const {},
        remoteSha: m['remoteSha'] as String?,
        linkRef: m['linkRef'] as String?,
        lastRun: at(m['lastRun']),
        pending: m['pending'] == true,
        openSinceDone: at(m['openSinceDone']),
      );
    } catch (_) {
      return const IssueSyncRecord();
    }
  }
}

final issueSyncRecordProvider = Provider.family<IssueSyncRecord, int>(
  (ref, specId) => IssueSyncRecord.decode(
    ref.watch(
      appSettingsProvider.select(
        (m) => m[AppSettingKeys.specIssueSync(specId)],
      ),
    ),
  ),
);

// --- the repository, as the sync sees it ------------------------------------

/// The git questions of the sync (a fake one in the tests).
abstract class IssueRepoProbe {
  /// The newest commit of any branch of the remote touching [paths].
  Future<String?> remoteHead(List<String> paths);

  /// Files (path → blob) under [paths] at [sha].
  Future<Map<String, String>> files(String sha, List<String> paths);

  /// The commit that brought [path] to the default branch of the remote,
  /// or null while it is not there (R13).
  Future<String?> onDefaultBranch(String defaultBranch, String path);

  /// The current branch of the workspace.
  Future<String?> currentBranch();
}

class GitIssueRepoProbe implements IssueRepoProbe {
  GitIssueRepoProbe(this._git, {this.remote = 'origin'});

  final GitService _git;
  final String remote;

  @override
  Future<String?> remoteHead(List<String> paths) async {
    final out = await _git.git([
      'log',
      '-1',
      '--format=%H',
      '--remotes=$remote',
      '--',
      ...paths,
    ]);
    final sha = out.trim();
    return sha.isEmpty ? null : sha;
  }

  @override
  Future<Map<String, String>> files(String sha, List<String> paths) async {
    final out = await _git.git(['ls-tree', '-r', sha, '--', ...paths]);
    return {
      for (final l in out.split('\n'))
        if (l.contains('\t') && l.split('\t').first.split(' ').length == 3)
          l.split('\t').last: l.split('\t').first.split(' ')[2],
    };
  }

  @override
  Future<String?> onDefaultBranch(String defaultBranch, String path) async {
    try {
      final out = await _git.git([
        'log',
        '-1',
        '--format=%H',
        '$remote/$defaultBranch',
        '--',
        path,
      ]);
      final sha = out.trim();
      return sha.isEmpty ? null : sha;
    } on GitException {
      return null;
    }
  }

  @override
  Future<String?> currentBranch() => _git.currentBranch();
}

typedef IssueRepoProbeFactory = IssueRepoProbe Function(
  String root,
  String remote,
);

final issueRepoProbeFactoryProvider = Provider<IssueRepoProbeFactory>(
  (ref) =>
      (root, remote) => GitIssueRepoProbe(
        ref.read(gitServiceFactoryProvider)(root),
        remote: remote,
      ),
);

/// Renders the HTML screens [html] (repository paths) of [spec] to
/// `telas/<name>.png`, commits the PNGs on the current branch and pushes it
/// (R10). True when something was pushed; false without a browser or a
/// branch (the HTMLs stay links).
typedef IssueScreenRenderer = Future<bool> Function(
  Workspace ws,
  Spec spec,
  List<String> html,
);

final issueScreenRendererProvider = Provider<IssueScreenRenderer>(
  (ref) => (ws, spec, html) async {
    final git = ref.read(gitServiceFactoryProvider)(ws.path);
    final branch = await git.currentBranch();
    if (branch == null) return false;
    final thumbnails = ref.read(prototypeThumbnailsProvider);
    final rendered = <String>[];
    for (final h in html) {
      final src = p.join(ws.path, h);
      if (!File(src).existsSync()) continue;
      final png = renderedScreenPath(h);
      final ok = await thumbnails.renderTo(src, p.join(ws.path, png));
      if (ok == null) break;
      if (ok) rendered.add(png);
    }
    if (rendered.isEmpty) return false;
    await GitIssueScreensGit(
      git,
      branch: branch,
      trailer: 'Promptorium-Agente: app · ${spec.code} R10',
    ).commitAndPush(rendered, issueScreensCommitMessage(spec.code));
    return true;
  },
);

/// The clock of the sync (a fake one in the tests).
final issueSyncClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

// --- the sync ---------------------------------------------------------------

/// What one run did (for the tests and the toast of "Atualizar a issue").
@immutable
class IssueSyncResult {
  const IssueSyncResult({
    this.skipped,
    this.bodyEdited = false,
    this.comments = const [],
  });

  /// Why nothing ran.
  final String? skipped;
  final bool bodyEdited;
  final List<String> comments;
}

class IssueSync {
  IssueSync(this._ref, {this.runner});

  final Ref _ref;

  /// Replaces the run itself (the tests of the debounce).
  final Future<IssueSyncResult> Function(
    int specId,
    Set<IssueSyncTrigger> triggers,
  )?
  runner;

  /// R15: quiet time before a run, and the minimum gap between two runs.
  static const debounce = Duration(minutes: 2);
  static const minGap = Duration(minutes: 1);

  final _timers = <int, Timer>{};
  final _triggers = <int, Set<IssueSyncTrigger>>{};
  final _lastRun = <int, DateTime>{};
  final _running = <int, Future<IssueSyncResult>>{};

  DateTime _now() => _ref.read(issueSyncClockProvider)();

  /// Whether a run of [specId] waits.
  bool scheduled(int specId) => _timers.containsKey(specId);

  /// Runs [specId] after [debounce] without new calls, and never sooner
  /// than [minGap] after its last run (R15).
  void schedule(int specId, IssueSyncTrigger trigger) {
    (_triggers[specId] ??= {}).add(trigger);
    _timers.remove(specId)?.cancel();
    var delay = debounce;
    final last = _lastRun[specId];
    if (last != null) {
      final wait = last.add(minGap).difference(_now());
      if (wait > delay) delay = wait;
    }
    _timers[specId] = Timer(delay, () {
      _timers.remove(specId);
      final triggers = _triggers.remove(specId) ?? {};
      unawaited(run(specId, triggers));
    });
  }

  /// The app saved [spec] (R11): with `atualizar-corpo` a run is scheduled;
  /// without it, the header offers "Atualizar a issue".
  Future<void> specSaved(Workspace ws, Spec spec) async {
    if (spec.issueNumber == null) return;
    try {
      final config = ProjectConfig.loadSync(ws.path).issues;
      if (config.updateBody) {
        schedule(spec.id, IssueSyncTrigger.save);
      } else {
        final r = _record(spec.id);
        if (!r.pending) await _store(spec.id, r.copyWith(pending: true));
      }
    } catch (e) {
      debugPrint('Sincronização da issue: $e');
    }
  }

  /// Looks for commits that reached the remote touching the linked specs
  /// of [ws] or their screens, and for specs that reached the default
  /// branch (R12, R13); schedules a run for each.
  Future<void> checkRemote(Workspace ws, List<Spec> specs) async {
    try {
      final linked = [
        for (final s in specs)
          if (s.issueNumber != null) s,
      ];
      if (linked.isEmpty) return;
      final (client, a) = await issueClientOf(_ref, ws);
      if (client == null) return;
      final probe = _ref.read(issueRepoProbeFactoryProvider)(
        ws.path,
        a.remote ?? 'origin',
      );
      for (final spec in linked) {
        final r = _record(spec.id);
        final head = await probe.remoteHead(await _paths(ws, spec));
        final moved = head != null && head != r.remoteSha;
        final branch = a.defaultBranch;
        final merged =
            branch != null &&
            r.linkRef != branch &&
            await probe.onDefaultBranch(branch, spec.path) != null;
        if (moved || merged) schedule(spec.id, IssueSyncTrigger.remote);
      }
    } catch (e) {
      debugPrint('Sincronização da issue (remote): $e');
    }
  }

  /// Keeps since when [spec] is concluded with its issue still open, for
  /// the warning "O PR não fechou a issue" a day later (R21).
  Future<void> noteState(Spec spec, IssueStatus s) async {
    final r = _record(spec.id);
    final openAfterDone =
        spec.status == SpecStatus.done &&
        (s.lifecycle == IssueLifecycle.open ||
            s.lifecycle == IssueLifecycle.inReview);
    if (openAfterDone && r.openSinceDone == null) {
      await _store(spec.id, r.copyWith(openSinceDone: () => _now()));
    } else if (!openAfterDone && r.openSinceDone != null) {
      await _store(spec.id, r.copyWith(openSinceDone: () => null));
    }
  }

  /// "Fechar #N" of the warning (R21): closes the issue as completed when
  /// the client can ([IssueCloser]); [unsupported] otherwise.
  Future<({bool closed, bool unsupported, String? error})> closeIssue(
    Workspace ws,
    int number,
  ) async {
    final (client, a) = await issueClientOf(_ref, ws);
    if (client == null) {
      return (closed: false, unsupported: false, error: a.reason);
    }
    if (client is! IssueCloser) {
      return (closed: false, unsupported: true, error: null);
    }
    try {
      await (client as IssueCloser).close(number);
      unawaited(_ref.read(issueStateWatcherProvider).check(ws.id));
      return (closed: true, unsupported: false, error: null);
    } catch (e) {
      return (closed: false, unsupported: false, error: '$e');
    }
  }

  /// "Atualizar a issue" (R11): the same as `atualizar-corpo`, now (or
  /// as soon as a minute passed since the last run, R15).
  Future<IssueSyncResult> updateNow(int specId) async {
    _timers.remove(specId)?.cancel();
    final triggers = {...?_triggers.remove(specId), IssueSyncTrigger.manual};
    final last = _lastRun[specId];
    if (last != null) {
      final wait = last.add(minGap).difference(_now());
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }
    return run(specId, triggers);
  }

  /// Gives the sync the requirements of the body just created, so the
  /// first update can say what changed (T2 calls it after the creation).
  ///
  /// The issue was just made from [text]: the save that wrote `issue: N`
  /// changes nothing on it, so "Atualizar a issue" goes away and no update
  /// waits.
  Future<void> seed(Spec spec, String text, {String? linkRef}) {
    _timers.remove(spec.id)?.cancel();
    _triggers.remove(spec.id);
    return _store(
      spec.id,
      _record(spec.id).copyWith(
        reqs: requirementBlocks(text),
        linkRef: linkRef,
        pending: false,
      ),
    );
  }

  Future<IssueSyncResult> run(int specId, Set<IssueSyncTrigger> triggers) =>
      _running[specId] ??= _run(specId, triggers).whenComplete(() {
        _running.remove(specId);
      });

  IssueSyncRecord _record(int specId) => IssueSyncRecord.decode(
    _ref.read(appSettingsProvider)[AppSettingKeys.specIssueSync(specId)],
  );

  Future<void> _store(int specId, IssueSyncRecord r) => _ref
      .read(appSettingsProvider.notifier)
      .set(AppSettingKeys.specIssueSync(specId), r.encode());

  /// The spec file, `docs/mockups/spec-NNN/` and the paths of `## Telas`.
  Future<List<String>> _paths(Workspace ws, Spec spec) async {
    final text = await _ref.read(specServiceProvider).read(ws, spec) ?? '';
    return {
      spec.path,
      '${mockupsDirOf(spec)}/',
      ...screensCitedBy(text, spec.path),
    }.toList();
  }

  Future<IssueSyncResult> _run(
    int specId,
    Set<IssueSyncTrigger> triggers,
  ) async {
    _lastRun[specId] = _now();
    try {
      return await (runner ?? _sync)(specId, triggers);
    } catch (e) {
      debugPrint('Sincronização da issue: $e');
      return IssueSyncResult(skipped: '$e');
    }
  }

  Future<IssueSyncResult> _sync(
    int specId,
    Set<IssueSyncTrigger> triggers,
  ) async {
    final repo = _ref.read(specsRepoProvider);
    final spec = await repo.getById(specId);
    final n = spec?.issueNumber;
    if (spec == null || n == null) {
      return const IssueSyncResult(skipped: 'sem issue');
    }
    final ws = await _ref
        .read(workspacesRepoProvider)
        .getById(spec.workspaceId);
    if (ws == null) return const IssueSyncResult(skipped: 'sem workspace');
    // R17: two specs with the same issue do not sync until resolved.
    final same = [
      for (final s in await repo.watchByWorkspace(ws.id).first)
        if (s.issueNumber == n) s,
    ];
    if (same.length > 1) {
      return const IssueSyncResult(skipped: 'issue em duas specs');
    }
    final config = ProjectConfig.loadSync(ws.path).issues;
    final (client, a) = await issueClientOf(_ref, ws);
    if (client == null) {
      return IssueSyncResult(skipped: a.reason ?? 'sem hospedagem');
    }
    final text = await _ref.read(specServiceProvider).read(ws, spec);
    if (text == null) return const IssueSyncResult(skipped: 'sem arquivo');
    final record = _record(specId);
    final probe = _ref.read(issueRepoProbeFactoryProvider)(
      ws.path,
      a.remote ?? 'origin',
    );
    final composer = _ref.read(issueBodyComposerProvider);

    final body = (await client.view(n)).body;
    final paths = await _paths(ws, spec);
    final screenPaths = paths.where((x) => x != spec.path).toList();
    var head = await probe.remoteHead(paths);
    var files = head == null
        ? const <String, String>{}
        : await probe.files(head, screenPaths);
    var screens = config.screens
        ? issueScreens(spec, text, files)
        : const <String>[];
    // R10, R12: an HTML screen that reached the remote without its PNG (or
    // changed since) is rendered, committed and pushed first, so the issue
    // shows it as an image pinned to the new SHA.
    var renderedNow = const <String>[];
    if (config.screens && config.commitScreens && head != null) {
      final toRender = [
        for (final s in screens)
          if (p.extension(s).toLowerCase() == '.html' &&
              (!files.containsKey(renderedScreenPath(s)) ||
                  (record.screens[s] != null && record.screens[s] != files[s])))
            s,
      ];
      if (toRender.isNotEmpty) {
        try {
          final pushed = await _ref.read(issueScreenRendererProvider)(
            ws,
            spec,
            toRender,
          );
          if (pushed) {
            renderedNow = toRender;
            head = await probe.remoteHead(paths);
            files = head == null
                ? const <String, String>{}
                : await probe.files(head, screenPaths);
            screens = issueScreens(spec, text, files);
          }
        } catch (e) {
          debugPrint('Telas de ${spec.code} para a issue: $e');
        }
      }
    }
    final defaultBranch = a.defaultBranch;
    final mergeSha = defaultBranch == null
        ? null
        : await probe.onDefaultBranch(defaultBranch, spec.path);
    final branchRef =
        spec.branch ?? await probe.currentBranch() ?? defaultBranch ?? 'main';
    final linkRef = mergeSha != null ? defaultBranch! : branchRef;
    // R7 (T6): the spec file on some branch of the remote; until then
    // `Arquivo:` is plain text.
    final fileOnRemote =
        mergeSha != null || await probe.remoteHead([spec.path]) != null;
    final ctx = IssueBodyContext(
      spec: spec,
      text: text,
      client: client,
      ref: linkRef,
      screens: screens,
      sha: head,
      renderedScreens: {
        for (final f in files.keys)
          if (f.contains('/telas/') && f.endsWith('.png')) f,
      },
      fileOnRemote: fileOnRemote,
    );

    // R12: new = not in the body yet; changed = another blob than sent.
    final newScreens = [
      for (final s in screens)
        if (!body.contains(s)) s,
    ];
    // An HTML that only now got its PNG counts as changed: the link in the
    // issue becomes an image.
    final changedScreens = [
      for (final s in screens)
        if (!newScreens.contains(s) &&
            ((record.screens[s] != null && record.screens[s] != files[s]) ||
                renderedNow.contains(s)))
          s,
    ];
    final reqs = requirementBlocks(text);
    final manual = triggers.contains(IssueSyncTrigger.manual);
    final wantBody =
        manual ||
        (config.updateBody && triggers.contains(IssueSyncTrigger.save));
    final handEdited = issueBodyEditedByHand(body);
    final summary = requirementChanges(
      record.reqs ?? reqs,
      reqs,
      newScreens: newScreens,
      changedScreens: changedScreens,
    );

    var next = body;
    final comments = <String>[];
    var screensDone = false;
    if (wantBody && !handEdited) {
      next = composer.body(ctx);
      screensDone = true;
      if (!summary.isEmpty) {
        comments.add(specUpdatedComment(summary, reqs, manual: manual));
      }
    } else if (wantBody && summary.hasRequirements) {
      comments.add(
        handEditedComment(summary, specUrl: client.blobUrl(linkRef, spec.path)),
      );
    }
    if (!screensDone && config.screens && summary.hasScreens) {
      next = composer.replaceScreens(next, composer.screensSection(ctx));
      comments.add(
        screensUpdatedComment(newScreens, changedScreens, sha: head),
      );
    }
    // R7 (T6): the spec file reached the remote: its plain path becomes the
    // link. Never on a body edited by hand.
    if (fileOnRemote && !handEdited) {
      next = linkIssueSpecFile(
        next,
        path: spec.path,
        client: client,
        ref: linkRef,
      );
    }
    final switchLinks =
        mergeSha != null &&
        defaultBranch != null &&
        record.linkRef != defaultBranch;
    if (switchLinks) {
      next = composer.switchLinks(
        next,
        client: client,
        defaultBranch: defaultBranch,
        mergeSha: mergeSha,
        fromRef: record.linkRef ?? branchRef,
      );
    }
    // A body the app owns keeps a matching hash; one edited by hand keeps
    // its old marker, so it stays "editado à mão".
    if (!handEdited) {
      next = markIssueBody(next, spec.code);
    }
    final edited =
        SpecIssueMarker.strip(next).trim() !=
        SpecIssueMarker.strip(body).trim();
    if (edited) await client.editBody(n, next);
    for (final c in comments) {
      await client.comment(n, c);
    }
    await _store(
      specId,
      record.copyWith(
        reqs: wantBody || record.reqs == null ? reqs : null,
        screens: {
          for (final s in screens)
            if (files[s] != null) s: files[s]!,
        },
        remoteSha: head,
        linkRef: linkRef,
        lastRun: _now(),
        pending: wantBody ? false : null,
      ),
    );
    return IssueSyncResult(bodyEdited: edited, comments: comments);
  }

  void dispose() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
  }
}

final issueSyncProvider = Provider<IssueSync>((ref) {
  final s = IssueSync(ref);
  ref.onDispose(s.dispose);
  return s;
});
