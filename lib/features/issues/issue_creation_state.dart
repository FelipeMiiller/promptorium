import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'issue_new_spec.dart' show issueCreationProvider;

/// SPEC-116 R6, R18 · the app-side state of the issue of one spec, read by
/// the badge and the "Não criada" filter of the Specs list (T4). The source
/// is the creation controller of the Nova spec ([issueCreationProvider]):
/// kept in memory, a failure is shown in the session where it happened.
class IssueCreation {
  const IssueCreation({this.creating = false, this.failed = false, this.error});

  static const idle = IssueCreation();

  final bool creating;
  final bool failed;

  /// The text of the error when [failed].
  final String? error;
}

/// Keyed by the spec id.
final specIssueCreationProvider = Provider.family<IssueCreation, int>((
  ref,
  specId,
) {
  final s = ref.watch(issueCreationProvider)[specId];
  if (s == null) return IssueCreation.idle;
  return IssueCreation(
    creating: s.creating,
    failed: !s.creating,
    error: s.error,
  );
});
