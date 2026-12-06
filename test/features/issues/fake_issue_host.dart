import 'package:promptorium/core/git/issue_host.dart';

/// [IssueHostClient] with the real URL formats of each host and a log of
/// the milestone / label / create calls (SPEC-116 T3 tests).
class FakeIssueHost implements IssueHostClient {
  FakeIssueHost.github({this.repo = 'dono/calculadora'})
    : kind = IssueHostKind.github,
      webBase = 'https://github.com';

  FakeIssueHost.gitlab({
    this.repo = 'grupo/calculadora',
    this.webBase = 'https://gitlab.example.com',
  }) : kind = IssueHostKind.gitlab;

  @override
  final IssueHostKind kind;
  @override
  final String repo;
  @override
  final String webBase;

  final calls = <String>[];
  int nextNumber = 474;

  @override
  String blobUrl(String ref, String path) => kind == IssueHostKind.github
      ? '$webBase/$repo/blob/$ref/$path'
      : '$webBase/$repo/-/blob/$ref/$path';

  @override
  String rawUrl(String sha, String path) => kind == IssueHostKind.github
      ? '$webBase/$repo/blob/$sha/$path?raw=true'
      : '$webBase/$repo/-/raw/$sha/$path';

  @override
  String issueUrl(int number) => kind == IssueHostKind.github
      ? '$webBase/$repo/issues/$number'
      : '$webBase/$repo/-/issues/$number';

  @override
  Future<void> ensureMilestone(String title) async =>
      calls.add('milestone $title');

  @override
  Future<void> ensureLabels(Iterable<String> names) async =>
      calls.add('labels ${names.join(',')}');

  @override
  Future<int> create({
    required String title,
    required String body,
    List<String> labels = const [],
    String? milestone,
    String? assignee,
  }) async {
    calls.add('create $title | ${labels.join(',')} | $milestone');
    return nextNumber++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}
