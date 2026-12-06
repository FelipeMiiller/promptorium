import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/core/git/gh_cli.dart';
import 'package:promptorium/core/git/gh_issues.dart';
import 'package:promptorium/core/git/issue_host.dart';

import 'fake_issues.dart';

/// SPEC-116 · GhIssues as the GitHub [IssueHostClient].
void main() {
  GhIssues issuesOf(FakeIssuesGh fake, {String hostname = 'github.com'}) =>
      GhIssues(
        GhCli(fake.call, cwd: '/r'),
        repo: fake.repo,
        hostname: hostname,
      );

  test('it is the GitHub client and GhException an IssueHostException', () {
    final client = issuesOf(FakeIssuesGh());
    expect(client, isA<IssueHostClient>());
    expect(client.kind, IssueHostKind.github);
    expect(client.webBase, 'https://github.com');
    expect(const GhException('x'), isA<IssueHostException>());
  });

  test(
    'statuses: one query with stateReason, the closer and the open PRs',
    () async {
      final fake = FakeIssuesGh()
        ..add(1, 'aberta')
        ..add(2, 'em PR')
        ..add(3, 'reaberta')
        ..add(4, 'mergeada', state: 'closed', closedAt: '2026-12-02T10:00:00Z')
        ..add(5, 'à mão', state: 'closed')
        ..add(6, 'cancelada', state: 'closed')
        ..add(7, 'duplicada', state: 'closed')
        ..add(8, 'PR', pr: true);
      fake
        ..openPr[2] = 480
        ..stateReason[3] = 'REOPENED'
        ..closedByPr[4] = 471
        ..closedByLogin[4] = 'mayron'
        ..stateReason[6] = 'NOT_PLANNED'
        ..stateReason[7] = 'DUPLICATE'
        ..duplicateOf[7] = 452;
      final s = await issuesOf(fake).statuses([8, 7, 6, 5, 4, 3, 2, 1, 404]);
      expect(fake.ghCalls.where((a) => a[1] == 'graphql'), hasLength(1));
      expect(
        s.map(
          (x) => (
            x.number,
            x.lifecycle,
            x.changeRequest,
            x.duplicateOf,
            x.reopened,
          ),
        ),
        [
          (1, IssueLifecycle.open, null, null, false),
          (2, IssueLifecycle.inReview, 480, null, false),
          (3, IssueLifecycle.open, null, null, true),
          (4, IssueLifecycle.merged, 471, null, false),
          (5, IssueLifecycle.completed, null, null, false),
          (6, IssueLifecycle.cancelled, null, null, false),
          (7, IssueLifecycle.duplicate, null, 452, false),
          (8, IssueLifecycle.notFound, null, null, false),
          (404, IssueLifecycle.notFound, null, null, false),
        ],
      );
      expect(s[3].closedBy, 'mayron');
      expect(s[3].closedAt, DateTime.utc(2026, 12, 2, 10));
      expect(s.every((x) => x.checkedAt != null), isTrue);
      final query = fake.ghCalls.last.firstWhere((a) => a.startsWith('query='));
      expect(query, contains('stateReason'));
      expect(query, contains('closedByPullRequestsReferences'));
    },
  );

  test(
    'editBody goes by file through gh api PATCH (not gh issue edit)',
    () async {
      final fake = FakeIssuesGh()..add(5, 'Pix');
      final body = 'Corpo\n' * 200;
      await issuesOf(fake).editBody(5, body);
      final args = fake.ghCalls.last;
      expect(args.take(4), [
        'api',
        '-X',
        'PATCH',
        'repos/ana-souza/loja-da-ana/issues/5',
      ]);
      expect(args[4], '-F');
      expect(args[5], startsWith('body=@'));
      expect(fake.fileBodies.single, body);
      expect(fake.issues[5]!['body'], body);
    },
  );

  test('comment creates a new comment each time', () async {
    final fake = FakeIssuesGh()..add(5, 'Pix');
    final a = await issuesOf(fake).comment(5, 'Spec atualizada: R3 mudou');
    final b = await issuesOf(fake).comment(5, 'Telas atualizadas: 2 novas');
    expect(a, isNot(b));
    expect(fake.comments[5], hasLength(2));
  });

  test(
    'ensureMilestone and ensureLabels create only what is missing',
    () async {
      final fake = FakeIssuesGh();
      await issuesOf(fake).ensureMilestone('v1.2');
      expect(fake.writes, isEmpty);
      expect(fake.ghCalls.last.last, contains('state=all'));
      await issuesOf(fake).ensureMilestone('0.30.0');
      expect(fake.milestoneTitles.last, '0.30.0');

      await issuesOf(fake).ensureLabels(['Bug', 'spec', 'enhancement', '']);
      expect(fake.createdLabels, ['spec']);
    },
  );

  test('findByMarker searches the body and checks the marker', () async {
    const marker = SpecIssueMarker('SPEC-116');
    final fake = FakeIssuesGh()
      ..add(
        480,
        'b',
        body: 'x\n${const SpecIssueMarker('SPEC-116', sha: 'ab').render()}',
      )
      ..add(474, 'a', body: '${marker.render()}\ncorpo')
      ..add(475, 'c', body: '<!-- promptorium:spec SPEC-1160 -->');
    expect(await issuesOf(fake).findByMarker(marker.searchKey), 474);
    expect(
      fake.ghCalls.last,
      contains(
        'q="promptorium:spec SPEC-116" in:body repo:ana-souza/loja-da-ana '
        'is:issue',
      ),
    );
    expect(
      await issuesOf(fake).findByMarker('promptorium:spec SPEC-9 '),
      isNull,
    );
  });

  test('URLs: issue, blob and raw', () {
    final client = issuesOf(FakeIssuesGh());
    expect(
      client.issueUrl(474),
      'https://github.com/ana-souza/loja-da-ana/issues/474',
    );
    expect(
      client.blobUrl('spec/116', 'docs/specs/SPEC-116.md'),
      'https://github.com/ana-souza/loja-da-ana/blob/spec/116/docs/specs/SPEC-116.md',
    );
    expect(
      client.rawUrl('abc', 'docs/mockups/spec-116/1 nova.png'),
      'https://github.com/ana-souza/loja-da-ana/blob/abc/docs/mockups/spec-116/1%20nova.png?raw=true',
    );
  });

  test(
    'GitHub Enterprise: --hostname on gh api, host/owner/name on --repo',
    () async {
      final fake = FakeIssuesGh()..add(5, 'Pix');
      final client = issuesOf(fake, hostname: 'git.empresa.com');
      await client.view(5);
      expect(fake.ghCalls.last, [
        'api',
        '--hostname',
        'git.empresa.com',
        'repos/ana-souza/loja-da-ana/issues/5',
      ]);
      await client.labels();
      expect(
        fake.ghCalls.last,
        contains('git.empresa.com/ana-souza/loja-da-ana'),
      );
      expect(
        client.issueUrl(5),
        'https://git.empresa.com/ana-souza/loja-da-ana/issues/5',
      );
    },
  );

  test('GhIssueState.fromStatus keeps the SPEC-074 view', () {
    final merged = GhIssueState.fromStatus(
      IssueStatus(
        number: 3,
        lifecycle: IssueLifecycle.merged,
        changeRequest: 30,
        closedAt: DateTime.utc(2026, 12),
      ),
      changeRequest: 'MR',
    );
    expect(
      (merged.found, merged.closed, merged.closedBy),
      (true, true, 'MR #30'),
    );
    final cancelled = GhIssueState.fromStatus(
      const IssueStatus(number: 4, lifecycle: IssueLifecycle.cancelled),
    );
    expect(cancelled.closedBy, 'à mão');
    final open = GhIssueState.fromStatus(
      const IssueStatus(
        number: 5,
        lifecycle: IssueLifecycle.inReview,
        changeRequest: 9,
      ),
    );
    expect((open.closed, open.closedBy), (false, null));
    expect(
      GhIssueState.fromStatus(const IssueStatus.notFound(6)).found,
      isFalse,
    );
  });
}
