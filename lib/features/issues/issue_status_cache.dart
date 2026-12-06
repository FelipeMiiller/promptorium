import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/git/issue_host.dart';
import '../../data/providers.dart';

/// SPEC-116 R18, R19 · the last detailed state of each linked issue, kept
/// in `app_settings` (no new table): what the watcher read last, with when
/// it was read. A failed check does not touch it, so the badge keeps the
/// last state and says "conferido há 2 h".

/// The state of one issue and where it lives (GitHub or GitLab: "PR #481"
/// or "MR !481").
typedef CachedIssueStatus = ({IssueStatus status, IssueHostKind kind});

String encodeIssueStatus(IssueStatus s, IssueHostKind kind) => jsonEncode({
  'n': s.number,
  'l': s.lifecycle.key,
  'k': kind.key,
  if (s.reopened) 'r': true,
  if (s.closedAt != null) 'ca': s.closedAt!.toUtc().toIso8601String(),
  if (s.closedBy != null) 'cb': s.closedBy,
  if (s.changeRequest != null) 'cr': s.changeRequest,
  if (s.duplicateOf != null) 'd': s.duplicateOf,
  if (s.checkedAt != null) 'at': s.checkedAt!.toUtc().toIso8601String(),
});

CachedIssueStatus? decodeIssueStatus(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  try {
    final m = jsonDecode(raw) as Map<String, dynamic>;
    final lifecycle = IssueLifecycle.fromKey(m['l'] as String?);
    final n = m['n'];
    if (lifecycle == null || n is! int) return null;
    DateTime? at(String k) =>
        m[k] is String ? DateTime.tryParse(m[k] as String) : null;
    return (
      status: IssueStatus(
        number: n,
        lifecycle: lifecycle,
        reopened: m['r'] == true,
        closedAt: at('ca'),
        closedBy: m['cb'] as String?,
        changeRequest: m['cr'] as int?,
        duplicateOf: m['d'] as int?,
        checkedAt: at('at'),
      ),
      kind: IssueHostKind.fromKey(m['k'] as String?) ?? IssueHostKind.github,
    );
  } catch (_) {
    return null;
  }
}

/// The cached state of the issue of the spec [specId]; null before the
/// first check (the badge falls back to the SPEC-074 columns).
final issueStatusProvider = Provider.family<CachedIssueStatus?, int>((
  ref,
  specId,
) {
  final raw = ref.watch(
    appSettingsProvider.select(
      (m) => m[AppSettingKeys.specIssueStatus(specId)],
    ),
  );
  return decodeIssueStatus(raw);
});

/// Writes what the host said of the issue of [specId].
Future<void> storeIssueStatus(
  Ref ref,
  int specId,
  IssueStatus s,
  IssueHostKind kind,
) => ref
    .read(appSettingsProvider.notifier)
    .set(AppSettingKeys.specIssueStatus(specId), encodeIssueStatus(s, kind));
