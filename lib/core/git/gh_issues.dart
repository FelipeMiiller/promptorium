import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'gh_cli.dart';
import 'issue_host.dart';

/// The issues of one GitHub repository through `gh` (SPEC-074). Every call
/// names the repository ([repo], `owner/name`): with several remotes `gh`
/// would otherwise ask which one is the default.

/// State filter of "Importar issues" (R3).
enum IssueStateFilter { open, closed, all }

/// Who the issue is assigned to (R3): anyone, me, one login or nobody.
@immutable
class IssueAssigneeFilter {
  const IssueAssigneeFilter._(this.kind, [this.login]);

  static const any = IssueAssigneeFilter._('any');
  static const me = IssueAssigneeFilter._('me');
  static const none = IssueAssigneeFilter._('none');
  const IssueAssigneeFilter.person(String login) : this._('person', login);

  final String kind;
  final String? login;

  @override
  bool operator ==(Object other) =>
      other is IssueAssigneeFilter &&
      other.kind == kind &&
      other.login == login;

  @override
  int get hashCode => Object.hash(kind, login);
}

/// One label of an issue or of the repository.
@immutable
class GhLabel {
  const GhLabel(this.name, {this.color = ''});

  final String name;

  /// `d73a4a` (without `#`; empty when unknown).
  final String color;

  @override
  bool operator ==(Object other) => other is GhLabel && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

/// An issue of the repository (never a pull request).
@immutable
class GhIssue {
  const GhIssue({
    required this.number,
    required this.title,
    this.body = '',
    this.state = 'open',
    this.labels = const [],
    this.milestone,
    this.assignees = const [],
    this.url,
    this.createdAt,
    this.updatedAt,
    this.closedAt,
    this.closedBy,
  });

  final int number;
  final String title;

  /// Markdown (empty when the issue has no text).
  final String body;

  /// `open` / `closed`.
  final String state;
  final List<GhLabel> labels;

  /// Title of the milestone.
  final String? milestone;

  /// Logins.
  final List<String> assignees;
  final String? url;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? closedAt;

  /// Login of who closed it (REST) or `PR #250` (GraphQL).
  final String? closedBy;

  bool get closed => state == 'closed';

  /// Items of a checklist in the text (`- [ ]` / `- [x]`).
  int get checklistItems =>
      RegExp(r'^\s*[-*+]\s+\[[ xX]\]', multiLine: true).allMatches(body).length;

  /// Images in the text (Markdown or `<img>`).
  int get images => RegExp(
    r'!\[[^\]]*\]\([^)]*\)|<img\b',
    caseSensitive: false,
  ).allMatches(body).length;
}

/// One page of [GhIssues.list]: the issues, the total with the filters and
/// whether there are more pages.
@immutable
class GhIssuePage {
  const GhIssuePage({
    required this.issues,
    required this.total,
    required this.page,
  });

  final List<GhIssue> issues;
  final int total;
  final int page;

  bool get hasMore => page * GhIssues.pageSize < total;

  /// How many the next page brings ("Carregar mais 8").
  int get nextCount => hasMore
      ? (total - page * GhIssues.pageSize).clamp(0, GhIssues.pageSize)
      : 0;
}

/// What GitHub says of one issue linked to a spec (R9).
@immutable
class GhIssueState {
  const GhIssueState({
    required this.number,
    required this.found,
    this.closed = false,
    this.closedAt,
    this.closedBy,
  });

  final int number;

  /// False: deleted, transferred or a pull request.
  final bool found;
  final bool closed;
  final DateTime? closedAt;

  /// `PR #250`, `à mão` (null while open).
  final String? closedBy;

  /// The SPEC-074 view of a detailed status (SPEC-116): closed by a merged
  /// PR/MR is `PR #N` (`MR #N` on GitLab), any other close `à mão`.
  factory GhIssueState.fromStatus(
    IssueStatus s, {
    String changeRequest = 'PR',
  }) {
    if (!s.found) return GhIssueState(number: s.number, found: false);
    return GhIssueState(
      number: s.number,
      found: true,
      closed: s.closed,
      closedAt: s.closed ? s.closedAt : null,
      closedBy: !s.closed
          ? null
          : s.lifecycle == IssueLifecycle.merged && s.changeRequest != null
          ? '$changeRequest #${s.changeRequest}'
          : 'à mão',
    );
  }
}

/// The repository's settings that matter for the issues (R2).
@immutable
class GhRepoInfo {
  const GhRepoInfo({
    required this.nameWithOwner,
    this.hasIssuesEnabled = true,
    this.defaultBranch,
  });

  final String nameWithOwner;
  final bool hasIssuesEnabled;
  final String? defaultBranch;
}

DateTime? _date(Object? v) =>
    v is String && v.isNotEmpty ? DateTime.tryParse(v) : null;

String _str(Object? v) => v is String ? v : '';

int? _int(Object? v) => v is int ? v : int.tryParse('${v ?? ''}');

/// Quotes a search qualifier value with spaces (`label:"good first"`).
String _q(String v) =>
    RegExp(r'[\s"]').hasMatch(v) ? '"${v.replaceAll('"', '')}"' : v;

/// [path] with every segment URL-encoded (`docs/mockups/a b.png`).
String encodeRepoPath(String path) => path
    .split('/')
    .where((s) => s.isNotEmpty)
    .map(Uri.encodeComponent)
    .join('/');

/// Writes [text] to a temporary file, runs [body] with its path and deletes
/// it: long bodies go to `gh`/`glab` as `-F body=@file`, never on the
/// command line.
Future<T> withTempBody<T>(
  String text,
  Future<T> Function(String path) body,
) async {
  final dir = await Directory.systemTemp.createTemp('promptorium-issue-');
  try {
    final f = File('${dir.path}/body.md');
    await f.writeAsString(text);
    return await body(f.path);
  } finally {
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      /* already gone */
    }
  }
}

class GhIssues implements IssueHostClient, IssueCloser {
  GhIssues(this.gh, {required this.repo, this.hostname = 'github.com'});

  final GhCli gh;

  /// `owner/name`.
  @override
  final String repo;

  /// `github.com`, or the host of a GitHub Enterprise (`hospedagem:`).
  final String hostname;

  bool get _enterprise => hostname != 'github.com';

  /// What `--repo` takes: `owner/name`, or `host/owner/name` off github.com.
  String get _repoFlag => _enterprise ? '$hostname/$repo' : repo;

  /// `gh api …` on the right host.
  List<String> _api(List<String> rest) => [
    'api',
    if (_enterprise) ...['--hostname', hostname],
    ...rest,
  ];

  @override
  IssueHostKind get kind => IssueHostKind.github;

  @override
  String get webBase => 'https://$hostname';

  /// Issues per page of "Importar issues" (R3).
  static const pageSize = 50;

  Future<Object?> _json(List<String> args) async {
    final out = await gh.gh(args);
    try {
      return jsonDecode(out.trim().isEmpty ? 'null' : out);
    } on FormatException {
      throw GhException('resposta inválida do gh', arguments: args);
    }
  }

  /// The search query of [list] (`repo:o/r is:issue state:open …`).
  String searchQuery({
    IssueStateFilter state = IssueStateFilter.open,
    List<String> labels = const [],
    String? milestone,
    IssueAssigneeFilter assignee = IssueAssigneeFilter.any,
    String search = '',
  }) => [
    'repo:$repo',
    'is:issue',
    if (state == IssueStateFilter.open) 'state:open',
    if (state == IssueStateFilter.closed) 'state:closed',
    for (final l in labels) 'label:${_q(l)}',
    if (milestone != null && milestone.isNotEmpty) 'milestone:${_q(milestone)}',
    switch (assignee.kind) {
      'me' => 'assignee:@me',
      'none' => 'no:assignee',
      'person' when assignee.login != null => 'assignee:${assignee.login}',
      _ => '',
    },
    if (search.trim().isNotEmpty) '${search.trim()} in:title,body',
  ].where((s) => s.isNotEmpty).join(' ');

  /// One page (1-based) of the issues that match the filters, newest first,
  /// with the total (`gh api search/issues`, 50 per page). Pull requests
  /// never come: `is:issue` leaves them out, and a row that still is one
  /// is dropped.
  @override
  Future<GhIssuePage> list({
    IssueStateFilter state = IssueStateFilter.open,
    List<String> labels = const [],
    String? milestone,
    IssueAssigneeFilter assignee = IssueAssigneeFilter.any,
    String? search,
    int page = 1,
  }) async {
    final q = searchQuery(
      state: state,
      labels: labels,
      milestone: milestone,
      assignee: assignee,
      search: search ?? '',
    );
    final j = await _json([
      ..._api([]),
      '-X',
      'GET',
      'search/issues',
      '-f',
      'q=$q',
      '-f',
      'sort=created',
      '-f',
      'order=desc',
      '-f',
      'per_page=$pageSize',
      '-f',
      'page=$page',
    ]);
    final items = j is Map && j['items'] is List ? j['items'] as List : [];
    return GhIssuePage(
      issues: [for (final i in items.whereType<Map>()) ?parseIssue(i)],
      total: j is Map ? _int(j['total_count']) ?? 0 : 0,
      page: page,
    );
  }

  /// One issue of the REST API (null = a pull request or a bad row).
  static GhIssue? parseIssue(Map<Object?, Object?> i) {
    if (i.containsKey('pull_request') && i['pull_request'] != null) {
      return null;
    }
    final n = _int(i['number']);
    if (n == null) return null;
    String login(Object? v) => v is Map ? _str(v['login']) : '';
    final milestone = i['milestone'];
    return GhIssue(
      number: n,
      title: _str(i['title']),
      body: _str(i['body']),
      state: _str(i['state']).toLowerCase().isEmpty
          ? 'open'
          : _str(i['state']).toLowerCase(),
      labels: [
        if (i['labels'] case final List ls)
          for (final l in ls)
            if (l is Map && _str(l['name']).isNotEmpty)
              GhLabel(_str(l['name']), color: _str(l['color']))
            else if (l is String && l.isNotEmpty)
              GhLabel(l),
      ],
      milestone: milestone is Map && _str(milestone['title']).isNotEmpty
          ? _str(milestone['title'])
          : null,
      assignees: [
        if (i['assignees'] case final List people)
          for (final a in people)
            if (login(a).isNotEmpty) login(a),
      ],
      url: i['html_url'] is String ? i['html_url'] as String : null,
      createdAt: _date(i['created_at']),
      updatedAt: _date(i['updated_at']),
      closedAt: _date(i['closed_at']),
      closedBy: login(i['closed_by']).isEmpty ? null : login(i['closed_by']),
    );
  }

  /// One issue by number (`gh api repos/o/r/issues/N`). A pull request is
  /// not an issue: [GhException].
  @override
  Future<GhIssue> view(int number) async {
    final j = await _json(_api(['repos/$repo/issues/$number']));
    final issue = j is Map ? parseIssue(j) : null;
    if (issue == null) {
      throw GhException('#$number não é uma issue de $repo');
    }
    return issue;
  }

  /// `gh issue create`; returns the number of the new issue.
  @override
  Future<int> create({
    required String title,
    required String body,
    List<String> labels = const [],
    String? milestone,
    String? assignee,
  }) async {
    final out = await gh.gh([
      'issue',
      'create',
      '--repo',
      _repoFlag,
      '--title',
      title,
      '--body',
      body,
      for (final l in labels) ...['--label', l],
      if (milestone != null && milestone.isNotEmpty) ...[
        '--milestone',
        milestone,
      ],
      if (assignee != null && assignee.isNotEmpty) ...['--assignee', assignee],
    ]);
    final url = out
        .split('\n')
        .map((l) => l.trim())
        .lastWhere((l) => l.startsWith('http'), orElse: () => '');
    final n = int.tryParse(url.split('/').last);
    if (n == null) {
      throw GhException('gh issue create não devolveu o número da issue');
    }
    return n;
  }

  /// The state of every issue in [numbers] (SPEC-074 R9), the
  /// [statuses] seen as open / closed / missing.
  Future<List<GhIssueState>> states(Iterable<int> numbers) async => [
    for (final s in await statuses(numbers)) GhIssueState.fromStatus(s),
  ];

  /// The detailed state of every issue in [numbers] in one GraphQL query
  /// (SPEC-116 R18, R19): `stateReason`, the closer of the last close and
  /// the open PRs that close it. An issue that no longer resolves (deleted,
  /// transferred, a PR) comes as [IssueLifecycle.notFound].
  @override
  Future<List<IssueStatus>> statuses(
    Iterable<int> numbers, {
    List<String> cancelledLabels = const [],
  }) async {
    final list = numbers.toSet().toList()..sort();
    if (list.isEmpty) return const [];
    final parts = repo.split('/');
    final fields = [
      for (final n in list)
        'i$n: issue(number: $n) { number state stateReason closedAt '
            'duplicateOf { number } '
            'closedByPullRequestsReferences(includeClosedPrs: false, '
            'first: 1) { nodes { number state } } '
            'timelineItems(last: 1, itemTypes: [CLOSED_EVENT]) { nodes { '
            '... on ClosedEvent { actor { login } closer { __typename '
            '... on PullRequest { number merged } } } } } }',
    ].join(' ');
    final args = _api([
      'graphql',
      '-f',
      'query=query(\$owner: String!, \$name: String!) { '
          'repository(owner: \$owner, name: \$name) { $fields } }',
      '-f',
      'owner=${parts.first}',
      '-f',
      'name=${parts.length > 1 ? parts[1] : ''}',
    ]);
    // A missing issue makes gh exit non-zero, but the others still come in
    // `data` on stdout: the output is read either way.
    final r = await gh.ghResult(args);
    final out = '${r.stdout}';
    if (r.exitCode != 0 && !out.contains('"data"')) {
      final err = '${r.stderr}'.trim();
      throw GhException(
        'gh api graphql falhou',
        arguments: args,
        stderr: err.isEmpty ? out.trim() : err,
      );
    }
    Object? j;
    try {
      j = jsonDecode(out);
    } on FormatException {
      throw GhException('resposta inválida do gh api graphql', arguments: args);
    }
    return parseStatuses(list, j, checkedAt: DateTime.now());
  }

  /// Parses the answer of [statuses].
  static List<IssueStatus> parseStatuses(
    List<int> numbers,
    Object? j, {
    DateTime? checkedAt,
  }) {
    final data = j is Map ? j['data'] : null;
    final repoNode = data is Map ? data['repository'] : null;
    if (repoNode is! Map) {
      throw const GhException('resposta inválida do gh api graphql');
    }
    return [
      for (final n in numbers)
        if (repoNode['i$n'] case final Map node)
          _status(n, node, checkedAt)
        else
          IssueStatus.notFound(n, checkedAt: checkedAt),
    ];
  }

  static IssueStatus _status(int n, Map node, DateTime? checkedAt) {
    final reason = _str(node['stateReason']).toUpperCase();
    if (_str(node['state']).toUpperCase() != 'CLOSED') {
      final prs = node['closedByPullRequestsReferences'] is Map
          ? (node['closedByPullRequestsReferences'] as Map)['nodes']
          : null;
      int? open;
      if (prs is List) {
        for (final p in prs.whereType<Map>()) {
          final state = _str(p['state']).toUpperCase();
          if ((state.isEmpty || state == 'OPEN') && _int(p['number']) != null) {
            open = _int(p['number']);
            break;
          }
        }
      }
      return IssueStatus(
        number: n,
        lifecycle: open == null ? IssueLifecycle.open : IssueLifecycle.inReview,
        reopened: reason == 'REOPENED',
        changeRequest: open,
        checkedAt: checkedAt,
      );
    }
    final nodes = node['timelineItems'] is Map
        ? (node['timelineItems'] as Map)['nodes']
        : null;
    final event = nodes is List && nodes.isNotEmpty && nodes.last is Map
        ? nodes.last as Map
        : const {};
    final closer = event['closer'];
    final actor = event['actor'];
    final pr = closer is Map && closer['merged'] != false
        ? _int(closer['number'])
        : null;
    final dup = node['duplicateOf'];
    final lifecycle = switch (reason) {
      'NOT_PLANNED' => IssueLifecycle.cancelled,
      'DUPLICATE' => IssueLifecycle.duplicate,
      _ when pr != null => IssueLifecycle.merged,
      _ => IssueLifecycle.completed,
    };
    return IssueStatus(
      number: n,
      lifecycle: lifecycle,
      closedAt: _date(node['closedAt']),
      closedBy: actor is Map && _str(actor['login']).isNotEmpty
          ? _str(actor['login'])
          : null,
      changeRequest: lifecycle == IssueLifecycle.merged ? pr : null,
      duplicateOf: lifecycle == IssueLifecycle.duplicate && dup is Map
          ? _int(dup['number'])
          : null,
      checkedAt: checkedAt,
    );
  }

  /// The labels of the repository (`gh label list`).
  @override
  Future<List<GhLabel>> labels() async {
    final j = await _json([
      'label',
      'list',
      '--repo',
      _repoFlag,
      '--limit',
      '200',
      '--json',
      'name,color',
    ]);
    return [
      if (j is List)
        for (final l in j.whereType<Map>())
          if (_str(l['name']).isNotEmpty)
            GhLabel(_str(l['name']), color: _str(l['color'])),
    ];
  }

  /// Titles of the open milestones.
  @override
  Future<List<String>> milestones() async {
    final j = await _json(
      _api(['repos/$repo/milestones?state=open&per_page=100']),
    );
    return [
      if (j is List)
        for (final m in j.whereType<Map>())
          if (_str(m['title']).isNotEmpty) _str(m['title']),
    ];
  }

  /// Logins that can be assigned.
  @override
  Future<List<String>> assignees() async {
    final j = await _json(_api(['repos/$repo/assignees?per_page=100']));
    return [
      if (j is List)
        for (final a in j.whereType<Map>())
          if (_str(a['login']).isNotEmpty) _str(a['login']),
    ];
  }

  /// Name, issues on or off and the default branch (`gh repo view`).
  @override
  Future<GhRepoInfo> info() async {
    final j = await _json([
      'repo',
      'view',
      _repoFlag,
      '--json',
      'nameWithOwner,hasIssuesEnabled,defaultBranchRef',
    ]);
    if (j is! Map) throw const GhException('resposta inválida do gh repo view');
    final ref = j['defaultBranchRef'];
    final branch = ref is Map ? _str(ref['name']) : '';
    return GhRepoInfo(
      nameWithOwner: _str(j['nameWithOwner']).isEmpty
          ? repo
          : _str(j['nameWithOwner']),
      hasIssuesEnabled: j['hasIssuesEnabled'] != false,
      defaultBranch: branch.isEmpty ? null : branch,
    );
  }

  /// Creates or edits the one comment of [number] that carries [marker]
  /// (R10): the comments are searched for the marker; found, it is edited
  /// (`PATCH`), else a new one is created. Returns the comment id.
  @override
  Future<int> upsertComment(int number, String marker, String body) async {
    final text = body.contains(marker) ? body : '$marker\n$body';
    int? found;
    for (var page = 1; page <= 10 && found == null; page++) {
      final j = await _json(
        _api(['repos/$repo/issues/$number/comments?per_page=100&page=$page']),
      );
      final rows = j is List ? j.whereType<Map>().toList() : const <Map>[];
      for (final c in rows) {
        if (_str(c['body']).contains(marker)) {
          found = _int(c['id']);
          break;
        }
      }
      if (rows.length < 100) break;
    }
    if (found != null) {
      await gh.gh(
        _api([
          '-X',
          'PATCH',
          'repos/$repo/issues/comments/$found',
          '-f',
          'body=$text',
        ]),
      );
      return found;
    }
    return comment(number, text);
  }

  /// A new comment on [number] (`POST …/comments`); returns its id.
  @override
  Future<int> comment(int number, String body) async {
    final j = await _json(
      _api([
        '-X',
        'POST',
        'repos/$repo/issues/$number/comments',
        '-f',
        'body=$body',
      ]),
    );
    final id = j is Map ? _int(j['id']) : null;
    if (id == null) throw const GhException('resposta inválida do gh api');
    return id;
  }

  /// Closes [number] as completed (SPEC-116 R21, "Fechar #N").
  @override
  Future<void> close(int number) => gh.gh(
    _api([
      '-X',
      'PATCH',
      'repos/$repo/issues/$number',
      '-f',
      'state=closed',
      '-f',
      'state_reason=completed',
    ]),
  );

  /// Replaces the body of [number] (SPEC-116 R11) with
  /// `gh api -X PATCH repos/o/r/issues/N -F body=@file`: `gh issue edit`
  /// fails on repositories that still have classic Projects.
  @override
  Future<void> editBody(int number, String body) => withTempBody(
    body,
    (path) => gh.gh(
      _api(['-X', 'PATCH', 'repos/$repo/issues/$number', '-F', 'body=@$path']),
    ),
  );

  /// Creates the milestone [title] when no milestone (open or closed) has
  /// it (SPEC-116 R8, P7).
  @override
  Future<void> ensureMilestone(String title) async {
    final want = title.trim();
    if (want.isEmpty) return;
    for (var page = 1; page <= 5; page++) {
      final j = await _json(
        _api(['repos/$repo/milestones?state=all&per_page=100&page=$page']),
      );
      final rows = j is List ? j.whereType<Map>().toList() : const <Map>[];
      if (rows.any((m) => _str(m['title']) == want)) return;
      if (rows.length < 100) break;
    }
    try {
      await gh.gh(
        _api(['-X', 'POST', 'repos/$repo/milestones', '-f', 'title=$want']),
      );
    } on GhException catch (e) {
      // Created meanwhile by someone else: fine.
      if (!'${e.stderr}'.contains('already_exists')) rethrow;
    }
  }

  /// Creates the labels of [names] the repository lacks (SPEC-116 R9).
  /// GitHub compares label names without case.
  @override
  Future<void> ensureLabels(Iterable<String> names) async {
    final want = {
      for (final n in names)
        if (n.trim().isNotEmpty) n.trim(),
    };
    if (want.isEmpty) return;
    final have = {for (final l in await labels()) l.name.toLowerCase()};
    for (final name in want) {
      if (have.contains(name.toLowerCase())) continue;
      try {
        await gh.gh(
          _api([
            '-X',
            'POST',
            'repos/$repo/labels',
            '-f',
            'name=$name',
            '-f',
            'color=ededed',
          ]),
        );
      } on GhException catch (e) {
        if (!'${e.stderr}'.contains('already_exists')) rethrow;
      }
    }
  }

  /// The issue (open or closed) whose body carries [marker] (SPEC-116 R17),
  /// by the search API; the lowest number when there are several.
  @override
  Future<int?> findByMarker(String marker) async {
    final key = marker.trim();
    if (key.isEmpty) return null;
    final j = await _json(
      _api([
        '-X',
        'GET',
        'search/issues',
        '-f',
        'q="$key" in:body repo:$repo is:issue',
        '-f',
        'per_page=50',
      ]),
    );
    final items = j is Map && j['items'] is List ? j['items'] as List : [];
    final found = [
      for (final i in items.whereType<Map>())
        if (parseIssue(i) case final issue?)
          if (issue.body.contains(marker)) issue.number,
    ]..sort();
    return found.firstOrNull;
  }

  @override
  String issueUrl(int number) => '$webBase/$repo/issues/$number';

  @override
  String blobUrl(String ref, String path) =>
      '$webBase/$repo/blob/$ref/${encodeRepoPath(path)}';

  @override
  String rawUrl(String sha, String path) =>
      '$webBase/$repo/blob/$sha/${encodeRepoPath(path)}?raw=true';
}
