import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'gh_cli.dart' show CliRunner, cliRunnerProvider;
import 'issue_host.dart' show IssueHostException;

/// A `glab` command that failed (non-zero exit, `glab` missing, bad JSON).
class GlabException implements IssueHostException {
  const GlabException(
    this.message, {
    this.arguments = const [],
    this.stderr,
    this.cliMissing = false,
  });

  @override
  final String message;
  final List<String> arguments;
  final String? stderr;

  @override
  final bool cliMissing;

  @override
  String toString() {
    final err = stderr?.trim() ?? '';
    return err.isEmpty ? message : '$message: $err';
  }
}

/// One answer of `glab api --include`: the status, the headers (lowercase
/// names) and the decoded body.
class GlabResponse {
  const GlabResponse(this.status, this.headers, this.body);

  final int? status;
  final Map<String, String> headers;
  final Object? body;

  int? header(String name) => int.tryParse(headers[name.toLowerCase()] ?? '');
}

/// A thin wrapper of the GitLab CLI (SPEC-116 R1). Every call runs in
/// [cwd] (the repository) and every `glab api` names [hostname], so a
/// self-hosted instance (`hospedagem:` in the config) works the same.
class GlabCli {
  GlabCli(this._run, {required this.cwd, this.hostname = 'gitlab.com'});

  final CliRunner _run;
  final String cwd;

  /// `gitlab.com` or the host of a self-hosted GitLab.
  final String hostname;

  CliRunner get runner => _run;

  Future<ProcessResult> _raw(List<String> args) async {
    try {
      return await _run('glab', args, workingDirectory: cwd);
    } on ProcessException catch (e) {
      throw GlabException(
        'glab não encontrado',
        arguments: args,
        stderr: e.message,
        cliMissing: true,
      );
    }
  }

  /// `glab <args>`, stdout. Throws [GlabException].
  Future<String> glab(List<String> args) async {
    final r = await _raw(args);
    if (r.exitCode != 0) {
      final err = '${r.stderr}'.trim();
      // 127: the shell did not find the command (a wrapper of `glab` that
      // lost it, SPEC-116 R3).
      if (r.exitCode == 127) {
        throw GlabException(
          'glab não encontrado',
          arguments: args,
          stderr: err,
          cliMissing: true,
        );
      }
      throw GlabException(
        'glab ${args.take(2).join(' ')} falhou',
        arguments: args,
        stderr: err.isEmpty ? '${r.stdout}'.trim() : err,
      );
    }
    return '${r.stdout}';
  }

  /// The arguments of `glab api <endpoint> …` on [hostname].
  List<String> apiArgs(String endpoint, [List<String> rest = const []]) => [
    'api',
    endpoint,
    '--hostname',
    hostname,
    ...rest,
  ];

  /// `glab api <endpoint> <rest>`, the JSON of the answer.
  Future<Object?> api(String endpoint, [List<String> rest = const []]) async {
    final args = apiArgs(endpoint, rest);
    final out = await glab(args);
    try {
      return jsonDecode(out.trim().isEmpty ? 'null' : out);
    } on FormatException {
      throw GlabException('resposta inválida do glab', arguments: args);
    }
  }

  /// `glab api --include <endpoint>`: the headers too (`X-Total`,
  /// `X-Next-Page`), for the pages of "Importar issues".
  Future<GlabResponse> apiWithHeaders(String endpoint) async {
    final args = apiArgs(endpoint, const ['--include']);
    return parseIncluded(await glab(args), args);
  }

  /// Splits the output of `glab api --include` into status, headers and
  /// body.
  static GlabResponse parseIncluded(
    String out, [
    List<String> args = const [],
  ]) {
    final text = out.replaceAll('\r\n', '\n');
    final cut = text.indexOf('\n\n');
    final head = cut < 0 ? '' : text.substring(0, cut);
    final rest = cut < 0 ? text : text.substring(cut + 2);
    final lines = head.split('\n');
    final status = lines.isEmpty
        ? null
        : int.tryParse(
            RegExp(r'^HTTP/\S+\s+(\d+)').firstMatch(lines.first)?.group(1) ??
                '',
          );
    final headers = <String, String>{
      for (final l in lines.skip(1))
        if (l.contains(':'))
          l.substring(0, l.indexOf(':')).trim().toLowerCase(): l
              .substring(l.indexOf(':') + 1)
              .trim(),
    };
    try {
      return GlabResponse(
        status,
        headers,
        jsonDecode(rest.trim().isEmpty ? 'null' : rest),
      );
    } on FormatException {
      throw GlabException('resposta inválida do glab', arguments: args);
    }
  }

  /// Login of the `glab` account on [hostname] (`glab auth status`), null
  /// when unknown.
  Future<String?> account() async {
    try {
      final r = await _raw(['auth', 'status', '--hostname', hostname]);
      final out = '${r.stdout}\n${r.stderr}';
      return RegExp(r'as\s+(\S+)').firstMatch(out)?.group(1);
    } on GlabException {
      return null;
    }
  }
}

/// A [GlabCli] for a repository folder on a host.
final glabCliFactoryProvider =
    Provider<GlabCli Function(String cwd, {String hostname})>((ref) {
      final run = ref.watch(cliRunnerProvider);
      return (cwd, {hostname = 'gitlab.com'}) =>
          GlabCli(run, cwd: cwd, hostname: hostname);
    });
