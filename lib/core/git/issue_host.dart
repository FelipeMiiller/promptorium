// SPEC-116 · Contrato compartilhado pelas tarefas da issue ao criar a spec.
//
// T1 implementa [IssueHostClient] para o GitHub (`GhIssues`, pelo `gh`) e o
// GitLab (`GlabIssues`, pelo `glab`) e escolhe o cliente pela hospedagem.
// T2 (Nova spec), T3 (corpo, milestone, labels, telas) e T4 (sincronização e
// estado) só falam com [IssueHostClient] e [IssueStatus].
// Mudar este arquivo exige combinar com as outras tarefas.
import 'package:flutter/foundation.dart';

import 'gh_issues.dart';

export 'gh_issues.dart'
    show
        GhIssue,
        GhIssuePage,
        GhLabel,
        GhRepoInfo,
        IssueAssigneeFilter,
        IssueStateFilter;

/// Where the issues live (R1). Same values as `detectReviewHost`.
enum IssueHostKind {
  github('github', 'GitHub', 'gh'),
  gitlab('gitlab', 'GitLab', 'glab');

  const IssueHostKind(this.key, this.label, this.cli);

  final String key;
  final String label;

  /// The CLI that talks to it.
  final String cli;

  /// PR on GitHub, MR on GitLab.
  String get changeRequest => this == IssueHostKind.github ? 'PR' : 'MR';

  static IssueHostKind? fromKey(String? key) {
    for (final k in values) {
      if (k.key == key) return k;
    }
    return null;
  }
}

/// The detailed state of a linked issue (R18). The app-side states
/// (creating, not created) are not here: they live in the spec header.
enum IssueLifecycle {
  /// Open (also reopened: see [IssueStatus.reopened]).
  open('open', 'aberta'),

  /// Open, with an open PR/MR that carries `Closes #N`.
  inReview('inReview', 'em PR'),

  /// Closed by a merged PR/MR.
  merged('merged', 'mergeado'),

  /// Closed as completed without a PR (by hand or by a commit).
  completed('completed', 'concluída'),

  /// Closed as not planned (GitHub) or with a cancelled label (GitLab).
  cancelled('cancelled', 'cancelada'),

  /// Closed as duplicate.
  duplicate('duplicate', 'duplicada'),

  /// Deleted, transferred or not an issue.
  notFound('notFound', 'não encontrada');

  const IssueLifecycle(this.key, this.label);

  /// Persisted value. Não renomear.
  final String key;
  final String label;

  bool get closed => switch (this) {
    IssueLifecycle.merged ||
    IssueLifecycle.completed ||
    IssueLifecycle.cancelled ||
    IssueLifecycle.duplicate => true,
    _ => false,
  };

  static IssueLifecycle? fromKey(String? key) {
    for (final l in values) {
      if (l.key == key) return l;
    }
    return null;
  }
}

/// What the host says of one linked issue (R18, R19).
@immutable
class IssueStatus {
  const IssueStatus({
    required this.number,
    required this.lifecycle,
    this.reopened = false,
    this.closedAt,
    this.closedBy,
    this.changeRequest,
    this.duplicateOf,
    this.checkedAt,
  });

  const IssueStatus.notFound(this.number, {this.checkedAt})
    : lifecycle = IssueLifecycle.notFound,
      reopened = false,
      closedAt = null,
      closedBy = null,
      changeRequest = null,
      duplicateOf = null;

  final int number;
  final IssueLifecycle lifecycle;

  /// Open again after being closed (tooltip "reaberta em …").
  final bool reopened;
  final DateTime? closedAt;

  /// Login of who closed it, when the host says.
  final String? closedBy;

  /// The PR/MR number: the open one ([IssueLifecycle.inReview]) or the
  /// merged one ([IssueLifecycle.merged]).
  final int? changeRequest;

  /// [IssueLifecycle.duplicate]: the issue it duplicates, when known.
  final int? duplicateOf;

  /// When the host was asked; a failed check keeps the last status (R19).
  final DateTime? checkedAt;

  bool get found => lifecycle != IssueLifecycle.notFound;
  bool get closed => lifecycle.closed;

  @override
  bool operator ==(Object other) =>
      other is IssueStatus &&
      other.number == number &&
      other.lifecycle == lifecycle &&
      other.reopened == reopened &&
      other.closedAt == closedAt &&
      other.closedBy == closedBy &&
      other.changeRequest == changeRequest &&
      other.duplicateOf == duplicateOf;

  @override
  int get hashCode => Object.hash(
    number,
    lifecycle,
    reopened,
    closedAt,
    closedBy,
    changeRequest,
    duplicateOf,
  );
}

/// The issue operations of one repository, on GitHub or GitLab (R1, R2).
/// Every method throws `GhException` (GitHub) or `GlabException` (GitLab),
/// both [IssueHostException].
abstract class IssueHostClient {
  IssueHostKind get kind;

  /// `owner/name` (GitHub) or `group/subgroup/name` (GitLab).
  String get repo;

  /// `https://github.com` or `https://gitlab.example.com`.
  String get webBase;

  /// One page of "Importar issues" (SPEC-074 R3).
  Future<GhIssuePage> list({
    IssueStateFilter state = IssueStateFilter.open,
    List<String> labels = const [],
    String? milestone,
    IssueAssigneeFilter assignee = IssueAssigneeFilter.any,
    String? search,
    int page = 1,
  });

  Future<GhIssue> view(int number);

  /// Creates the issue; returns its number.
  Future<int> create({
    required String title,
    required String body,
    List<String> labels = const [],
    String? milestone,
    String? assignee,
  });

  /// Replaces the body (R11). GitHub: `gh api -X PATCH`; GitLab:
  /// `glab issue update` / `glab api -X PUT`.
  Future<void> editBody(int number, String body);

  /// Adds a new comment; returns its id (R11, R12, R14).
  Future<int> comment(int number, String body);

  /// Creates or edits the one comment carrying [marker] (SPEC-074 R10).
  Future<int> upsertComment(int number, String marker, String body);

  /// The detailed state of every issue in [numbers], in as few calls as the
  /// host allows (R18, R19). [cancelledLabels] only matters on GitLab.
  Future<List<IssueStatus>> statuses(
    Iterable<int> numbers, {
    List<String> cancelledLabels = const [],
  });

  Future<List<GhLabel>> labels();
  Future<List<String>> milestones();
  Future<List<String>> assignees();
  Future<GhRepoInfo> info();

  /// Creates the milestone [title] when missing (R8, P7).
  Future<void> ensureMilestone(String title);

  /// Creates the labels of [names] that the repository lacks (R9).
  Future<void> ensureLabels(Iterable<String> names);

  /// The open or closed issue whose body contains [marker], if any (R17).
  Future<int?> findByMarker(String marker);

  /// Web page of the issue.
  String issueUrl(int number);

  /// Web page of [path] at [ref] (branch or SHA) (R7, R13).
  String blobUrl(String ref, String path);

  /// Raw file URL of [path] at [sha], for images in the body (R10).
  String rawUrl(String sha, String path);
}

/// Base of `GhException` and `GlabException`.
abstract class IssueHostException implements Exception {
  String get message;

  /// The CLI (`gh` / `glab`) is not installed: not found, or the shell
  /// answered 127 (R3).
  bool get cliMissing;
}

/// The hidden marker of a body written by the app (R11, R17):
/// `<!-- promptorium:spec SPEC-116 sha=<hash do corpo> -->`.
@immutable
class SpecIssueMarker {
  const SpecIssueMarker(this.specId, {this.sha});

  final String specId;

  /// Hash of the body the app last wrote (without the marker).
  final String? sha;

  /// What [IssueHostClient.findByMarker] searches for.
  String get searchKey => 'promptorium:spec $specId ';

  String render() =>
      '<!-- promptorium:spec $specId${sha == null ? '' : ' sha=$sha'} -->';

  static final _re = RegExp(
    r'<!--\s*promptorium:spec\s+(\S+)(?:\s+sha=([0-9a-f]+))?\s*-->',
  );

  static SpecIssueMarker? parse(String body) {
    final m = _re.firstMatch(body);
    return m == null ? null : SpecIssueMarker(m.group(1)!, sha: m.group(2));
  }

  /// [body] without the marker line.
  static String strip(String body) =>
      body.replaceAll(RegExp('${_re.pattern}\\n?'), '').trimRight();
}

/// SPEC-116 R21 (T4) · closing an issue as completed ("O PR não fechou a
/// issue. Fechar #N?"). Apart from [IssueHostClient] so the clients of T1
/// stay as they are until they implement it (`gh issue close N --reason
/// completed`, `glab issue close N`); a client without it makes the app
/// open the issue in the browser instead.
abstract interface class IssueCloser {
  Future<void> close(int number);
}
