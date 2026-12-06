import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/git/gh_cli.dart';
import '../../core/git/gh_issues.dart';
import '../../core/git/glab_cli.dart';
import '../../core/git/glab_issues.dart';
import '../../core/git/issue_host.dart' show IssueHostClient, IssueHostKind;
import '../../core/git/git_service.dart';
import '../../data/db/app_database.dart' show Workspace;
import '../project/project_config.dart';
import '../review/review_host.dart';

/// Why the issues of a workspace cannot be used (SPEC-074 R2), the same
/// diagnosis the Review gives for a PR. Since SPEC-116 the GitLab is a host
/// like the GitHub: [ghMissing] and [ghLoggedOut] name the CLI of the host
/// (`gh` or `glab`, see [IssueAvailability.host]).
enum IssueProblem {
  noRemote,
  chooseRemote,
  localRemote,
  invalidRemote,
  otherHost,

  /// The CLI of the host (`gh` / `glab`) is not installed.
  ghMissing,

  /// The CLI of the host is not logged in on the host.
  ghLoggedOut,
  network,
  issuesDisabled,
  error,
}

/// Whether "Importar issues", "Criar issue", the `Closes #N` and the
/// progress comment can talk to GitHub or GitLab.
@immutable
class IssueAvailability {
  const IssueAvailability.ok({
    required this.repo,
    this.remote,
    this.defaultBranch,
    this.account,
    this.host = IssueHostKind.github,
    this.hostname,
  }) : available = true,
       problem = null,
       reason = null,
       installUrl = null;

  const IssueAvailability.unavailable(
    this.problem,
    this.reason, {
    this.repo,
    this.remote,
    this.installUrl,
    this.host,
    this.hostname,
  }) : available = false,
       defaultBranch = null,
       account = null;

  final bool available;
  final IssueProblem? problem;

  /// SPEC-116 R1 · GitHub or GitLab; null when the host is unknown.
  final IssueHostKind? host;

  /// SPEC-116 · `github.com`, `gitlab.com` or a self-hosted instance (null =
  /// the default host of [host]).
  final String? hostname;

  /// `github.com` / `gitlab.com` / the instance.
  String get hostName =>
      hostname ?? (host == IssueHostKind.gitlab ? 'gitlab.com' : 'github.com');

  /// `https://<host>`.
  String get webBase => 'https://$hostName';

  /// GitHub or GitLab, for the texts.
  String get hostLabel => (host ?? IssueHostKind.github).label;

  /// `gh` or `glab`.
  String get cli => (host ?? IssueHostKind.github).cli;

  /// What "Fazer login" copies.
  String get loginCommand => host == IssueHostKind.gitlab
      ? 'glab auth login --hostname $hostName'
      : hostName == 'github.com'
      ? 'gh auth login'
      : 'gh auth login --hostname $hostName';

  /// The settings page where the issues are turned on.
  String? get settingsUrl => repo == null
      ? null
      : host == IssueHostKind.gitlab
      ? '$webBase/$repo/edit'
      : '$webBase/$repo/settings';

  /// The tooltip of the disabled button and the text of the dialog.
  final String? reason;

  /// `owner/name` on GitHub, `group/sub/name` on GitLab (null when
  /// unknown).
  final String? repo;
  final String? remote;

  /// The branch a merge into closes the issue (R8).
  final String? defaultBranch;

  /// Login of the `gh` / `glab` account.
  final String? account;

  /// `gh` / `glab` missing: the link of "Como instalar".
  final String? installUrl;

  /// Short title of the problem, for the dialog (R2).
  String get title => switch (problem) {
    null => 'Issues disponíveis',
    IssueProblem.ghMissing => 'O $hostLabel CLI ($cli) não está instalado',
    IssueProblem.ghLoggedOut => 'O $cli não está logado em $hostName',
    IssueProblem.issuesDisabled =>
      'As issues estão desligadas em ${repo ?? 'este repositório'}',
    IssueProblem.noRemote => 'O repositório não tem remote',
    IssueProblem.network => 'Não deu para falar com o $hostLabel',
    _ => 'Issues indisponíveis',
  };

  /// Web address of the issue [number] (null without a repository).
  String? issueUrl(int number) => repo == null
      ? null
      : host == IssueHostKind.gitlab
      ? '$webBase/$repo/-/issues/$number'
      : '$webBase/$repo/issues/$number';
}

/// `owner/name` of a GitHub remote URL (null when it is not one).
String? githubRepoOf(String remoteUrl) {
  final url = reviewRepositoryUrl(remoteUrl);
  if (url == null) return null;
  final uri = Uri.parse(url);
  final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (parts.length < 2) return null;
  return '${parts[0]}/${parts[1]}';
}

/// `group/subgroup/name` of a GitLab remote URL (null when it is not one).
String? gitlabProjectOf(String remoteUrl) {
  final url = reviewRepositoryUrl(remoteUrl);
  if (url == null) return null;
  final parts = Uri.parse(url).pathSegments.where((s) => s.isNotEmpty).toList();
  if (parts.length < 2) return null;
  return parts.join('/');
}

/// The remote of the workspace: the upstream of the current branch, else
/// `origin`, else the only one.
Future<String?> _remoteOf(GitService git, List<String> names) async {
  String? upstream;
  try {
    final branch = await git.currentBranch();
    if (branch != null) {
      upstream = (await git.git(['config', '--get', 'branch.$branch.remote']))
          .trim();
    }
  } on GitException {
    /* no upstream */
  }
  return chooseReviewRemote(names, upstream: upstream) ??
      (names.contains('origin') ? 'origin' : null);
}

/// The diagnosis of R2 for the repository at [root]: the remote, its host,
/// the `gh` (installed, logged in) and the issues of the repository. Needs
/// no session or worktree.
Future<IssueAvailability> issueAvailability({
  required String root,
  required GitService git,
  required GhCli gh,
  required ProjectConfig config,
}) async {
  try {
    return await _availability(root: root, git: git, gh: gh, config: config);
  } on Exception catch (e) {
    // A folder that is not there, `git` missing…: the reason, not a crash.
    return IssueAvailability.unavailable(IssueProblem.error, '$e');
  }
}

Future<IssueAvailability> _availability({
  required String root,
  required GitService git,
  required GhCli gh,
  required ProjectConfig config,
}) async {
  final List<String> names;
  try {
    names = (await git.git(['remote']))
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  } on GitException catch (e) {
    return IssueAvailability.unavailable(IssueProblem.error, '$e');
  }
  if (names.isEmpty) {
    return const IssueAvailability.unavailable(
      IssueProblem.noRemote,
      'O repositório não tem remote (git remote add origin …). As issues '
      'vêm do GitHub ou do GitLab.',
    );
  }
  final remote = await _remoteOf(git, names);
  if (remote == null) {
    return const IssueAvailability.unavailable(
      IssueProblem.chooseRemote,
      'O repositório tem vários remotes e nenhum se chama origin: escolha o '
      'remote no Review.',
    );
  }
  final String url;
  try {
    url = (await git.git(['remote', 'get-url', remote])).trim();
  } on GitException catch (e) {
    return IssueAvailability.unavailable(IssueProblem.error, '$e');
  }
  final hostname = remoteHost(url);
  final host = detectReviewHost(url, config);
  if (host != 'github' && host != 'gitlab') {
    return IssueAvailability.unavailable(
      switch (remoteKind(url)) {
        RemoteKind.local => IssueProblem.localRemote,
        RemoteKind.invalid => IssueProblem.invalidRemote,
        RemoteKind.hosted => IssueProblem.otherHost,
      },
      switch (remoteKind(url)) {
        RemoteKind.local =>
          'O remote $remote aponta para um caminho local ($url); as issues '
              'exigem um repositório no GitHub ou no GitLab.',
        RemoteKind.invalid =>
          'O remote $remote tem URL inválida ($url). Corrija com git remote '
              'set-url $remote <url>.',
        RemoteKind.hosted =>
          'O remote $remote está em $hostname: importar e criar issues vale '
              'para GitHub e GitLab. Para instância própria, configure '
              'hospedagem: {host: $hostname, tipo: github|gitlab} no '
              'config.yml.',
      },
      remote: remote,
    );
  }
  if (host == 'gitlab') {
    return _gitlabAvailability(
      root: root,
      runner: gh.runner,
      remote: remote,
      url: url,
      hostname: hostname!,
    );
  }
  final repo = githubRepoOf(url);
  final a = await GithubHost(gh.runner).availability(root, hostname!);
  if (!a.available) {
    return IssueAvailability.unavailable(
      switch (a.problem) {
        HostProblem.missing => IssueProblem.ghMissing,
        HostProblem.authentication => IssueProblem.ghLoggedOut,
        HostProblem.network => IssueProblem.network,
        _ => IssueProblem.error,
      },
      switch (a.problem) {
        HostProblem.missing =>
          'O GitHub CLI (gh) não está instalado. O app usa o gh para ler e '
              'criar issues, como já faz com os PRs.',
        HostProblem.authentication =>
          'O gh não está logado em $hostname. Rode gh auth login no '
              'terminal e confira de novo.',
        _ => a.reason ?? 'Não deu para verificar o gh.',
      },
      repo: repo,
      remote: remote,
      installUrl: a.installUrl,
      host: IssueHostKind.github,
      hostname: hostname,
    );
  }
  if (repo == null) {
    return IssueAvailability.unavailable(
      IssueProblem.invalidRemote,
      'Não deu para ler o repositório do remote $remote ($url).',
      remote: remote,
      host: IssueHostKind.github,
      hostname: hostname,
    );
  }
  try {
    final info = await GhIssues(gh, repo: repo, hostname: hostname).info();
    if (!info.hasIssuesEnabled) {
      return IssueAvailability.unavailable(
        IssueProblem.issuesDisabled,
        'As issues estão desligadas em ${info.nameWithOwner}. Ligue em '
        'Settings › Features do repositório e confira de novo.',
        repo: info.nameWithOwner,
        remote: remote,
        host: IssueHostKind.github,
        hostname: hostname,
      );
    }
    final auth = await gh.ghAuthStatus(hostname: hostname);
    return IssueAvailability.ok(
      repo: info.nameWithOwner,
      remote: remote,
      defaultBranch: info.defaultBranch,
      account: auth.account,
      hostname: hostname,
    );
  } on GhException catch (e) {
    if (e.cliMissing) {
      return _cliMissing(IssueHostKind.github, repo, remote, hostname);
    }
    return IssueAvailability.unavailable(
      IssueProblem.network,
      'Não deu para ler o repositório $repo no GitHub: $e',
      repo: repo,
      remote: remote,
      host: IssueHostKind.github,
      hostname: hostname,
    );
  }
}

/// The GitLab side of the diagnosis (SPEC-116 R3): `glab` installed and
/// logged in on the host (the Review's check), then the project and its
/// issues.
Future<IssueAvailability> _gitlabAvailability({
  required String root,
  required CliRunner runner,
  required String remote,
  required String url,
  required String hostname,
}) async {
  final repo = gitlabProjectOf(url);
  var a = await GitlabHost(runner).availability(root, hostname);
  // `glab auth status` of glab 1.36 says "Invalid token provided" for an
  // OAuth login whose token the API still takes: the API has the last word.
  if (!a.available &&
      a.problem == HostProblem.authentication &&
      await _glabApiAnswers(runner, root, hostname)) {
    a = const HostAvailability(false, problem: HostProblem.unsupported);
  }
  // The Review answers "unsupported" for a logged-in glab (its MRs are
  // DT-55): the issues work.
  if (!a.available && a.problem != HostProblem.unsupported) {
    final reason = (a.reason ?? 'Não deu para verificar o glab.')
        .split('\n')
        .first;
    return IssueAvailability.unavailable(
      switch (a.problem) {
        HostProblem.missing => IssueProblem.ghMissing,
        HostProblem.authentication => IssueProblem.ghLoggedOut,
        HostProblem.network => IssueProblem.network,
        _ => IssueProblem.error,
      },
      switch (a.problem) {
        HostProblem.missing =>
          'O GitLab CLI (glab) não está instalado. O app usa o glab para ler '
              'e criar issues no GitLab.',
        HostProblem.authentication =>
          'O glab não está logado em $hostname. Rode glab auth login '
              '--hostname $hostname no terminal e confira de novo.',
        _ => reason,
      },
      repo: repo,
      remote: remote,
      installUrl: a.installUrl,
      host: IssueHostKind.gitlab,
      hostname: hostname,
    );
  }
  if (repo == null) {
    return IssueAvailability.unavailable(
      IssueProblem.invalidRemote,
      'Não deu para ler o projeto do remote $remote ($url).',
      remote: remote,
      host: IssueHostKind.gitlab,
      hostname: hostname,
    );
  }
  final glab = GlabCli(runner, cwd: root, hostname: hostname);
  try {
    final info = await GlabIssues(glab, repo: repo).info();
    if (!info.hasIssuesEnabled) {
      return IssueAvailability.unavailable(
        IssueProblem.issuesDisabled,
        'As issues estão desligadas em ${info.nameWithOwner}. Ligue em '
        'Settings › General › Visibility do projeto e confira de novo.',
        repo: info.nameWithOwner,
        remote: remote,
        host: IssueHostKind.gitlab,
        hostname: hostname,
      );
    }
    return IssueAvailability.ok(
      repo: info.nameWithOwner,
      remote: remote,
      defaultBranch: info.defaultBranch,
      account: await glab.account(),
      host: IssueHostKind.gitlab,
      hostname: hostname,
    );
  } on GlabException catch (e) {
    if (e.cliMissing) {
      return _cliMissing(IssueHostKind.gitlab, repo, remote, hostname);
    }
    return IssueAvailability.unavailable(
      IssueProblem.network,
      'Não deu para ler o projeto $repo no GitLab: $e',
      repo: repo,
      remote: remote,
      host: IssueHostKind.gitlab,
      hostname: hostname,
    );
  }
}

/// The CLI of [host] went missing after the first check (R3): "não está
/// instalado", never "não deu para falar com o GitHub".
IssueAvailability _cliMissing(
  IssueHostKind host,
  String? repo,
  String remote,
  String hostname,
) => IssueAvailability.unavailable(
  IssueProblem.ghMissing,
  host == IssueHostKind.gitlab
      ? 'O GitLab CLI (glab) não está instalado. O app usa o glab para ler '
            'e criar issues no GitLab.'
      : 'O GitHub CLI (gh) não está instalado. O app usa o gh para ler e '
            'criar issues, como já faz com os PRs.',
  repo: repo,
  remote: remote,
  installUrl: host == IssueHostKind.gitlab
      ? 'https://gitlab.com/gitlab-org/cli#installation'
      : 'https://github.com/cli/cli#installation',
  host: host,
  hostname: hostname,
);

/// Whether `glab api user` answers on [hostname] (the login works).
Future<bool> _glabApiAnswers(
  CliRunner runner,
  String root,
  String hostname,
) async {
  try {
    await GlabCli(runner, cwd: root, hostname: hostname).api('user');
    return true;
  } on GlabException {
    return false;
  }
}

/// The diagnosis of a workspace (by its root path); "Conferir de novo"
/// invalidates it.
final issueAvailabilityProvider =
    FutureProvider.family<IssueAvailability, String>((ref, root) async {
      final config = await ref.watch(projectConfigProvider(root).future);
      return issueAvailability(
        root: root,
        git: ref.read(gitServiceFactoryProvider)(root),
        gh: ref.read(ghCliFactoryProvider)(root),
        config: config,
      );
    });

/// The client of an available diagnosis [a] (null when unavailable):
/// [GhIssues] on GitHub, [GlabIssues] on GitLab (SPEC-116 R1).
IssueHostClient? issueClientFor(
  IssueAvailability a, {
  required CliRunner runner,
  required String root,
}) {
  if (!a.available || a.repo == null) return null;
  return switch (a.host) {
    IssueHostKind.gitlab => GlabIssues(
      GlabCli(runner, cwd: root, hostname: a.hostName),
      repo: a.repo!,
    ),
    _ => GhIssues(
      GhCli(runner, cwd: root),
      repo: a.repo!,
      hostname: a.hostName,
    ),
  };
}

/// The GitHub client of [ws] with its diagnosis; null off GitHub. Kept for
/// the SPEC-074 callers: new code uses [issueClientOf].
Future<(GhIssues?, IssueAvailability)> githubIssuesOf(
  Ref ref,
  Workspace ws,
) async {
  final (client, a) = await issueClientOf(ref, ws);
  return (client is GhIssues ? client : null, a);
}

/// SPEC-116 · o cliente de issues do workspace, no GitHub ou no GitLab, com
/// o diagnóstico; o cliente é null sem hospedagem (R1–R3). As tarefas
/// chamam [issueClientOf] e, nos testes, sobrescrevem
/// [issueClientResolverProvider].
typedef IssueClientResolver =
    Future<(IssueHostClient?, IssueAvailability)> Function(
      Ref ref,
      Workspace ws,
    );

final issueClientResolverProvider = Provider<IssueClientResolver>(
  (ref) => (ref, ws) async {
    final a = await ref.read(issueAvailabilityProvider(ws.path).future);
    return (
      issueClientFor(a, runner: ref.read(cliRunnerProvider), root: ws.path),
      a,
    );
  },
);

Future<(IssueHostClient?, IssueAvailability)> issueClientOf(
  Ref ref,
  Workspace ws,
) => ref.read(issueClientResolverProvider)(ref, ws);

/// A [Ref] for widgets: [issueClientOfWidget] goes through the same
/// [issueClientResolverProvider] the services use.
final _issueRefProvider = Provider<Ref>((ref) => ref);

/// [issueClientOf] from a widget.
Future<(IssueHostClient?, IssueAvailability)> issueClientOfWidget(
  WidgetRef ref,
  Workspace ws,
) => issueClientOf(ref.read(_issueRefProvider), ws);
