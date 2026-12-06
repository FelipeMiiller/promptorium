import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/core/git/glab_cli.dart';
import 'package:promptorium/core/git/glab_issues.dart';
import 'package:promptorium/core/git/issue_host.dart';

import 'fake_glab.dart';

void main() {
  GlabIssues issuesOf(FakeGlab fake) => GlabIssues(
    GlabCli(fake.call, cwd: '/r', hostname: fake.hostname),
    repo: fake.project,
  );

  const pid = 'projects/ana%2Flojas%2Floja-da-ana';

  test('every call names the project URL-encoded and the host', () async {
    final fake = FakeGlab(hostname: 'git.empresa.com')..add(3, 'Pix');
    final i = await issuesOf(fake).view(3);
    expect(i.title, 'Pix');
    expect(fake.glabCalls.last, [
      'api',
      '$pid/issues/3',
      '--hostname',
      'git.empresa.com',
    ]);
    expect(issuesOf(fake).kind, IssueHostKind.gitlab);
    expect(issuesOf(fake).webBase, 'https://git.empresa.com');
  });

  test('list: filters in the query, pages of 50 with X-Total', () async {
    final fake = FakeGlab();
    for (var n = 1; n <= 58; n++) {
      fake.add(n, 'Issue $n', labels: n.isEven ? ['bug'] : []);
    }
    final first = await issuesOf(fake).list();
    expect(first.issues, hasLength(50));
    expect(first.issues.first.number, 58);
    expect(first.total, 58);
    expect(first.nextCount, 8);
    expect(fake.glabCalls.last, contains('--include'));
    final second = await issuesOf(fake).list(page: 2);
    expect(second.issues, hasLength(8));
    expect(second.hasMore, isFalse);

    final client = issuesOf(fake);
    final q = Uri.splitQueryString(
      client.listQuery(
        state: IssueStateFilter.closed,
        labels: ['bug', 'good first'],
        milestone: '0.3.0',
        assignee: IssueAssigneeFilter.none,
        search: ' cupom ',
      ),
    );
    expect(q, {
      'state': 'closed',
      'labels': 'bug,good first',
      'milestone': '0.3.0',
      'assignee_id': 'None',
      'search': 'cupom',
      'in': 'title,description',
      'order_by': 'created_at',
      'sort': 'desc',
      'per_page': '50',
      'page': '1',
    });
    expect(
      Uri.splitQueryString(
        client.listQuery(assignee: IssueAssigneeFilter.me),
      )['scope'],
      'assigned_to_me',
    );
    expect(
      Uri.splitQueryString(
        client.listQuery(
          assignee: const IssueAssigneeFilter.person('lucas'),
          state: IssueStateFilter.all,
        ),
      ),
      allOf(
        containsPair('assignee_username', 'lucas'),
        isNot(contains('state')),
      ),
    );
  });

  test('view: a GitLab issue becomes a GhIssue', () async {
    final fake = FakeGlab()
      ..add(
        12,
        'Raiz quadrada',
        description: '- [ ] a\n![t](x.png)',
        state: 'closed',
        labels: ['enhancement'],
        milestone: '0.4.0',
        closedAt: '2026-12-01T10:00:00Z',
        closedBy: 'ana',
      );
    final i = await issuesOf(fake).view(12);
    expect(i.number, 12);
    expect(i.closed, isTrue);
    expect(i.labels.map((l) => l.name), ['enhancement']);
    expect(i.milestone, '0.4.0');
    expect(i.assignees, ['ana']);
    expect(i.closedBy, 'ana');
    expect(i.checklistItems, 1);
    expect(i.images, 1);
    expect(() => issuesOf(fake).view(99), throwsA(isA<GlabException>()));
  });

  test('create: the body by file, labels, a missing milestone is created and '
      '@me becomes the user id', () async {
    final fake = FakeGlab();
    final n = await issuesOf(fake).create(
      title: 'Tecla de raiz quadrada',
      body: 'Corpo longo\n' * 50,
      labels: ['spec', 'enhancement'],
      milestone: '0.4.0',
      assignee: '@me',
    );
    expect(n, 12);
    final post = fake.glabCalls.last;
    expect(post, containsAll(['-X', 'POST', 'title=Tecla de raiz quadrada']));
    expect(post, contains('labels=spec,enhancement'));
    expect(post, contains('milestone_id=2'));
    expect(post, contains('assignee_id=7'));
    expect(post.any((a) => a.startsWith('description=@')), isTrue);
    expect(fake.fileFields['description'], 'Corpo longo\n' * 50);
    expect(fake.milestones.map((m) => m['title']), ['0.3.0', '0.4.0']);
    expect(fake.issues[12]!['milestone'], {'title': '0.4.0'});
  });

  test('editBody, comment and upsertComment', () async {
    final fake = FakeGlab()..add(5, 'Pix');
    final client = issuesOf(fake);
    await client.editBody(5, 'Novo corpo');
    expect(fake.glabCalls.last, containsAll(['-X', 'PUT', '$pid/issues/5']));
    expect(fake.issues[5]!['description'], 'Novo corpo');

    final id = await client.comment(5, 'Spec atualizada: R3 mudou');
    expect(fake.notes[5]!.single['id'], id);

    const marker = '<!-- promptorium:SPEC-003 -->';
    final c1 = await client.upsertComment(5, marker, 'v1');
    final c2 = await client.upsertComment(5, marker, 'v2');
    expect(c2, c1);
    expect(fake.notes[5], hasLength(2));
    expect(fake.notes[5]!.last['body'], '$marker\nv2');
    expect(
      fake.glabCalls.last,
      containsAll(['PUT', '$pid/issues/5/notes/$c1']),
    );
  });

  group('statuses (R19)', () {
    FakeGlab fixture() {
      final fake = FakeGlab()
        // Open, nothing linked.
        ..add(1, 'aberta')
        // Open with an open MR that closes it.
        ..add(2, 'em MR')
        // Closed by a merged MR.
        ..add(
          3,
          'mergeada',
          state: 'closed',
          closedAt: '2026-12-02T10:00:00Z',
          closedBy: 'ana',
        )
        // Closed by hand.
        ..add(4, 'à mão', state: 'closed', closedAt: '2026-12-03T10:00:00Z')
        // Closed with a cancelled label.
        ..add(5, 'cancelada', state: 'closed', labels: ["Won't fix"])
        // Closed as duplicate (/duplicate).
        ..add(6, 'duplicada', state: 'closed');
      fake.closedBy[2] = [
        {'iid': 40, 'state': 'opened'},
      ];
      fake.closedBy[3] = [
        {'iid': 30, 'state': 'merged', 'merged_at': '2026-12-01T10:00:00Z'},
        {'iid': 31, 'state': 'merged', 'merged_at': '2026-12-02T09:00:00Z'},
        {'iid': 32, 'state': 'closed'},
      ];
      fake.notes[6] = [
        {'id': 1, 'body': 'Mesmo problema do #2', 'system': false},
        {
          'id': 2,
          'body': 'marked this issue as a duplicate of #2',
          'system': true,
        },
        {'id': 3, 'body': 'closed', 'system': true},
      ];
      fake.notes[4] = [
        {'id': 4, 'body': 'closed', 'system': true},
      ];
      return fake;
    }

    test('merged, completed, cancelled by label, duplicate, in review, open '
        'and not found', () async {
      final fake = fixture();
      final s = await issuesOf(fake).statuses(
        [6, 5, 4, 3, 2, 1, 99, 1],
        cancelledLabels: const ['wontfix', "won't fix", 'cancelada'],
      );
      expect(
        s.map((x) => (x.number, x.lifecycle, x.changeRequest, x.duplicateOf)),
        [
          (1, IssueLifecycle.open, null, null),
          (2, IssueLifecycle.inReview, 40, null),
          (3, IssueLifecycle.merged, 31, null),
          (4, IssueLifecycle.completed, null, null),
          (5, IssueLifecycle.cancelled, null, null),
          (6, IssueLifecycle.duplicate, null, 2),
          (99, IssueLifecycle.notFound, null, null),
        ],
      );
      expect(s[2].closedBy, 'ana');
      expect(s[2].closedAt, DateTime.utc(2026, 12, 2, 10));
      expect(s.every((x) => x.checkedAt != null), isTrue);
      // One list call for all, closed_by per issue, notes only for the
      // closed ones without MR nor cancelled label.
      final eps = fake.endpoints.toList();
      expect(eps.where((e) => e.startsWith('$pid/issues?')), hasLength(1));
      expect(eps.where((e) => e.endsWith('/closed_by')), hasLength(6));
      expect(
        eps.where((e) => e.contains('/notes')).map((e) => e.split('/')[3]),
        unorderedEquals(['4', '6']),
      );
    });

    test('without the cancelled labels a closed issue is completed', () async {
      final s = await issuesOf(fixture()).statuses([5]);
      expect(s.single.lifecycle, IssueLifecycle.completed);
    });

    test('a duplicate of another project has no number', () async {
      final status = await GlabIssues.statusOf(
        7,
        const {'iid': 7, 'state': 'closed'},
        mrs: const [],
        notes: () async => const [
          {
            'body': 'marked this issue as a duplicate of outro/projeto#9',
            'system': true,
          },
        ],
      );
      expect(status.lifecycle, IssueLifecycle.duplicate);
      expect(status.duplicateOf, isNull);
    });

    test('empty input asks nothing; a failure throws', () async {
      final fake = fixture();
      expect(await issuesOf(fake).statuses([]), isEmpty);
      expect(fake.calls, isEmpty);
      fake.offline = true;
      expect(
        () => issuesOf(fake).statuses([1]),
        throwsA(isA<IssueHostException>()),
      );
    });
  });

  test(
    'ensureMilestone and ensureLabels create only what is missing',
    () async {
      final fake = FakeGlab();
      final client = issuesOf(fake);
      await client.ensureMilestone('0.3.0');
      expect(fake.milestones, hasLength(1));
      await client.ensureMilestone('0.5.0');
      expect(fake.milestones.last['title'], '0.5.0');

      await client.ensureLabels(['BUG', 'spec', ' ', 'spec']);
      expect(fake.labels.map((l) => l['name']), ['bug', 'enhancement', 'spec']);
      expect(fake.labels.last['color'], '#ededed');
    },
  );

  test(
    'findByMarker: the lowest issue whose description has the marker',
    () async {
      const marker = SpecIssueMarker('SPEC-003');
      final fake = FakeGlab()
        ..add(
          8,
          'b',
          description:
              'x\n${const SpecIssueMarker('SPEC-003', sha: 'ab').render()}',
        )
        ..add(4, 'a', description: '${marker.render()}\ncorpo')
        ..add(2, 'c', description: '<!-- promptorium:spec SPEC-0031 -->');
      expect(await issuesOf(fake).findByMarker(marker.searchKey), 4);
      expect(fake.endpoints.last, contains('in=description'));
      expect(
        await issuesOf(fake).findByMarker('promptorium:spec SPEC-999 '),
        isNull,
      );
    },
  );

  test('info, labels, milestones, assignees', () async {
    final fake = FakeGlab(issuesEnabled: false);
    final client = issuesOf(fake);
    final info = await client.info();
    expect(info.nameWithOwner, 'ana/lojas/loja-da-ana');
    expect(info.hasIssuesEnabled, isFalse);
    expect(info.defaultBranch, 'main');
    expect((await client.labels()).first.color, 'd73a4a');
    expect(await client.milestones(), ['0.3.0']);
    expect(await client.assignees(), ['ana', 'lucas']);
  });

  test('URLs: issue, blob and raw with the path encoded', () {
    final client = issuesOf(FakeGlab(hostname: 'git.empresa.com'));
    expect(
      client.issueUrl(12),
      'https://git.empresa.com/ana/lojas/loja-da-ana/-/issues/12',
    );
    expect(
      client.blobUrl('main', 'docs/specs/SPEC-003.md'),
      'https://git.empresa.com/ana/lojas/loja-da-ana/-/blob/main/docs/specs/SPEC-003.md',
    );
    expect(
      client.rawUrl('abc123', 'docs/mockups/spec-003/1 tela.png'),
      'https://git.empresa.com/ana/lojas/loja-da-ana/-/raw/abc123/docs/mockups/spec-003/1%20tela.png',
    );
  });

  test('parseIncluded: status, headers and body', () {
    final r = GlabCli.parseIncluded(
      'HTTP/1.1 200 OK\nX-Total: 3\nX-Next-Page: \n\n[1,2]',
    );
    expect(r.status, 200);
    expect(r.header('X-Total'), 3);
    expect(r.header('x-next-page'), isNull);
    expect(r.body, [1, 2]);
  });
}
