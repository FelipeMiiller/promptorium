import 'dart:io';

import 'package:flutter/foundation.dart' show immutable;
import 'package:path/path.dart' as p;

import '../../core/git/git_service.dart';
import '../../core/git/issue_host.dart';
import '../project/project_config.dart';
import '../specs/prototype/prototype_files.dart';
import '../specs/prototype/prototype_thumbnails.dart';
import '../specs/spec_file.dart';

/// SPEC-116 R10 · The `## Telas` section of the issue, from whatever reached
/// `docs/mockups/spec-NNN/` (a PNG, the Protótipo's HTML or an HTML of any
/// tool or agent). HTMLs become PNGs in `telas/`; every URL is pinned to the
/// SHA of a commit on the remote.

/// Notice when HTML screens stay links (same idea as SPEC-022 R5).
const issueScreensBrowserHint =
    'Instale o Chrome ou o Chromium para as telas virarem imagem.';

/// Subject of the commit with the rendered PNGs (R10).
String issueScreensCommitMessage(String specId) =>
    'docs(spec): $specId telas para a issue';

const _imageExt = {'.png', '.jpg', '.jpeg', '.webp', '.gif'};
const _screenExt = {'.png', '.jpg', '.jpeg', '.webp', '.html'};

/// One screen to put in the issue.
@immutable
class IssueScreen {
  const IssueScreen({required this.title, required this.path});

  /// Bold line above the image (`1 · Nova spec`, `R1 · Lista de prompts · B`).
  final String title;

  /// Relative to the repository root, or an `http(s)` URL the spec already
  /// cites (kept as is).
  final String path;

  bool get isExternal =>
      path.startsWith('http://') || path.startsWith('https://');
  bool get isHtml => !isExternal && p.extension(path).toLowerCase() == '.html';
  bool get isImage =>
      isExternal || _imageExt.contains(p.extension(path).toLowerCase());

  /// Where the PNG of an HTML screen goes: `<mockups>/telas/<name>.png`.
  String renderedPath(String specId) =>
      '${mockupDir(specId)}/telas/${p.basenameWithoutExtension(path)}.png';

  @override
  bool operator ==(Object other) =>
      other is IssueScreen && other.title == title && other.path == path;

  @override
  int get hashCode => Object.hash(title, path);

  @override
  String toString() => '$title → $path';
}

/// Which screens the issue gets (R10 · Quais).
@immutable
class IssueScreenSelection {
  const IssueScreenSelection({
    this.screens = const [],
    this.missing = const [],
    this.fromSection = false,
  });

  final List<IssueScreen> screens;

  /// Paths the `## Telas` section cites that do not exist.
  final List<String> missing;

  /// The spec has a `## Telas` section with screens.
  final bool fromSection;

  bool get isEmpty => screens.isEmpty;
}

/// The screens of the spec at [specPath] (relative to [repoRoot]): the
/// images and links of its `## Telas` section, in order (a cited folder adds
/// its first-level files); without one, the first level of
/// `docs/mockups/spec-NNN/` by name. Subfolders only count when cited.
IssueScreenSelection selectIssueScreens({
  required String repoRoot,
  required String specPath,
  required String specText,
}) {
  final doc = SpecDocument.parse(specText);
  final id = doc.id ?? RegExp(r'SPEC-\d+').firstMatch(specPath)?.group(0) ?? '';
  final section = doc.section('Telas', exact: true);
  if (section != null) {
    final sel = _fromSection(repoRoot, specPath, section);
    if (sel.screens.isNotEmpty || sel.missing.isNotEmpty) return sel;
  }
  if (id.isEmpty) return const IssueScreenSelection();
  return IssueScreenSelection(screens: _folderScreens(repoRoot, mockupDir(id)));
}

final _link = RegExp(
  r'(!?)\[([^\]]*)\]\(\s*<?([^)\s>]+)>?(?:\s+"[^"]*")?\s*\)',
);
final _boldLine = RegExp(r'^\s*\*\*(.+?)\*\*');

IssueScreenSelection _fromSection(
  String repoRoot,
  String specPath,
  String section,
) {
  final screens = <IssueScreen>[];
  final missing = <String>[];
  final seen = <String>{};
  String? pending;
  final text = section.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
  for (final line in text.split('\n')) {
    final links = _link.allMatches(line).toList();
    if (links.isEmpty) {
      final b = _boldLine.firstMatch(line);
      if (b != null) pending = b.group(1)!.trim();
      continue;
    }
    for (final m in links) {
      final image = m.group(1) == '!';
      final label = m.group(2)!.trim();
      final target = m.group(3)!;
      final external =
          target.startsWith('http://') || target.startsWith('https://');
      if (external) {
        // An already pinned image counts; a link to a page (the canvas) not.
        if (image && seen.add(target)) {
          screens.add(IssueScreen(title: pending ?? label, path: target));
          pending = null;
        }
        continue;
      }
      final rel = _resolve(specPath, target);
      if (rel == null) continue;
      final abs = p.join(repoRoot, rel);
      if (Directory(abs).existsSync()) {
        for (final s in _folderScreens(repoRoot, rel)) {
          if (seen.add(s.path)) screens.add(s);
        }
        pending = null;
        continue;
      }
      if (!_screenExt.contains(p.extension(rel).toLowerCase())) continue;
      if (!File(abs).existsSync()) {
        missing.add(rel);
        pending = null;
        continue;
      }
      if (seen.add(rel)) {
        screens.add(
          IssueScreen(
            title: pending ?? (label.isEmpty ? issueScreenTitle(rel) : label),
            path: rel,
          ),
        );
      }
      pending = null;
    }
  }
  return IssueScreenSelection(
    screens: screens,
    missing: missing,
    fromSection: screens.isNotEmpty,
  );
}

/// [target] (relative to the spec file, or `/`-rooted) as a path relative
/// to the repository root; null when it leaves the repository.
String? _resolve(String specPath, String target) {
  var t = Uri.decodeFull(target.split('#').first.split('?').first);
  if (t.isEmpty) return null;
  final joined = t.startsWith('/')
      ? t.substring(1)
      : p.posix.join(p.posix.dirname(specPath), t);
  final norm = p.posix.normalize(joined);
  if (norm.startsWith('..') || norm == '.') return null;
  return norm;
}

List<IssueScreen> _folderScreens(String repoRoot, String rel) {
  final dir = Directory(p.join(repoRoot, rel));
  if (!dir.existsSync()) return const [];
  final files = [
    for (final e in dir.listSync())
      if (e is File && _screenExt.contains(p.extension(e.path).toLowerCase()))
        p.basename(e.path),
  ]..sort();
  return [
    for (final f in files)
      IssueScreen(title: issueScreenTitle(f), path: '$rel/$f'),
  ];
}

/// `R1 · Lista de prompts · B` for a Protótipo screen; `1 · Nova spec` for
/// `1-nova-spec.png`; `Erro no visor` for `erro-no-visor.html` (also the
/// titles of the screens the sync adds later, R12).
String issueScreenTitle(String path) {
  final name = p.basename(path);
  final proto = parseMockupName(name);
  if (proto != null) return proto.label;
  final base = p
      .basenameWithoutExtension(name)
      .replaceAll(RegExp(r'\.dc$'), '');
  final m = RegExp(r'^(\d+)[-_ .]+(.+)$').firstMatch(base);
  String human(String s) {
    final w = s.replaceAll(RegExp(r'[-_]+'), ' ').trim();
    return w.isEmpty ? s : w[0].toUpperCase() + w.substring(1);
  }

  return m == null ? human(base) : '${m.group(1)} · ${human(m.group(2)!)}';
}

final _assetRef = RegExp(
  r'''(?:\bhref|\bsrc)\s*=\s*["']([^"'#?]+)|url\(\s*["']?([^"')#?]+)''',
  caseSensitive: false,
);

/// The local files the HTML screen at [htmlPath] (relative to [repoRoot])
/// loads by a relative `href`, `src` or `url(...)`: its CSS, scripts and
/// images, as repository paths. Links out of the repository, absolute URLs
/// and missing files are left out.
List<String> htmlScreenAssets(String repoRoot, String htmlPath) {
  final file = File(p.join(repoRoot, htmlPath));
  if (!file.existsSync()) return const [];
  final String html;
  try {
    html = file.readAsStringSync();
  } on FileSystemException {
    return const [];
  }
  final out = <String>[];
  for (final m in _assetRef.allMatches(html)) {
    final ref = (m.group(1) ?? m.group(2))!.trim();
    if (ref.isEmpty ||
        ref.startsWith('/') ||
        RegExp(r'^[a-z][a-z0-9+.-]*:', caseSensitive: false).hasMatch(ref)) {
      continue;
    }
    final rel = p.posix.normalize(
      p.posix.join(p.posix.dirname(htmlPath), Uri.decodeFull(ref)),
    );
    if (rel.startsWith('..') || rel == htmlPath) continue;
    if (!File(p.join(repoRoot, rel)).existsSync()) continue;
    if (!out.contains(rel)) out.add(rel);
  }
  return out;
}

/// The git side of the screens: commit and push on the spec branch, or read
/// what the remote already has (R10 · Commit).
abstract class IssueScreensGit {
  /// Commits [paths] ("docs(spec): SPEC-NNN telas para a issue") when they
  /// changed, pushes the branch and returns the pushed SHA.
  Future<String> commitAndPush(List<String> paths, String message);

  /// SHA of the spec branch on the remote; null when it is not there.
  Future<String?> remoteSha();

  /// Whether [path] exists in the commit [sha].
  Future<bool> existsAt(String sha, String path);
}

/// [IssueScreensGit] over the checkout of the spec branch.
class GitIssueScreensGit implements IssueScreensGit {
  GitIssueScreensGit(
    this.git, {
    required this.branch,
    this.remote = 'origin',
    this.trailer,
  });

  final GitService git;
  final String branch;
  final String remote;

  /// `Promptorium-Agente: app · SPEC-NNN R10` (SPEC-048).
  final String? trailer;

  @override
  Future<String> commitAndPush(List<String> paths, String message) async {
    final current = await git.currentBranch();
    if (current != branch) {
      throw GitException(
        'A branch da spec ($branch) não está aberta em ${git.repoRoot}',
      );
    }
    if (paths.isNotEmpty) {
      await git.git(['add', '--', ...paths]);
      final staged = await git.git([
        'diff',
        '--cached',
        '--name-only',
        '--',
        ...paths,
      ]);
      if (staged.trim().isNotEmpty) {
        await git.git([
          'commit',
          '-q',
          '-m',
          message,
          if (trailer != null) ...['--trailer', trailer!],
          '--',
          ...paths,
        ]);
      }
    }
    await git.git(['push', '-q', '-u', remote, branch]);
    return (await git.headSha())!;
  }

  @override
  Future<String?> remoteSha() async {
    try {
      await git.git(['fetch', '-q', remote, branch]);
    } on GitException {
      // Offline: the last known remote ref still says what was pushed.
    }
    final sha = await git.resolveRef('refs/remotes/$remote/$branch');
    return sha;
  }

  @override
  Future<bool> existsAt(String sha, String path) async {
    try {
      await git.git(['cat-file', '-e', '$sha:$path']);
      return true;
    } on GitException {
      return false;
    }
  }
}

/// What [IssueScreens.build] made.
@immutable
class IssueScreensResult {
  const IssueScreensResult({
    this.section,
    this.sha,
    this.shown = 0,
    this.leftOut = 0,
    this.browserMissing = false,
    this.rendered = const [],
    this.warnings = const [],
  });

  /// `## Telas` with the pinned images; null when there is no screen.
  final String? section;

  /// The commit the URLs are pinned to.
  final String? sha;

  /// Screens in [section].
  final int shown;

  /// Screens not in the issue (not on the remote, missing, failed render).
  final int leftOut;

  /// No headless browser: the HTMLs are links.
  final bool browserMissing;

  /// PNGs written to `telas/` (relative to the repository root).
  final List<String> rendered;

  /// Notices for the app (not part of the body).
  final List<String> warnings;
}

/// Builds the `## Telas` section of a spec (R10).
class IssueScreens {
  IssueScreens({required this.thumbnails, required this.git});

  /// The SPEC-022 headless Chrome.
  final PrototypeThumbnails thumbnails;
  final IssueScreensGit git;

  Future<IssueScreensResult> build({
    required String repoRoot,
    required String specPath,
    required String specText,
    required IssueHostClient client,
    IssuesConfig config = const IssuesConfig(),
  }) async {
    if (!config.screens) return const IssueScreensResult();
    final doc = SpecDocument.parse(specText);
    final id =
        doc.id ?? RegExp(r'SPEC-\d+').firstMatch(specPath)?.group(0) ?? '';
    final sel = selectIssueScreens(
      repoRoot: repoRoot,
      specPath: specPath,
      specText: specText,
    );
    if (sel.isEmpty && sel.missing.isEmpty) return const IssueScreensResult();
    final warnings = <String>[];
    var leftOut = sel.missing.length;
    var browserMissing = false;
    final rendered = <String>[];
    // HTML path → its PNG (when rendered or already on the remote).
    final pngOf = <String, String>{};
    String? sha;

    if (config.commitScreens) {
      for (final s in sel.screens.where((s) => s.isHtml)) {
        final png = s.renderedPath(id);
        final ok = await thumbnails.renderTo(
          p.join(repoRoot, s.path),
          p.join(repoRoot, png),
        );
        if (ok == null) {
          browserMissing = true;
          break;
        }
        if (ok) {
          pngOf[s.path] = png;
          rendered.add(png);
        }
      }
      final paths = {
        for (final s in sel.screens)
          if (!s.isExternal) s.path,
        // The CSS and images an HTML loads go with it: "ver o HTML" on the
        // host shows the same screen the PNG does.
        for (final s in sel.screens)
          if (s.isHtml) ...htmlScreenAssets(repoRoot, s.path),
        ...rendered,
      }.toList();
      try {
        sha = await git.commitAndPush(paths, issueScreensCommitMessage(id));
      } on Exception catch (e) {
        warnings.add('As telas não foram enviadas ao remote: ${_msg(e)}');
      }
    }

    final onRemote = <String>{};
    if (sha == null) {
      // Not committing (or the push failed): only what the remote has.
      sha = await git.remoteSha();
      for (final s in sel.screens.where((s) => !s.isExternal)) {
        if (sha == null) break;
        if (await git.existsAt(sha, s.path)) onRemote.add(s.path);
        if (s.isHtml) {
          final png = s.renderedPath(id);
          if (await git.existsAt(sha, png)) {
            pngOf[s.path] = png;
            onRemote.add(png);
          } else {
            pngOf.remove(s.path);
          }
        }
      }
    } else {
      onRemote.addAll([for (final s in sel.screens) s.path, ...rendered]);
    }

    final blocks = <String>[];
    var n = 0;
    for (final s in sel.screens) {
      if (s.isExternal) {
        blocks.add('**${s.title}**\n\n![${s.title}](${s.path})');
        n++;
        continue;
      }
      if (s.isHtml) {
        final png = pngOf[s.path];
        final htmlOk = onRemote.contains(s.path);
        final htmlLink = htmlOk
            ? ' · [ver o HTML](${client.blobUrl(sha!, s.path)})'
            : '';
        if (png != null && onRemote.contains(png)) {
          blocks.add(
            '**${s.title}**$htmlLink\n\n'
            '![${s.title}](${client.rawUrl(sha!, png)})',
          );
          n++;
        } else if (browserMissing && htmlOk) {
          blocks.add('**${s.title}**$htmlLink');
          n++;
        } else {
          leftOut++;
        }
        continue;
      }
      if (onRemote.contains(s.path)) {
        blocks.add(
          '**${s.title}**\n\n![${s.title}](${client.rawUrl(sha!, s.path)})',
        );
        n++;
      } else {
        leftOut++;
      }
    }
    if (browserMissing) warnings.add(issueScreensBrowserHint);
    if (leftOut > 0) {
      warnings.add(
        leftOut == 1
            ? '1 tela ficou de fora da issue: ainda não está no remote.'
            : '$leftOut telas ficaram de fora da issue: ainda não estão no '
                  'remote.',
      );
    }
    return IssueScreensResult(
      section: blocks.isEmpty ? null : '## Telas\n\n${blocks.join('\n\n')}',
      sha: sha,
      shown: n,
      leftOut: leftOut,
      browserMissing: browserMissing,
      rendered: rendered,
      warnings: warnings,
    );
  }

  static String _msg(Object e) => e is GitException ? e.message : '$e';
}

/// [body] with its `## Telas` section replaced by [section] (R10, R12): the
/// old one (up to the next `## ` heading or the marker) goes away, never
/// duplicated. Without one, [section] goes before the marker (or at the
/// end). A null or empty [section] removes it. The marker is kept as is.
String replaceTelasSection(String body, String? section) {
  final lines = body.replaceAll('\r\n', '\n').split('\n');
  final marker = RegExp(r'^\s*<!--\s*promptorium:spec\s');
  final heading = RegExp(r'^##\s+Telas\s*#*\s*$');
  final start = lines.indexWhere((l) => heading.hasMatch(l.trimRight()));
  final next = section?.trim();
  List<String> out;
  if (start >= 0) {
    var end = start + 1;
    while (end < lines.length &&
        !RegExp(r'^##\s').hasMatch(lines[end]) &&
        !marker.hasMatch(lines[end])) {
      end++;
    }
    final before = _trimBlank(lines.sublist(0, start));
    final after = _trimBlank(lines.sublist(end));
    out = [
      ...before,
      if (next != null && next.isNotEmpty) ...[if (before.isNotEmpty) '', next],
      if (after.isNotEmpty) ...['', ...after],
    ];
  } else {
    if (next == null || next.isEmpty) return body;
    final m = lines.indexWhere(marker.hasMatch);
    final before = _trimBlank(m < 0 ? lines : lines.sublist(0, m));
    final after = m < 0 ? const <String>[] : lines.sublist(m);
    out = [
      ...before,
      if (before.isNotEmpty) '',
      next,
      if (after.isNotEmpty) ...['', ...after],
    ];
  }
  return out.join('\n');
}

List<String> _trimBlank(List<String> l) {
  var a = 0;
  var b = l.length;
  while (a < b && l[a].trim().isEmpty) {
    a++;
  }
  while (b > a && l[b - 1].trim().isEmpty) {
    b--;
  }
  return l.sublist(a, b);
}

/// [body] with the links of the spec moved after the merge (R13): the
/// `Arquivo:` link of [specPath] points to [defaultBranch], and the screen
/// URLs (raw images and "ver o HTML" under `docs/mockups/spec-NNN/`) to
/// [mergeSha]. Links of other files are untouched; the marker too (the
/// caller refreshes it with `withIssueMarker` only for a body the app owns).
String retargetIssueLinks(
  String body, {
  required IssueHostClient client,
  required String specId,
  required String specPath,
  required String defaultBranch,
  required String mergeSha,
}) {
  final mocks = '${mockupDir(specId)}/';
  var out = body;
  for (final (url, raw) in [
    (client.blobUrl(_refMark, _pathMark), false),
    (client.rawUrl(_refMark, _pathMark), true),
  ]) {
    final r = url.indexOf(_refMark);
    final q = url.indexOf(_pathMark);
    if (r < 0 || q < r) continue;
    final prefix = url.substring(0, r);
    final middle = url.substring(r + _refMark.length, q);
    final suffix = url.substring(q + _pathMark.length);
    final re = RegExp(
      '${RegExp.escape(prefix)}([^\\s)<>"]+?)${RegExp.escape(middle)}'
      '(${RegExp.escape(specPath)}|${RegExp.escape(mocks)}[^\\s)<>"?#]+)'
      '${RegExp.escape(suffix)}(?=[\\s)<>"]|\$)',
    );
    out = out.replaceAllMapped(re, (m) {
      final path = m.group(2)!;
      final isSpec = path == specPath;
      if (raw && isSpec) return m.group(0)!;
      final ref = isSpec ? defaultBranch : mergeSha;
      return raw ? client.rawUrl(ref, path) : client.blobUrl(ref, path);
    });
  }
  return out;
}

const _refMark = 'PROMPTORIUMREFMARK';
const _pathMark = 'PROMPTORIUMPATHMARK';
