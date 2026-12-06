import '../../core/git/issue_host.dart';
import '../../data/db/app_database.dart';
import '../specs/spec_file.dart' show specStatusLabel;
import 'issue_status_cache.dart';

/// SPEC-116 R21 · the spec and its issue do not match. Nothing moves by
/// itself: the spec shows a warning and the person decides.
enum IssueDivergenceKind {
  /// Cancelled with the spec still in progress: "Arquivar a spec?".
  cancelled,

  /// Duplicate with the spec still in progress: "Arquivar a spec?".
  duplicate,

  /// The spec concluded and the issue still open a day later: "Fechar #N?".
  notClosedByPr,

  /// Closed as completed without a PR while the spec has none.
  closedOutside,
}

class IssueDivergence {
  const IssueDivergence({
    required this.kind,
    required this.number,
    required this.title,
    required this.detail,
    required this.dismissKey,
  });

  final IssueDivergenceKind kind;
  final int number;
  final String title;
  final String detail;

  /// What "Manter" stores: the same state never warns again.
  final String dismissKey;
}

String _day(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

/// A spec in progress: not concluded nor archived.
bool _inProgress(Spec spec) =>
    spec.status != SpecStatus.done && spec.status != SpecStatus.archived;

/// The warning of [spec] for the state of its issue, or null when they
/// match. [openSinceDone]: since when the spec is concluded with the issue
/// open (kept by the sync).
IssueDivergence? issueDivergenceOf(
  Spec spec,
  CachedIssueStatus? cached, {
  required DateTime now,
  DateTime? openSinceDone,
}) {
  final n = spec.issueNumber;
  if (n == null || cached == null || cached.status.number != n) return null;
  final s = cached.status;
  final cr = cached.kind.changeRequest;
  final when = s.closedAt == null ? '' : ' em ${_day(s.closedAt!.toLocal())}';
  final by = s.closedBy == null ? '' : ' por ${s.closedBy}';
  final stays =
      'A spec continua em ${specStatusLabel(spec.status).toLowerCase()}.';
  final key = '${s.lifecycle.key}:$n';
  switch (s.lifecycle) {
    case IssueLifecycle.cancelled when _inProgress(spec):
      return IssueDivergence(
        kind: IssueDivergenceKind.cancelled,
        number: n,
        title: 'A issue foi cancelada. Arquivar a spec?',
        detail: 'A issue #$n foi fechada como não planejada$by$when. $stays',
        dismissKey: key,
      );
    case IssueLifecycle.duplicate when _inProgress(spec):
      return IssueDivergence(
        kind: IssueDivergenceKind.duplicate,
        number: n,
        title: 'A issue foi fechada como duplicada. Arquivar a spec?',
        detail:
            'A issue #$n foi fechada como duplicada'
            '${s.duplicateOf == null ? '' : ' de #${s.duplicateOf}'}$by$when. '
            '$stays',
        dismissKey: key,
      );
    case IssueLifecycle.open || IssueLifecycle.inReview
        when spec.status == SpecStatus.done &&
            openSinceDone != null &&
            now.difference(openSinceDone) > const Duration(days: 1):
      return IssueDivergence(
        kind: IssueDivergenceKind.notClosedByPr,
        number: n,
        title: 'O $cr não fechou a issue. Fechar #$n?',
        detail:
            'A spec foi concluída em ${_day(openSinceDone.toLocal())} e a '
            'issue #$n continua aberta. Fechar marca a issue como concluída.',
        dismissKey: key,
      );
    case IssueLifecycle.completed
        when _inProgress(spec) &&
            (spec.stage == SpecStage.backlog ||
                spec.stage == SpecStage.running):
      return IssueDivergence(
        kind: IssueDivergenceKind.closedOutside,
        number: n,
        title: 'A issue foi fechada fora do app.',
        detail:
            'A issue #$n foi fechada como concluída, sem $cr$by$when. $stays',
        dismissKey: key,
      );
    default:
      return null;
  }
}
