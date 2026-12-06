import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/git/git_service.dart';
import '../../core/git/glab_cli.dart' show GlabException;
import '../../core/git/issue_host.dart';
import '../../data/providers.dart';
import '../../data/repos/specs_repo.dart';
import '../project/project_config.dart';
import '../specs/spec_service.dart';
import 'issue_availability.dart';
import '../specs/prototype/prototype_thumbnails.dart';
import 'issue_create.dart';
import 'issue_screens.dart';
import 'issue_sync.dart' show issueSyncProvider;

/// SPEC-116 T2 · the issue of a new spec (R5, R6, R16, R17).
///
/// The spec is always saved first. Only then, in the background, the issue
/// is created on GitHub or GitLab and `issue: N` goes into the frontmatter.
/// The creation never makes the spec wait nor fail.

/// The `versao:` of the frontmatter, the milestone of the issue (R8).
String? specVersionOf(SpecDocument doc) {
  final v = doc.frontmatter['versao'];
  final s = v == null ? '' : '$v'.trim();
  return s.isEmpty ? null : s;
}

/// The `tipo:` of the frontmatter, which picks the labels (R9).
String? specTypeOf(SpecDocument doc) {
  final v = doc.frontmatter['tipo'];
  final s = v == null ? '' : '$v'.trim();
  return s.isEmpty ? null : s;
}

/// What the issue of a new spec will carry, for the summary of the Nova
/// spec footer and for the creation itself.
@immutable
class NewSpecIssuePlan {
  const NewSpecIssuePlan({this.milestone, this.labels = const []});

  /// The issues config and the spec's `versao:` / `tipo:`.
  factory NewSpecIssuePlan.of(
    IssuesConfig config, {
    String? version,
    String? type,
  }) => NewSpecIssuePlan(
    milestone: config.milestoneFromVersion ? version : null,
    labels: config.labelsFor(type),
  );

  final String? milestone;
  final List<String> labels;
}

/// Key of the in-flight creations: one per spec file.
String issueCreationKey(Workspace ws, String specCode) =>
    '${ws.path}#$specCode';

/// Creations running now (R17: never two issues for one spec).
final _inFlight = <String, Future<int>>{};

/// Issues created on the host whose `issue: N` could not be written: the
/// next try links them instead of creating another one (R17).
final _unlinked = <String, int>{};

/// Forgets the issues created but not linked (tests).
@visibleForTesting
void resetIssueCreationMemory() {
  _inFlight.clear();
  _unlinked.clear();
}

/// The commit of the spec file for its issue (R7, T6).
String specFileCommitMessage(String specId) =>
    'docs(spec): $specId para a issue';

/// Whether [branch] is the default branch of the repository (or `main` /
/// `master`, or unknown): the app never commits the spec file there.
bool isDefaultBranch(String? branch, String? defaultBranch) =>
    branch == null ||
    branch == defaultBranch ||
    branch == 'main' ||
    branch == 'master';

/// SPEC-116 R7 (T6) · puts the spec file on the remote before its issue is
/// created, so the `Arquivo:` link opens. Returns whether the remote has it.
///
/// - With `commitar-telas` on and off the default branch: commits only the
///   spec file ("docs(spec): SPEC-NNN para a issue") on the current branch
///   and pushes it, as the screens are (R10). Nothing else is committed.
/// - Otherwise (or when the commit or the push fails): true only when the
///   remote branch already has the file. False makes `Arquivo:` plain text;
///   the sync links it once the file reaches the remote.
Future<bool> publishSpecFileForIssue({
  required IssueScreensGit? git,
  required String specPath,
  required String specId,
  required IssuesConfig config,
  String? branch,
  String? defaultBranch,
}) async {
  if (git == null) return false;
  if (config.commitScreens && !isDefaultBranch(branch, defaultBranch)) {
    try {
      await git.commitAndPush([specPath], specFileCommitMessage(specId));
      return true;
    } catch (e) {
      debugPrint('Arquivo de $specId para a issue: $e');
    }
  }
  try {
    final sha = await git.remoteSha();
    return sha != null && await git.existsAt(sha, specPath);
  } catch (_) {
    return false;
  }
}

/// The commit of the `issue: N` line, right after the issue (R7, T6).
String specIssueLineCommitMessage(String specId, int number) =>
    'docs(spec): $specId liga a issue #$number';

/// SPEC-116 R7 (T6) · after `issue: N` is written, commits and pushes the
/// spec file again when [publishSpecFileForIssue] committed it (same
/// conditions), so the branch is not left with the spec modified. Only the
/// spec file; a failure only leaves the line uncommitted, as before.
Future<void> commitSpecIssueLine({
  required IssueScreensGit? git,
  required String specPath,
  required String specId,
  required int number,
  required IssuesConfig config,
  String? branch,
  String? defaultBranch,
}) async {
  if (git == null) return;
  if (!config.commitScreens || isDefaultBranch(branch, defaultBranch)) return;
  try {
    await git.commitAndPush([
      specPath,
    ], specIssueLineCommitMessage(specId, number));
  } catch (e) {
    debugPrint('issue: $number de $specId sem commit: $e');
  }
}

/// Creates the issue of [spec] and only then writes `issue: N` (R6).
///
/// - Right before creating, the file is read again: a spec that already has
///   `issue:` is not touched, and its number is returned (R17).
/// - Two calls for the same spec at the same time share one creation.
/// - [lookup] (a retry): the issue carrying the marker of the spec is looked
///   for first and linked when it exists, so a creation that worked on the
///   host but could not write `issue: N` never opens a second issue.
///
/// Throws [SpecException] when the file is gone and the host exceptions
/// when the host fails; the spec is then left without `issue:`.
Future<int> createIssueForNewSpec({
  required IssueHostClient client,
  required SpecService service,
  required SpecsRepo repo,
  required Workspace ws,
  required Spec spec,
  required IssuesConfig config,
  bool lookup = false,
  String? ref,
  Future<String?> Function(String specText)? screens,
  bool fileLinked = true,
  IssueDraft? draft,
  String? assignee,
}) {
  final key = issueCreationKey(ws, spec.code);
  final running = _inFlight[key];
  if (running != null) return running;
  final future = _create(
    key: key,
    client: client,
    service: service,
    repo: repo,
    ws: ws,
    spec: spec,
    config: config,
    lookup: lookup,
    ref: ref,
    screens: screens,
    fileLinked: fileLinked,
    given: draft,
    assignee: assignee,
  );
  _inFlight[key] = future;
  return future.whenComplete(() => _inFlight.remove(key));
}

Future<int> _create({
  required String key,
  required IssueHostClient client,
  required SpecService service,
  required SpecsRepo repo,
  required Workspace ws,
  required Spec spec,
  required IssuesConfig config,
  required bool lookup,
  String? ref,
  Future<String?> Function(String specText)? screens,
  bool fileLinked = true,
  IssueDraft? given,
  String? assignee,
}) async {
  Future<SpecDocument> read() async {
    final text = await service.read(ws, spec);
    if (text == null) {
      throw SpecException(
        'O arquivo de ${spec.code} sumiu; a issue não foi criada.',
      );
    }
    return SpecDocument.parse(text);
  }

  var doc = await read();
  final linked = doc.issue;
  if (linked != null) return linked;

  int? number = _unlinked[key];
  if (number == null && lookup) {
    number = await client.findByMarker(SpecIssueMarker(spec.code).searchKey);
  }
  if (number == null && given != null) {
    // "Criar issue" (SPEC-074, T6): the draft of the dialog, as edited.
    await ensureDraftMetadata(client, given);
    doc = await read();
    final now = doc.issue;
    if (now != null) return now;
    number = await client.create(
      title: given.title,
      body: given.body,
      labels: given.labels,
      milestone: given.milestone,
      assignee: assignee,
    );
  }
  if (number == null) {
    final plan = NewSpecIssuePlan.of(
      config,
      version: specVersionOf(doc),
      type: specTypeOf(doc),
    );
    if (plan.milestone != null) await client.ensureMilestone(plan.milestone!);
    if (plan.labels.isNotEmpty) await client.ensureLabels(plan.labels);
    // R17: the last look before creating.
    doc = await read();
    final now = doc.issue;
    if (now != null) return now;
    // R7, R10: the body in the project's format, with the screens that
    // already exist; a failure of the screens never blocks the issue.
    String? telas;
    if (screens != null && config.screens) {
      try {
        telas = await screens(doc.text);
      } catch (e) {
        debugPrint('Telas de ${spec.code}: $e');
      }
    }
    final draft = buildIssueDraft(
      specText: doc.text,
      specPath: spec.path,
      client: client,
      ref: ref ?? 'HEAD',
      screens: telas,
      config: config,
      linkFile: fileLinked,
    );
    number = await client.create(
      title: draft.title,
      body: draft.body,
      labels: plan.labels,
      milestone: plan.milestone,
      assignee: assignee,
    );
  }
  _unlinked[key] = number;
  try {
    final text = await service.read(ws, spec);
    if (text == null) {
      throw SpecException(
        'A issue #$number foi criada, mas o arquivo de ${spec.code} sumiu: '
        'escreva issue: $number no cabeçalho da spec.',
      );
    }
    final current = SpecDocument.parse(text);
    if (current.issue == null) {
      final saved = await service.save(ws, spec, current.withIssue(number));
      await repo.update(
        saved.id,
        const SpecsCompanion(issueState: Value(IssueState.open)),
      );
    }
  } on SpecException {
    rethrow;
  } catch (e) {
    throw SpecException(
      'A issue #$number foi criada, mas não deu para gravar issue: $number '
      'em ${spec.code}: $e',
    );
  }
  _unlinked.remove(key);
  return number;
}

// --- estado no app ------------------------------------------------------------

enum IssueCreationPhase { creating, failed }

/// The app-side state of the issue of one spec (R6, R18): creating or not
/// created, with the error.
@immutable
class IssueCreationState {
  const IssueCreationState.creating(this.host)
    : phase = IssueCreationPhase.creating,
      error = null;

  const IssueCreationState.failed(this.host, String this.error)
    : phase = IssueCreationPhase.failed;

  final IssueCreationPhase phase;

  /// "GitHub" or "GitLab".
  final String host;
  final String? error;

  bool get creating => phase == IssueCreationPhase.creating;
}

/// The creations of this run of the app, by spec id. Nothing is persisted:
/// a spec without `issue:` keeps "Criar issue" in its header.
class IssueCreationController extends Notifier<Map<int, IssueCreationState>> {
  @override
  Map<int, IssueCreationState> build() => const {};

  void _set(int id, IssueCreationState? s) {
    final next = {...state};
    if (s == null) {
      next.remove(id);
    } else {
      next[id] = s;
    }
    state = next;
  }

  /// Creates the issue of [spec] in the background.
  ///
  /// [retry] ("Tentar de novo"): looks for the issue by the marker first and
  /// shows why when the host is not there. Without [retry] (a new spec), no
  /// host means no issue and no warning: the footer already said so (R3).
  Future<int?> start(Workspace ws, Spec spec, {bool retry = false}) async {
    // R17: taken before any await, so two calls at once (a double click on
    // "Tentar de novo", the Nova spec and a retry) run one creation.
    if (_starting.contains(spec.id) || (state[spec.id]?.creating ?? false)) {
      return null;
    }
    _starting.add(spec.id);
    try {
      return await _start(ws, spec, retry: retry);
    } finally {
      _starting.remove(spec.id);
    }
  }

  /// Specs whose [start] is running (set synchronously, R17).
  final _starting = <int>{};

  Future<int?> _start(Workspace ws, Spec spec, {required bool retry}) async {
    final (client, availability) = await issueClientOf(ref, ws);
    final host = client?.kind.label ?? availability.host?.label ?? 'GitHub';
    if (client == null) {
      _set(
        spec.id,
        retry
            ? IssueCreationState.failed(
                host,
                availability.reason ?? 'Issues indisponíveis.',
              )
            : null,
      );
      return null;
    }
    _set(spec.id, IssueCreationState.creating(host));
    try {
      final config = await ref.read(projectConfigProvider(ws.path).future);
      final git = ref.read(gitServiceFactoryProvider)(ws.path);
      String? branch;
      try {
        branch = await git.currentBranch();
      } catch (_) {
        branch = null;
      }
      final specBranch = branch;
      final remote = availability.remote ?? 'origin';
      // R7 (T6): the spec file on the remote first, so `Arquivo:` opens.
      final specGit = specBranch == null
          ? null
          : GitIssueScreensGit(
              git,
              branch: specBranch,
              remote: remote,
              trailer: 'Promptorium-Agente: app · ${spec.code} R7',
            );
      final fileLinked = await publishSpecFileForIssue(
        git: specGit,
        specPath: spec.path,
        specId: spec.code,
        config: config.issues,
        branch: specBranch,
        defaultBranch: availability.defaultBranch,
      );
      final n = await createIssueForNewSpec(
        client: client,
        service: ref.read(specServiceProvider),
        repo: ref.read(specsRepoProvider),
        ws: ws,
        spec: spec,
        config: config.issues,
        lookup: retry,
        ref: specBranch,
        fileLinked: fileLinked,
        screens: specBranch == null
            ? null
            : (text) async {
                final dir = Directory(
                  p.join(ws.path, 'docs', 'mockups', spec.code.toLowerCase()),
                );
                if (!dir.existsSync()) return null;
                final result =
                    await IssueScreens(
                      thumbnails: ref.read(prototypeThumbnailsProvider),
                      git: GitIssueScreensGit(
                        git,
                        branch: specBranch,
                        remote: remote,
                        trailer: 'Promptorium-Agente: app · ${spec.code} R10',
                      ),
                    ).build(
                      repoRoot: ws.path,
                      specPath: spec.path,
                      specText: text,
                      client: client,
                      config: config.issues,
                    );
                return result.section;
              },
      );
      _set(spec.id, null);
      // R7 (T6): the `issue: N` line goes to the remote too.
      await commitSpecIssueLine(
        git: specGit,
        specPath: spec.path,
        specId: spec.code,
        number: n,
        config: config.issues,
        branch: specBranch,
        defaultBranch: availability.defaultBranch,
      );
      // SPEC-116 R14: the baseline of the first "Spec atualizada".
      try {
        final text = await ref.read(specServiceProvider).read(ws, spec);
        if (text != null) {
          await ref
              .read(issueSyncProvider)
              .seed(spec, text, linkRef: specBranch);
        }
      } catch (e) {
        debugPrint('Base da sincronização de ${spec.code}: $e');
      }
      return n;
    } catch (e) {
      debugPrint('Issue de ${spec.code}: $e');
      // The CLI went away since the last check: the diagnosis says so too.
      if (e is IssueHostException && e.cliMissing) {
        ref.invalidate(issueAvailabilityProvider(ws.path));
      }
      _set(spec.id, IssueCreationState.failed(host, issueErrorMessage(e)));
      return null;
    }
  }

  /// Forgets the failure of [specId] (the spec got its `issue:` by hand).
  void dismiss(int specId) => _set(specId, null);
}

/// The message of a failed creation and, below it, what the CLI said
/// (`gh`/`glab` stderr): the header shows the first line, "Ver o erro" all
/// of it (R6). A CLI that is not installed says so (R3, T6), with the same
/// words as the diagnosis.
String issueErrorMessage(Object e) {
  if (e is! IssueHostException) return '$e';
  if (e.cliMissing) {
    final cli = e is GlabException ? 'glab' : 'gh';
    final host = e is GlabException ? 'GitLab' : 'GitHub';
    return 'O $host CLI ($cli) não está instalado. Instale o $cli e tente de '
        'novo.';
  }
  final full = '$e';
  final detail = full.startsWith(e.message)
      ? full.substring(e.message.length).replaceFirst(RegExp(r'^:\s*'), '')
      : full;
  return detail.trim().isEmpty ? e.message : '${e.message}\n${detail.trim()}';
}

final issueCreationProvider =
    NotifierProvider<IssueCreationController, Map<int, IssueCreationState>>(
      IssueCreationController.new,
    );

// --- escolha da Nova spec -----------------------------------------------------

/// App setting with the last choice of the Nova spec box, per workspace
/// (`1` / `0`; R5).
String newSpecIssueChoiceKey(int workspaceId) =>
    'issues.criarNaNovaSpec.$workspaceId';

/// Whether the box of the Nova spec is checked for [workspaceId]: checked
/// until the person unchecks it once (R5).
bool newSpecIssueChoice(Map<String, String> settings, int workspaceId) =>
    settings[newSpecIssueChoiceKey(workspaceId)] != '0';

/// Whether a spec just created gets an issue: by the project's mode and, in
/// `perguntar`, the box (R4, R5). A spec that already has `issue:` (an
/// imported or refined one) and a VIBE never get one (R16).
bool wantsIssueForNewSpec(
  IssueCreateMode mode, {
  required bool checked,
  required Spec spec,
}) {
  if (spec.issueNumber != null || spec.kind != SpecKind.spec) return false;
  return switch (mode) {
    IssueCreateMode.automatic => true,
    IssueCreateMode.ask => checked,
    IssueCreateMode.off => false,
  };
}

/// Called by every path that creates a spec, right after it is saved
/// (Nova spec from an idea, from a print, or blank; R5): starts the issue
/// in the background when the project asks for it. Never waits for it.
void startIssueForNewSpec(WidgetRef ref, Workspace ws, Spec spec) {
  final config = ProjectConfig.loadSync(ws.path).issues;
  final checked = newSpecIssueChoice(ref.read(appSettingsProvider), ws.id);
  if (!wantsIssueForNewSpec(
    config.createOnNewSpec,
    checked: checked,
    spec: spec,
  )) {
    return;
  }
  unawaited(ref.read(issueCreationProvider.notifier).start(ws, spec));
}

// --- uma spec, uma issue ------------------------------------------------------

/// The specs of [specs] that share an `issue: N` with another one (R17), by
/// issue number. Sync (R11–R15) must not run for any of them.
Map<int, List<Spec>> duplicateIssueSpecs(Iterable<Spec> specs) {
  final by = <int, List<Spec>>{};
  for (final s in specs) {
    final n = s.issueNumber;
    if (n == null || s.status == SpecStatus.archived) continue;
    (by[n] ??= []).add(s);
  }
  by.removeWhere((_, l) => l.length < 2);
  return by;
}
