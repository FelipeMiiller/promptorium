import 'package:promptorium/core/git/issue_host.dart';
import 'package:promptorium/data/db/app_database.dart';
import 'package:promptorium/features/issues/issue_sync.dart';

/// An [IssueHostClient] in memory (SPEC-116 T4 tests).
class FakeIssueClient implements IssueHostClient, IssueCloser {
  FakeIssueClient({this.kind = IssueHostKind.github});

  @override
  final IssueHostKind kind;

  @override
  String get repo => 'ana/calc';

  @override
  String get webBase => kind == IssueHostKind.github
      ? 'https://github.com'
      : 'https://gitlab.com';

  final bodies = <int, String>{};
  final comments = <(int, String)>[];
  final edits = <(int, String)>[];
  final closed = <int>[];
  List<IssueStatus> nextStatuses = const [];
  Object? statusesError;
  int statusCalls = 0;
  List<String>? lastCancelledLabels;

  @override
  Future<GhIssue> view(int number) async => GhIssue(
    number: number,
    title: 'Issue $number',
    body: bodies[number] ?? '',
  );

  @override
  Future<void> editBody(int number, String body) async {
    edits.add((number, body));
    bodies[number] = body;
  }

  @override
  Future<int> comment(int number, String body) async {
    comments.add((number, body));
    return comments.length;
  }

  @override
  Future<List<IssueStatus>> statuses(
    Iterable<int> numbers, {
    List<String> cancelledLabels = const [],
  }) async {
    statusCalls++;
    lastCancelledLabels = cancelledLabels;
    if (statusesError != null) throw statusesError!;
    return nextStatuses;
  }

  @override
  Future<void> close(int number) async => closed.add(number);

  @override
  String issueUrl(int number) => '$webBase/$repo/issues/$number';

  @override
  String blobUrl(String ref, String path) => kind == IssueHostKind.github
      ? '$webBase/$repo/blob/$ref/$path'
      : '$webBase/$repo/-/blob/$ref/$path';

  @override
  String rawUrl(String sha, String path) => kind == IssueHostKind.github
      ? '$webBase/$repo/blob/$sha/$path?raw=true'
      : '$webBase/$repo/-/raw/$sha/$path';

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// The repository as the sync sees it, in memory.
class FakeProbe implements IssueRepoProbe {
  String? head;
  Map<String, String> tree = {};
  String? mergeSha;
  String? branch = 'spec/117-raiz';

  /// The newest remote commit of one path, when it differs from [head]
  /// (`null` value: the path is not on the remote).
  Map<String, String?> heads = {};

  @override
  Future<String?> remoteHead(List<String> paths) async =>
      paths.length == 1 && heads.containsKey(paths.single)
      ? heads[paths.single]
      : head;

  @override
  Future<Map<String, String>> files(String sha, List<String> paths) async =>
      tree;

  @override
  Future<String?> onDefaultBranch(String defaultBranch, String path) async =>
      mergeSha;

  @override
  Future<String?> currentBranch() async => branch;
}

/// A row of `specs` for the pure tests.
Spec testSpec({
  int id = 1,
  String code = 'SPEC-117',
  int? issue = 474,
  SpecStatus status = SpecStatus.draft,
  SpecStage stage = SpecStage.backlog,
  IssueState? issueState,
}) => Spec(
  id: id,
  workspaceId: 1,
  code: code,
  title: 'Tecla de raiz quadrada',
  path: 'docs/specs/$code-raiz.md',
  status: status,
  stage: stage,
  requirements: const [],
  dependsOn: const [],
  hasPlan: false,
  autoAdvance: false,
  reviewRounds: 0,
  gateResends: 0,
  rejectedHunks: 0,
  inTray: false,
  kind: SpecKind.spec,
  issueCommentPending: false,
  issueNumber: issue,
  issueState: issueState,
);
