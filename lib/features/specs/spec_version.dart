import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../project/project_config.dart';
import 'spec_file.dart';

/// SPEC-116 (T6) · the "Versão" of the Nova spec: it becomes the `versao:`
/// of the frontmatter and the milestone of the issue (R8).

/// The frontmatter key of the version.
const specVersionKey = 'versao';

final _semver = RegExp(r'^v?(\d+)\.(\d+)(?:\.(\d+))?');

/// `0.31.0` for `0.30.0` (or `0.30.2+24`, `v0.30`); null when [version] is
/// not a version.
String? nextMinorVersion(String? version) {
  final m = _semver.firstMatch(version?.trim() ?? '');
  if (m == null) return null;
  return '${m.group(1)}.${int.parse(m.group(2)!) + 1}.0';
}

/// [a] compared to [b] by major, minor and patch (non-versions first).
int compareVersions(String a, String b) {
  List<int> parts(String v) {
    final m = _semver.firstMatch(v.trim());
    if (m == null) return const [-1, -1, -1];
    return [for (var i = 1; i <= 3; i++) int.tryParse(m.group(i) ?? '0') ?? 0];
  }

  final x = parts(a);
  final y = parts(b);
  for (var i = 0; i < 3; i++) {
    if (x[i] != y[i]) return x[i].compareTo(y[i]);
  }
  return 0;
}

/// The version of the project at [root]: the `version:` of its
/// `pubspec.yaml`, else the highest `versao:` among the specs of
/// [specsDir]; null when there is neither.
String? currentProjectVersion(String root, String specsDir) {
  final pubspec = File(p.join(root, 'pubspec.yaml'));
  if (pubspec.existsSync()) {
    try {
      final m = RegExp(
        r'^version:\s*["\x27]?([^\s"\x27#]+)',
        multiLine: true,
      ).firstMatch(pubspec.readAsStringSync());
      if (m != null && _semver.hasMatch(m.group(1)!)) return m.group(1);
    } on FileSystemException {
      // Unreadable: the specs say.
    }
  }
  final dir = Directory(p.join(root, specsDir));
  if (!dir.existsSync()) return null;
  String? best;
  try {
    for (final f in dir.listSync()) {
      if (f is! File || !f.path.endsWith('.md')) continue;
      final v = SpecDocument.parse(f.readAsStringSync())
          .frontmatter[specVersionKey];
      final s = v == null ? '' : '$v'.trim();
      if (!_semver.hasMatch(s)) continue;
      if (best == null || compareVersions(s, best) > 0) best = s;
    }
  } on FileSystemException {
    return best;
  }
  return best;
}

/// The "Versão" the Nova spec starts with: the next minor of
/// [currentProjectVersion] (0.30.0 → 0.31.0); null when unknown.
String? suggestedSpecVersion(String root, String specsDir) =>
    nextMinorVersion(currentProjectVersion(root, specsDir));

/// [text] with `versao: <version>` in the frontmatter; unchanged when
/// [version] is empty (no `versao:`, no milestone).
String withSpecVersion(String text, String? version) {
  final v = version?.trim() ?? '';
  if (v.isEmpty) return text;
  return SpecDocument.parse(text).withMeta(fields: {specVersionKey: v});
}

/// [suggestedSpecVersion] of the workspace at [root].
final suggestedSpecVersionProvider = FutureProvider.autoDispose
    .family<String?, String>(
      (ref, root) async =>
          suggestedSpecVersion(root, ProjectConfig.loadSync(root).specsDir),
    );
