import 'dart:async';

import 'gh_issues.dart';
import 'glab_cli.dart';
import 'issue_host.dart';

/// The issues of one GitLab project through `glab api` (SPEC-116 R1, R2):
/// the same operations [GhIssues] does on GitHub. Every call names the
/// project by its path, URL-encoded (`group%2Fsub%2Fname`), and the host,
/// so the folder's own remote never decides.

DateTime? _date(Object? v) =>
    v is String && v.isNotEmpty ? DateTime.tryParse(v) : null;

String _str(Object? v) => v is String ? v : '';

int? _int(Object? v) => v is int ? v : int.tryParse('${v ?? ''}');

/// `#N` of the system note GitLab writes for `/duplicate` (null when the
/// note is not one, or names an issue of another project).
final _duplicateNote = RegExp(
  r'marked this issue as a duplicate of\s+(\S*?)#(\d+)',
  caseSensitive: false,
);

class GlabIssues implements IssueHostClient, IssueCloser {
  GlabIssues(this.glab, {required this.repo});

  final GlabCli glab;

  /// `group/subgroup/name`.
  @override
  final String repo;

  @override
  IssueHostKind get kind => IssueHostKind.gitlab;

  @override
  String get webBase => 'https://${glab.hostname}';

  /// `projects/group%2Fname`.
  String get _project => 'projects/${Uri.encodeComponent(repo)}';

  /// Issues per page of "Importar issues" (same as GitHub).
  static const pageSize = GhIssues.pageSize;

  /// How many `closed_by`/notes calls run at once in [statuses].
  static const _parallel = 4;

  String _query(Map<String, Object> params) =>
      Uri(queryParameters: params).query;

  /// One issue of the REST API (null for a bad row).
  static GhIssue? parseIssue(Map<Object?, Object?> i) {
    final n = _int(i['iid']);
    if (n == null) return null;
    final state = _str(i['state']).toLowerCase();
    final milestone = i['milestone'];
    final closedBy = i['closed_by'];
    return GhIssue(
      number: n,
      title: _str(i['title']),
      body: _str(i['description']),
      state: state == 'closed' ? 'closed' : 'open',
      labels: [
        if (i['labels'] case final List ls)
          for (final l in ls)
            if (l is String && l.isNotEmpty)
              GhLabel(l)
            else if (l is Map && _str(l['name']).isNotEmpty)
              GhLabel(
                _str(l['name']),
                color: _str(l['color']).replaceFirst('#', ''),
              ),
      ],
      milestone: milestone is Map && _str(milestone['title']).isNotEmpty
          ? _str(milestone['title'])
          : null,
      assignees: [
        if (i['assignees'] case final List people)
          for (final a in people)
            if (a is Map && _str(a['username']).isNotEmpty) _str(a['username']),
      ],
      url: i['web_url'] is String ? i['web_url'] as String : null,
      createdAt: _date(i['created_at']),
      updatedAt: _date(i['updated_at']),
      closedAt: _date(i['closed_at']),
      closedBy: closedBy is Map && _str(closedBy['username']).isNotEmpty
          ? _str(closedBy['username'])
          : null,
    );
  }

  /// The query string of [list].
  String listQuery({
    IssueStateFilter state = IssueStateFilter.open,
    List<String> labels = const [],
    String? milestone,
    IssueAssigneeFilter assignee = IssueAssigneeFilter.any,
    String? search,
    int page = 1,
  }) => _query({
    if (state == IssueStateFilter.open) 'state': 'opened',
    if (state == IssueStateFilter.closed) 'state': 'closed',
    if (labels.isNotEmpty) 'labels': labels.join(','),
    if (milestone != null && milestone.isNotEmpty) 'milestone': milestone,
    ...switch (assignee.kind) {
      'me' => {'scope': 'assigned_to_me'},
      'none' => {'assignee_id': 'None'},
      'person' when assignee.login != null => {
        'assignee_username': assignee.login!,
      },
      _ => const <String, Object>{},
    },
    if (search != null && search.trim().isNotEmpty) ...{
      'search': search.trim(),
      'in': 'title,description',
    },
    'order_by': 'created_at',
    'sort': 'desc',
    'per_page': '$pageSize',
    'page': '$page',
  });

  /// One page (1-based) of the issues that match the filters, newest first,
  /// with the total of the `X-Total` header.
  @override
  Future<GhIssuePage> list({
    IssueStateFilter state = IssueStateFilter.open,
    List<String> labels = const [],
    String? milestone,
    IssueAssigneeFilter assignee = IssueAssigneeFilter.any,
    String? search,
    int page = 1,
  }) async {
    final r = await glab.apiWithHeaders(
      '$_project/issues?${listQuery(state: state, labels: labels, milestone: milestone, assignee: assignee, search: search, page: page)}',
    );
    final rows = r.body is List ? (r.body as List).whereType<Map>() : <Map>[];
    final issues = [for (final i in rows) ?parseIssue(i)];
    // Past 10 000 results GitLab omits X-Total: then "one more page".
    final total =
        r.header('x-total') ??
        (page - 1) * pageSize +
            issues.length +
            ((r.header('x-next-page') ?? 0) > 0 ? 1 : 0);
    return GhIssuePage(issues: issues, total: total, page: page);
  }

  @override
  Future<GhIssue> view(int number) async {
    final j = await glab.api('$_project/issues/$number');
    final issue = j is Map ? parseIssue(j) : null;
    if (issue == null) {
      throw GlabException('#$number não é uma issue de $repo');
    }
    return issue;
  }

  /// `POST projects/:id/issues`; returns the `iid` of the new issue. The
  /// milestone is looked up by title (and created when missing, R8); the
  /// assignee is a username or `@me`.
  @override
  Future<int> create({
    required String title,
    required String body,
    List<String> labels = const [],
    String? milestone,
    String? assignee,
  }) async {
    final milestoneId = milestone == null || milestone.trim().isEmpty
        ? null
        : await _milestoneId(milestone.trim(), create: true);
    final assigneeId = assignee == null || assignee.trim().isEmpty
        ? null
        : await _userId(assignee.trim());
    final j = await withTempBody(
      body,
      (path) => glab.api('$_project/issues', [
        '-X',
        'POST',
        '-f',
        'title=$title',
        '-F',
        'description=@$path',
        if (labels.isNotEmpty) ...['-f', 'labels=${labels.join(',')}'],
        if (milestoneId != null) ...['-F', 'milestone_id=$milestoneId'],
        if (assigneeId != null) ...['-F', 'assignee_id=$assigneeId'],
      ]),
    );
    final n = j is Map ? _int(j['iid']) : null;
    if (n == null) {
      throw const GlabException('glab api não devolveu o número da issue');
    }
    return n;
  }

  Future<int?> _userId(String who) async {
    if (who == '@me') {
      final j = await glab.api('user');
      return j is Map ? _int(j['id']) : null;
    }
    final j = await glab.api('users?${_query({'username': who})}');
    return j is List && j.isNotEmpty && j.first is Map
        ? _int((j.first as Map)['id'])
        : null;
  }

  /// Replaces the description of [number] (`PUT … -F description=@file`).
  @override
  Future<void> editBody(int number, String body) => withTempBody(
    body,
    (path) => glab.api('$_project/issues/$number', [
      '-X',
      'PUT',
      '-F',
      'description=@$path',
    ]),
  );

  /// Closes [number] (SPEC-116 R21, "Fechar #N").
  @override
  Future<void> close(int number) => glab.api('$_project/issues/$number', [
    '-X',
    'PUT',
    '-f',
    'state_event=close',
  ]);

  /// A new note on [number]; returns its id.
  @override
  Future<int> comment(int number, String body) async {
    final j = await glab.api('$_project/issues/$number/notes', [
      '-X',
      'POST',
      '-f',
      'body=$body',
    ]);
    final id = j is Map ? _int(j['id']) : null;
    if (id == null) throw const GlabException('resposta inválida do glab api');
    return id;
  }

  /// Creates or edits the one note of [number] that carries [marker]
  /// (SPEC-074 R10, on GitLab).
  @override
  Future<int> upsertComment(int number, String marker, String body) async {
    final text = body.contains(marker) ? body : '$marker\n$body';
    int? found;
    for (var page = 1; page <= 10 && found == null; page++) {
      final j = await glab.api(
        '$_project/issues/$number/notes?per_page=100&page=$page&sort=asc',
      );
      final rows = j is List ? j.whereType<Map>().toList() : const <Map>[];
      for (final c in rows) {
        if (c['system'] != true && _str(c['body']).contains(marker)) {
          found = _int(c['id']);
          break;
        }
      }
      if (rows.length < 100) break;
    }
    if (found == null) return comment(number, text);
    await glab.api('$_project/issues/$number/notes/$found', [
      '-X',
      'PUT',
      '-f',
      'body=$text',
    ]);
    return found;
  }

  /// The detailed state of [numbers] (SPEC-116 R19): one list call for the
  /// state and labels, then, per issue, the MRs that close it
  /// (`closed_by`: an open one → in review, a merged one → merged). A
  /// closed issue without a merged MR is completed, cancelled when it has
  /// a label of [cancelledLabels], or duplicate when a system note says
  /// so (the notes are read only in that case).
  @override
  Future<List<IssueStatus>> statuses(
    Iterable<int> numbers, {
    List<String> cancelledLabels = const [],
  }) async {
    final list = numbers.toSet().toList()..sort();
    if (list.isEmpty) return const [];
    final now = DateTime.now();
    final rows = <int, Map>{};
    for (var i = 0; i < list.length; i += 100) {
      final chunk = list.skip(i).take(100);
      final j = await glab.api(
        '$_project/issues?${_query({
          'iids[]': [for (final n in chunk) '$n'],
          'state': 'all',
          'per_page': '100',
        })}',
      );
      for (final r in (j is List ? j : const []).whereType<Map>()) {
        if (_int(r['iid']) case final n?) rows[n] = r;
      }
    }
    final cancelled = {for (final l in cancelledLabels) l.toLowerCase()};
    final out = <IssueStatus>[];
    for (var i = 0; i < list.length; i += _parallel) {
      out.addAll(
        await Future.wait([
          for (final n in list.skip(i).take(_parallel))
            rows[n] == null
                ? Future.value(IssueStatus.notFound(n, checkedAt: now))
                : _status(n, rows[n]!, cancelled, now),
        ]),
      );
    }
    return out;
  }

  Future<IssueStatus> _status(
    int n,
    Map row,
    Set<String> cancelledLabels,
    DateTime now,
  ) async {
    final mrs = await glab.api('$_project/issues/$n/closed_by');
    return statusOf(
      n,
      row,
      mrs: mrs is List ? mrs.whereType<Map>().toList() : const [],
      cancelledLabels: cancelledLabels,
      checkedAt: now,
      notes: () async {
        final j = await glab.api(
          '$_project/issues/$n/notes?sort=desc&order_by=created_at&per_page=50',
        );
        return j is List ? j.whereType<Map>().toList() : const [];
      },
    );
  }

  /// The status of one issue from its row, the MRs of `closed_by` and,
  /// only for a closed issue without a merged MR or a cancelled label, its
  /// notes.
  static Future<IssueStatus> statusOf(
    int n,
    Map row, {
    required List<Map> mrs,
    Set<String> cancelledLabels = const {},
    Future<List<Map>> Function()? notes,
    DateTime? checkedAt,
  }) async {
    final issue = parseIssue(row);
    if (issue == null) return IssueStatus.notFound(n, checkedAt: checkedAt);
    if (!issue.closed) {
      final open = mrs
          .where((m) => _str(m['state']) == 'opened')
          .map((m) => _int(m['iid']))
          .whereType<int>()
          .firstOrNull;
      return IssueStatus(
        number: n,
        lifecycle: open == null ? IssueLifecycle.open : IssueLifecycle.inReview,
        changeRequest: open,
        checkedAt: checkedAt,
      );
    }
    final merged = mrs.where((m) => _str(m['state']) == 'merged').toList()
      ..sort((a, b) => _str(a['merged_at']).compareTo(_str(b['merged_at'])));
    IssueStatus closed(IssueLifecycle l, {int? mr, int? dup}) => IssueStatus(
      number: n,
      lifecycle: l,
      closedAt: issue.closedAt,
      closedBy: issue.closedBy,
      changeRequest: mr,
      duplicateOf: dup,
      checkedAt: checkedAt,
    );
    if (merged.isNotEmpty) {
      return closed(IssueLifecycle.merged, mr: _int(merged.last['iid']));
    }
    if (issue.labels.any(
      (l) => cancelledLabels.contains(l.name.toLowerCase()),
    )) {
      return closed(IssueLifecycle.cancelled);
    }
    if (notes != null) {
      for (final note in await notes()) {
        if (note['system'] != true) continue;
        final m = _duplicateNote.firstMatch(_str(note['body']));
        if (m == null) continue;
        return closed(
          IssueLifecycle.duplicate,
          dup: m.group(1)!.isEmpty ? int.tryParse(m.group(2)!) : null,
        );
      }
    }
    return closed(IssueLifecycle.completed);
  }

  /// The labels of the project and its groups.
  @override
  Future<List<GhLabel>> labels() async {
    final out = <GhLabel>[];
    for (var page = 1; page <= 5; page++) {
      final j = await glab.api(
        '$_project/labels?per_page=100&page=$page&include_ancestor_groups=true',
      );
      final rows = j is List ? j.whereType<Map>().toList() : const <Map>[];
      for (final l in rows) {
        if (_str(l['name']).isNotEmpty) {
          out.add(
            GhLabel(
              _str(l['name']),
              color: _str(l['color']).replaceFirst('#', ''),
            ),
          );
        }
      }
      if (rows.length < 100) break;
    }
    return out;
  }

  /// Titles of the active milestones (the project's and its groups').
  @override
  Future<List<String>> milestones() async {
    final j = await glab.api(
      '$_project/milestones?state=active&include_ancestors=true&per_page=100',
    );
    return [
      if (j is List)
        for (final m in j.whereType<Map>())
          if (_str(m['title']).isNotEmpty) _str(m['title']),
    ];
  }

  /// Usernames of the project's members.
  @override
  Future<List<String>> assignees() async {
    final j = await glab.api('$_project/users?per_page=100');
    return [
      if (j is List)
        for (final a in j.whereType<Map>())
          if (_str(a['username']).isNotEmpty) _str(a['username']),
    ];
  }

  /// Path, issues on or off and the default branch.
  @override
  Future<GhRepoInfo> info() async {
    final j = await glab.api(_project);
    if (j is! Map) {
      throw const GlabException('resposta inválida do glab api projects');
    }
    final branch = _str(j['default_branch']);
    return GhRepoInfo(
      nameWithOwner: _str(j['path_with_namespace']).isEmpty
          ? repo
          : _str(j['path_with_namespace']),
      hasIssuesEnabled:
          j['issues_enabled'] != false &&
          j['issues_access_level'] != 'disabled',
      defaultBranch: branch.isEmpty ? null : branch,
    );
  }

  Future<int?> _milestoneId(String title, {bool create = false}) async {
    final j = await glab.api(
      '$_project/milestones?${_query({'title': title, 'include_ancestors': 'true'})}',
    );
    for (final m in (j is List ? j : const []).whereType<Map>()) {
      if (_str(m['title']) == title) return _int(m['id']);
    }
    if (!create) return null;
    final made = await glab.api('$_project/milestones', [
      '-X',
      'POST',
      '-f',
      'title=$title',
    ]);
    return made is Map ? _int(made['id']) : null;
  }

  @override
  Future<void> ensureMilestone(String title) async {
    if (title.trim().isEmpty) return;
    await _milestoneId(title.trim(), create: true);
  }

  /// Creates the labels of [names] the project lacks (GitLab requires a
  /// color).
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
        await glab.api('$_project/labels', [
          '-X',
          'POST',
          '-f',
          'name=$name',
          '-f',
          'color=#ededed',
        ]);
      } on GlabException catch (e) {
        if (!'${e.stderr}'.toLowerCase().contains('already exists')) rethrow;
      }
    }
  }

  /// The issue (open or closed) whose description carries [marker]; the
  /// lowest number when there are several.
  @override
  Future<int?> findByMarker(String marker) async {
    final key = marker.trim();
    if (key.isEmpty) return null;
    final j = await glab.api(
      '$_project/issues?${_query({'search': key, 'in': 'description', 'state': 'all', 'per_page': '50'})}',
    );
    final found = [
      for (final i in (j is List ? j : const []).whereType<Map>())
        if (parseIssue(i) case final issue?)
          if (issue.body.contains(marker)) issue.number,
    ]..sort();
    return found.firstOrNull;
  }

  @override
  String issueUrl(int number) => '$webBase/$repo/-/issues/$number';

  @override
  String blobUrl(String ref, String path) =>
      '$webBase/$repo/-/blob/$ref/${encodeRepoPath(path)}';

  @override
  String rawUrl(String sha, String path) =>
      '$webBase/$repo/-/raw/$sha/${encodeRepoPath(path)}';
}
