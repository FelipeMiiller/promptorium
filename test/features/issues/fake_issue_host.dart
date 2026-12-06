import 'dart:async';

import 'package:promptorium/core/git/issue_host.dart';

class FakeHostException implements IssueHostException {
  FakeHostException(this.message, {this.cliMissing = false});

  @override
  final String message;

  @override
  final bool cliMissing;

  @override
  String toString() => message;
}

/// An [IssueHostClient] in memory (SPEC-116): what was created, the
/// milestones and labels ensured, and switches for failures and delays.
class FakeIssueHost implements IssueHostClient {
  FakeIssueHost({this.kind = IssueHostKind.github, this.nextNumber = 474});

  @override
  final IssueHostKind kind;
  int nextNumber;

  /// Issues created, by number.
  final created =
      <
        int,
        ({String title, String body, List<String> labels, String? milestone})
      >{};
  final ensuredMilestones = <String>[];
  final ensuredLabels = <String>[];
  final markerSearches = <String>[];

  /// `create` throws this message.
  String? createError;

  /// `create` waits for this before answering.
  Completer<void>? gate;

  /// `create` was called (and may be waiting at [gate]).
  int createCalls = 0;

  @override
  String get repo => 'ana-souza/calculadora';

  @override
  String get webBase => 'https://github.com';

  @override
  Future<int> create({
    required String title,
    required String body,
    List<String> labels = const [],
    String? milestone,
    String? assignee,
  }) async {
    createCalls++;
    if (gate != null) await gate!.future;
    if (createError != null) throw FakeHostException(createError!);
    final n = nextNumber++;
    created[n] = (
      title: title,
      body: body,
      labels: labels,
      milestone: milestone,
    );
    return n;
  }

  @override
  Future<void> ensureMilestone(String title) async =>
      ensuredMilestones.add(title);

  @override
  Future<void> ensureLabels(Iterable<String> names) async =>
      ensuredLabels.addAll(names);

  @override
  Future<int?> findByMarker(String marker) async {
    markerSearches.add(marker);
    for (final e in created.entries) {
      if (e.value.body.contains(marker.trim())) return e.key;
    }
    return null;
  }

  @override
  String issueUrl(int number) => '$webBase/$repo/issues/$number';

  @override
  String blobUrl(String ref, String path) => '$webBase/$repo/blob/$ref/$path';

  @override
  String rawUrl(String sha, String path) =>
      '$webBase/$repo/blob/$sha/$path?raw=true';

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
