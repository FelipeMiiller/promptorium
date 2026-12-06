import '../../core/git/issue_host.dart';
import '../../data/db/app_database.dart';
import 'issue_creation_state.dart';
import 'issue_status_cache.dart';

/// SPEC-116 R20 · the "Issue" filter of the Specs list.
enum IssueFilter {
  all('Todas'),
  open('Aberta'),
  inReview('Em PR'),

  /// Merged and completed.
  done('Concluída'),
  cancelled('Cancelada'),
  duplicate('Duplicada'),
  none('Sem issue'),
  notCreated('Não criada');

  const IssueFilter(this.label);

  final String label;
}

/// The filter [spec] falls in (besides [IssueFilter.all]); null when none
/// (an issue not found, or linked but never checked and without the
/// SPEC-074 state).
IssueFilter? issueFilterOf(
  Spec spec,
  CachedIssueStatus? cached,
  IssueCreation creation,
) {
  final n = spec.issueNumber;
  if (n == null) {
    return creation.failed ? IssueFilter.notCreated : IssueFilter.none;
  }
  if (cached != null && cached.status.number == n) {
    return switch (cached.status.lifecycle) {
      IssueLifecycle.open => IssueFilter.open,
      IssueLifecycle.inReview => IssueFilter.inReview,
      IssueLifecycle.merged || IssueLifecycle.completed => IssueFilter.done,
      IssueLifecycle.cancelled => IssueFilter.cancelled,
      IssueLifecycle.duplicate => IssueFilter.duplicate,
      IssueLifecycle.notFound => null,
    };
  }
  // Before the first detailed check: the SPEC-074 state.
  return switch (spec.issueState) {
    IssueState.open => IssueFilter.open,
    IssueState.closed => IssueFilter.done,
    _ => null,
  };
}

/// How many specs fall in each filter ([IssueFilter.all] = every one).
Map<IssueFilter, int> issueFilterCounts(Iterable<IssueFilter?> of) {
  final counts = {for (final f in IssueFilter.values) f: 0};
  for (final f in of) {
    counts[IssueFilter.all] = counts[IssueFilter.all]! + 1;
    if (f != null) counts[f] = counts[f]! + 1;
  }
  return counts;
}
