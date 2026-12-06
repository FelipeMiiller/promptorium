import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/git/issue_host.dart';
import '../../data/db/app_database.dart';
import 'issue_create.dart';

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

/// Hash of [body] without the marker, as the marker keeps it (R11).
String issueBodyHash(String body) => sha1
    .convert(utf8.encode(SpecIssueMarker.strip(body).trim()))
    .toString()
    .substring(0, 12);

/// [body] with the marker of [specId] carrying its hash (R11, R17).
String markIssueBody(String body, String specId) {
  final clean = SpecIssueMarker.strip(body).trim();
  return '$clean\n\n${SpecIssueMarker(specId, sha: issueBodyHash(clean)).render()}';
}

/// The body was edited on the host after the app last wrote it: no marker
/// with a hash, or a hash that does not match (R11, P8).
bool issueBodyEditedByHand(String body) {
  final m = SpecIssueMarker.parse(body);
  return m?.sha == null || m!.sha != issueBodyHash(body);
}

final _telasHeading = RegExp(r'^##\s+Telas\s*$', multiLine: true);
final _nextHeading = RegExp(r'^##\s+\S', multiLine: true);
final _markerLine = RegExp(r'^<!--\s*promptorium:spec\b', multiLine: true);

/// The default until T3 merges: today's body plus a simple `## Telas`.
class DefaultIssueBodyComposer extends IssueBodyComposer {
  const DefaultIssueBodyComposer();

  static const _images = {'.png', '.jpg', '.jpeg', '.webp'};

  @override
  String body(IssueBodyContext c) {
    final base = issueBodyFromSpec(c.text, path: c.spec.path);
    final screens = c.screens.isEmpty ? null : screensSection(c);
    return [base, ?screens].join('\n\n');
  }

  @override
  String screensSection(IssueBodyContext c) {
    final sha = c.sha ?? c.ref;
    final items = <String>[
      for (final path in c.screens)
        if (_images.contains(p.extension(path).toLowerCase()))
          '**${p.basenameWithoutExtension(path)}**\n\n'
              '![${p.basename(path)}](${c.client.rawUrl(sha, path)})'
        else
          '**${p.basenameWithoutExtension(path)}** · '
              '[ver o HTML](${c.client.blobUrl(sha, path)})',
    ];
    return ['## Telas', ...items].join('\n\n');
  }

  @override
  String replaceScreens(String body, String section) {
    final m = _telasHeading.firstMatch(body);
    if (m == null) {
      // Before the marker, which stays the last line.
      final marker = _markerLine.firstMatch(body);
      if (marker == null) return '${body.trimRight()}\n\n$section';
      return '${body.substring(0, marker.start).trimRight()}\n\n$section\n\n'
          '${body.substring(marker.start)}';
    }
    final rest = body.substring(m.end);
    final next = _nextHeading.firstMatch(rest);
    final marker = _markerLine.firstMatch(rest);
    final ends = [?next?.start, ?marker?.start]..sort();
    final end = ends.isEmpty ? rest.length : ends.first;
    final tail = rest.substring(end);
    return '${body.substring(0, m.start)}$section'
        '${tail.isEmpty ? '\n' : '\n\n$tail'}';
  }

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
