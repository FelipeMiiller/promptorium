import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/git/issue_host.dart';
import '../../data/db/app_database.dart';
import 'issue_create.dart';
import 'issue_screens.dart' show issueScreenTitle, replaceTelasSection;

/// SPEC-116 · the seam between the sync (T4) and the body of the issue
/// (T3). The sync only calls [IssueBodyComposer]; [issueBodyComposerProvider]
/// gives the default below, built on the `issueBodyFromSpec` of today.
/// Merging T3 swaps the default for its body builder (R7), its `## Telas`
/// section (R10) and its link switch (R13); the hash and the marker of the
/// body ([issueBodyHash], [markIssueBody]) must be the ones T3 writes when
/// it creates the issue.

/// What the body of the issue of [spec] is built from.
class IssueBodyContext {
  const IssueBodyContext({
    required this.spec,
    required this.text,
    required this.client,
    required this.ref,
    required this.screens,
    this.sha,
    this.renderedScreens = const {},
    this.fileOnRemote = true,
  });

  final Spec spec;

  /// The file of the spec.
  final String text;
  final IssueHostClient client;

  /// The branch of the links (`Arquivo:`): the spec's branch, or the
  /// default branch after the merge (R13).
  final String ref;

  /// The screens of the issue, in order (R10), as repository paths.
  final List<String> screens;

  /// The remote commit that has [screens] (their URLs are pinned to it).
  final String? sha;

  /// PNGs rendered from HTML screens (`…/telas/<name>.png`) on the remote.
  final Set<String> renderedScreens;

  /// Whether the spec file is on the remote: false keeps `Arquivo:` as
  /// plain text, since the link would 404 (R7).
  final bool fileOnRemote;
}

abstract class IssueBodyComposer {
  const IssueBodyComposer();

  /// The whole body, without the marker (R7, R10).
  String body(IssueBodyContext c);

  /// The `## Telas` section of [c] (R10).
  String screensSection(IssueBodyContext c);

  /// [body] with its `## Telas` section replaced by [section], never
  /// duplicated; appended when missing (R10, R12).
  String replaceScreens(String body, String section);

  /// [body] with the links to the repository pointing at [defaultBranch]
  /// (`Arquivo:`) and the screen URLs at [mergeSha] (R13). [fromRef]: the
  /// branch of the links until now (it may have slashes).
  String switchLinks(
    String body, {
    required IssueHostClient client,
    required String defaultBranch,
    required String mergeSha,
    String? fromRef,
  });
}

/// [body] with the marker of [specId] carrying its hash (R11, R17): the
/// hash of T3 (`withIssueMarker`), the same one written at creation.
String markIssueBody(String body, String specId) =>
    withIssueMarker(SpecIssueMarker.strip(body).trim(), specId);

/// The body was edited on the host after the app last wrote it: no marker
/// with a hash, or a hash that does not match (R11, P8).
bool issueBodyEditedByHand(String body) => !issueBodyIsAppOwned(body);

/// Where the PNG of the HTML screen [html] goes (R10): `telas/<name>.png`
/// in the folder of the HTML.
String renderedScreenPath(String html) => p.posix.join(
  p.posix.dirname(html),
  'telas',
  '${p.basenameWithoutExtension(html)}.png',
);

/// The default until T3 merges: today's body plus a simple `## Telas`.
class DefaultIssueBodyComposer extends IssueBodyComposer {
  const DefaultIssueBodyComposer();

  static const _images = {'.png', '.jpg', '.jpeg', '.webp'};

  @override
  String body(IssueBodyContext c) {
    // R7: T3's body, with the links on [IssueBodyContext.ref].
    return SpecIssueMarker.strip(
      issueBodyFromSpec(
        c.text,
        path: c.spec.path,
        client: c.client,
        ref: c.ref,
        screens: c.screens.isEmpty ? null : screensSection(c),
        linkFile: c.fileOnRemote,
      ),
    );
  }

  @override
  String screensSection(IssueBodyContext c) {
    final sha = c.sha ?? c.ref;
    final items = <String>[
      for (final path in c.screens)
        if (_images.contains(p.extension(path).toLowerCase()))
          '**${issueScreenTitle(path)}**\n\n'
              '![${issueScreenTitle(path)}](${c.client.rawUrl(sha, path)})'
        else if (_renderedOf(c, path) case final png?)
          // R10: the PNG T3 rendered from the HTML, with the source.
          '**${issueScreenTitle(path)}** · '
              '[ver o HTML](${c.client.blobUrl(sha, path)})\n\n'
              '![${issueScreenTitle(path)}](${c.client.rawUrl(sha, png)})'
        else
          '**${issueScreenTitle(path)}** · '
              '[ver o HTML](${c.client.blobUrl(sha, path)})',
    ];
    return ['## Telas', ...items].join('\n\n');
  }

  /// `telas/<name>.png` next to an HTML screen, when it is among the
  /// screens of [c] (rendered and pushed by T3).
  static String? _renderedOf(IssueBodyContext c, String html) {
    final png = renderedScreenPath(html);
    return c.renderedScreens.contains(png) ? png : null;
  }

  @override
  String replaceScreens(String body, String section) =>
      replaceTelasSection(body, section);

  @override
  String switchLinks(
    String body, {
    required IssueHostClient client,
    required String defaultBranch,
    required String mergeSha,
    String? fromRef,
  }) {
    final base = '${client.webBase}/${client.repo}';
    // `…/blob/<ref>/path` (Arquivo) → the default branch; raw images
    // (`?raw=true`, `/-/raw/`) → the merge commit.
    final url = RegExp('${RegExp.escape(base)}(/-)?/(blob|raw)/([^\\s)]+)');
    return body.replaceAllMapped(url, (m) {
      final dash = m.group(1) ?? '';
      final kind = m.group(2)!;
      final rest = m.group(3)!;
      final image = kind == 'raw' || rest.endsWith('?raw=true');
      final String path;
      if (!image && fromRef != null && rest.startsWith('$fromRef/')) {
        path = rest.substring(fromRef.length + 1);
      } else {
        final slash = rest.indexOf('/');
        if (slash < 0) return m.group(0)!;
        path = rest.substring(slash + 1);
      }
      final ref = image ? mergeSha : defaultBranch;
      return '$base$dash/$kind/$ref/$path';
    });
  }
}

final issueBodyComposerProvider = Provider<IssueBodyComposer>(
  (ref) => const DefaultIssueBodyComposer(),
);
