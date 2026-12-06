import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show immutable;

import '../../core/git/issue_host.dart';
import '../project/project_config.dart';
import '../specs/spec_file.dart';

/// SPEC-116 R7–R9 · The issue of a spec in the format the project writes by
/// hand: summary, `Arquivo:`, `Canvas:`, requirements by group, decisions,
/// open questions, tasks and `## Telas`. Everything comes from the spec file,
/// without AI; an empty section of the spec does not appear in the issue.

/// What "Criar issue" sends to the host (R7–R9).
@immutable
class IssueDraft {
  const IssueDraft({
    required this.specId,
    required this.title,
    required this.body,
    this.labels = const [],
    this.milestone,
  });

  final String specId;

  /// `SPEC-116 · Issue ao criar a spec, no GitHub ou no GitLab`.
  final String title;

  /// Ends with the hidden [SpecIssueMarker] (R11, R17).
  final String body;
  final List<String> labels;

  /// The spec's `versao:` with `milestone-da-versao` on (R8).
  final String? milestone;
}

/// Title, body, labels and milestone of the issue of [specText] (R7–R9).
///
/// [specPath] is the spec file relative to the repository root. [ref] is
/// where `Arquivo:` points: the spec branch while the spec has not reached
/// the default branch, then the default branch (R13). [screens] is the
/// `## Telas` section (see `IssueScreens.build`), or null for none.
/// [linkFile] false: the spec file is not on the remote yet, so `Arquivo:`
/// carries the path as plain text (the sync links it later, R7).
IssueDraft buildIssueDraft({
  required String specText,
  required String specPath,
  required IssueHostClient client,
  required String ref,
  String? screens,
  IssuesConfig config = const IssuesConfig(),
  bool linkFile = true,
}) {
  final doc = SpecDocument.parse(specText);
  final id = doc.id ?? _idFromPath(specPath) ?? 'SPEC';
  final title = doc.title?.trim();
  final version = '${doc.frontmatter['versao'] ?? ''}'.trim();
  final tipo = doc.frontmatter['tipo'];
  return IssueDraft(
    specId: id,
    title: title == null || title.isEmpty ? id : '$id · $title',
    body: issueBodyFromSpec(
      specText,
      path: specPath,
      client: client,
      ref: ref,
      screens: config.screens ? screens : null,
      linkFile: linkFile,
    ),
    labels: [
      for (final l in config.labelsFor(tipo == null ? null : '$tipo'))
        if (l.trim().isNotEmpty) l.trim(),
    ],
    milestone: config.milestoneFromVersion && version.isNotEmpty
        ? version
        : null,
  );
}

/// Creates the milestone and the labels of [draft] that the repository
/// lacks (R8, R9, P7).
Future<void> ensureDraftMetadata(
  IssueHostClient client,
  IssueDraft draft,
) async {
  if (draft.milestone != null) await client.ensureMilestone(draft.milestone!);
  if (draft.labels.isNotEmpty) await client.ensureLabels(draft.labels);
}

/// [ensureDraftMetadata], then creates the issue; returns its number. Writing
/// `issue: N` in the spec is up to the caller (R6).
Future<int> createIssueFromDraft(
  IssueHostClient client,
  IssueDraft draft,
) async {
  await ensureDraftMetadata(client, draft);
  return client.create(
    title: draft.title,
    body: draft.body,
    labels: draft.labels,
    milestone: draft.milestone,
  );
}

/// The body of the issue of [text] (the spec at [path], relative to the
/// repository root), in the order of R7, ending with the marker.
///
/// Without [client] (the old "Criar issue" dialog of SPEC-074) `Arquivo:`
/// carries only the path. [ref] defaults to the spec branch name the caller
/// knows; without it, `HEAD`. [linkFile] false keeps the plain path even
/// with a [client]: the file is not on the remote yet (R7).
String issueBodyFromSpec(
  String text, {
  required String path,
  IssueHostClient? client,
  String? ref,
  String? screens,
  bool linkFile = true,
}) {
  final doc = SpecDocument.parse(text);
  final id = doc.id ?? _idFromPath(path) ?? 'SPEC';
  final summary = _firstParagraph(doc.objective);
  final canvas = specCanvasUrl(doc);
  final links = [
    client == null || !linkFile
        ? issueFilePlainLine(path)
        : issueFileLinkLine(path, client: client, ref: ref ?? 'HEAD'),
    if (canvas != null) 'Canvas: [Claude Design · $id]($canvas)',
  ].join('  \n');

  final groups = requirementGroups(doc);
  final decisions = _decisions(doc);
  final open = [...decisions.open, ..._openQuestions(doc)];
  final tasks = _tasks(doc);
  final telas = screens?.trim();

  final body = [
    ?summary,
    links,
    if (groups.isNotEmpty)
      '## Requisitos\n\n${[for (final g in groups) '- ${g.line}'].join('\n')}',
    if (decisions.decided.isNotEmpty)
      '## Decisões\n\n${decisions.decided.map((d) => '- $d').join('\n')}',
    if (open.isNotEmpty)
      '## Perguntas em aberto\n\n${open.map((d) => '- $d').join('\n')}',
    if (tasks.isNotEmpty)
      '## Tarefas\n\n${tasks.map((t) => '- $t').join('\n')}',
    if (telas != null && telas.isNotEmpty) telas,
  ].join('\n\n');
  return withIssueMarker(body, id);
}

/// `Arquivo: `path`` while the spec file is not on the remote (R7).
String issueFilePlainLine(String path) => 'Arquivo: `$path`';

/// `Arquivo:` with the link to the spec file at [ref] (R7, R13).
String issueFileLinkLine(
  String path, {
  required IssueHostClient client,
  required String ref,
}) => 'Arquivo: [`$path`](${client.blobUrl(ref, path)})';

/// [body] with the plain `Arquivo:` line of [path] turned into the link at
/// [ref], once the file reached the remote (R7). A body without that exact
/// line (already a link, or edited) comes back as it was.
String linkIssueSpecFile(
  String body, {
  required String path,
  required IssueHostClient client,
  required String ref,
}) {
  final plain = RegExp(
    '^${RegExp.escape(issueFilePlainLine(path))}(?=[ \t]*\r?\$)',
    multiLine: true,
  );
  return body.replaceFirst(
    plain,
    issueFileLinkLine(path, client: client, ref: ref),
  );
}

/// [body] (with or without a marker) ending with a fresh marker whose hash is
/// that of the body without it (R11). Only for a body the app owns: a body
/// edited by hand keeps its old marker, so the edit stays detectable.
String withIssueMarker(String body, String specId) {
  final clean = SpecIssueMarker.strip(body);
  return '$clean\n\n'
      '${SpecIssueMarker(specId, sha: issueBodyHash(clean)).render()}';
}

/// Hash of [body] without the marker, tolerant to CRLF and trailing spaces
/// at the end of the body (hosts normalise them). A body whose marker
/// `sha=` differs from this was edited by hand (R11).
String issueBodyHash(String body) {
  final norm = SpecIssueMarker.strip(body.replaceAll('\r\n', '\n')).trimRight();
  return sha1.convert(utf8.encode(norm)).toString().substring(0, 16);
}

/// Whether [body] (as read from the host) is still the one the app wrote:
/// it has the marker and the hash matches. False without a marker.
bool issueBodyIsAppOwned(String body) {
  final m = SpecIssueMarker.parse(body);
  return m?.sha != null && m!.sha == issueBodyHash(body);
}

String? _idFromPath(String path) =>
    RegExp(r'SPEC-\d+').firstMatch(path)?.group(0);

final _comments = RegExp(r'<!--[\s\S]*?-->');

/// First paragraph of [text] that is not a heading, a quote or a list.
String? _firstParagraph(String? text) {
  if (text == null) return null;
  for (final p in text.replaceAll(_comments, '').split(RegExp(r'\n\s*\n'))) {
    final t = p.trim();
    if (t.isEmpty || t.startsWith('#') || t.startsWith('>')) continue;
    return t.split('\n').map((l) => l.trim()).join(' ');
  }
  return null;
}

/// The Claude Design canvas the spec cites: the "Mock" link of `## Design`
/// (any claude.ai artifact link of the section when no line says Mock).
String? specCanvasUrl(SpecDocument doc) {
  final design = doc.section('Design');
  if (design == null) return null;
  final link = RegExp(r'\((https://claude\.ai/(?:artifact|design)/[^\s)]+)\)');
  String? first;
  for (final line in design.split('\n')) {
    final m = link.firstMatch(line);
    if (m == null) continue;
    if (RegExp(r'\bmock', caseSensitive: false).hasMatch(line)) {
      return m.group(1);
    }
    first ??= m.group(1);
  }
  return first;
}

/// One `###` group of `## Requisitos` (R7).
@immutable
class RequirementGroup {
  const RequirementGroup(this.name, this.ids, this.summaries);

  /// Null when the requirements have no `###` group.
  final String? name;
  final List<String> ids;
  final List<String> summaries;

  /// `R1–R3`, `R5`, `R1–R3, R5`.
  String get range => idRange(ids);

  /// `**Hospedagem (R1–R3):** um cliente…; paridade no GitLab.`
  String get line {
    final head = name == null ? range : '$name ($range)';
    return '**$head:** ${_joinSummaries(summaries)}';
  }
}

/// The requirements of [doc] grouped by the `###` headings of
/// `## Requisitos` (a group without requirements is left out).
List<RequirementGroup> requirementGroups(SpecDocument doc) {
  final section = doc.section('Requisitos', exact: true);
  if (section == null) return const [];
  final out = <RequirementGroup>[];
  String? name;
  var ids = <String>[];
  var sums = <String>[];
  void flush() {
    if (ids.isNotEmpty) out.add(RequirementGroup(name, ids, sums));
    ids = [];
    sums = [];
  }

  final item = RegExp(
    r'^(?:[-*+]|\d+[.)])\s+(?:\[[ xX]\]\s+)?\**(R\d+)\**\b\s*[·:.\-–—]?\s*(.*)$',
  );
  for (final line in section.replaceAll(_comments, '').split('\n')) {
    final h = RegExp(r'^###\s+(.+?)\s*#*\s*$').firstMatch(line.trimRight());
    if (h != null) {
      flush();
      name = h.group(1)!.trim();
      continue;
    }
    final m = item.firstMatch(line);
    if (m == null) continue;
    final summary = _itemSummary(m.group(2)!);
    // The template's empty `- R1 ·` is not a requirement yet.
    if (summary.isEmpty) continue;
    ids.add(m.group(1)!);
    sums.add(summary);
  }
  flush();
  return out;
}

/// `R1–R3` from consecutive IDs; gaps split the ranges (`R1–R3, R5`).
String idRange(List<String> ids) {
  if (ids.isEmpty) return '';
  final prefix = RegExp(r'^[A-Z]+').firstMatch(ids.first)?.group(0) ?? '';
  final nums = [for (final i in ids) int.tryParse(i.substring(prefix.length))];
  if (nums.any((n) => n == null)) return ids.join(', ');
  final parts = <String>[];
  var start = nums.first!;
  var prev = start;
  void close() =>
      parts.add(start == prev ? '$prefix$start' : '$prefix$start–$prefix$prev');
  for (final n in nums.skip(1).cast<int>()) {
    if (n == prev + 1) {
      prev = n;
      continue;
    }
    close();
    start = prev = n;
  }
  close();
  return parts.join(', ');
}

final _bold = RegExp(r'^\*\*(.+?)\*\*\s*');

/// The bold title of an item (`**Um cliente por hospedagem.**`), else its
/// first sentence, without the final period.
String _itemSummary(String text) {
  final t = text.trim();
  final b = _bold.firstMatch(t);
  final s = b != null ? b.group(1)! : _firstSentence(t);
  return s.trim().replaceFirst(RegExp(r'[.:;]+$'), '');
}

String _firstSentence(String text) {
  final t = text.trim();
  final m = RegExp(r'[.!?](?=\s+["“(*A-ZÀ-Ý`])').firstMatch(t);
  return m == null ? t : t.substring(0, m.end);
}

/// `um cliente; paridade no GitLab; sem hospedagem, nada quebra.`
String _joinSummaries(List<String> s) {
  String low(String x) {
    final w = x.split(RegExp(r'\s')).first;
    // "GitLab", "CSV", "SPEC-022" keep their case.
    final keep = w.length > 1 && w.substring(1) != w.substring(1).toLowerCase();
    return keep || x.isEmpty ? x : x[0].toLowerCase() + x.substring(1);
  }

  return '${s.map(low).join('; ')}.';
}

/// First-level items of a section, each with the continuation lines joined
/// (sub-items are dropped).
List<String> _items(String? section) {
  if (section == null) return const [];
  final out = <String>[];
  var inItem = false;
  for (final line in section.replaceAll(_comments, '').split('\n')) {
    final m = RegExp(r'^(?:[-*+]|\d+[.)])\s+(.*\S)\s*$').firstMatch(line);
    if (m != null) {
      out.add(m.group(1)!);
      inItem = true;
    } else if (line.trim().isEmpty || line.startsWith('#')) {
      inItem = false;
    } else if (inItem && !RegExp(r'^\s+(?:[-*+]|\d+[.)])\s').hasMatch(line)) {
      out[out.length - 1] = '${out.last} ${line.trim()}';
    }
  }
  return out;
}

final _pId = RegExp(r'^\**(P\d+)\**\s*[·:.\-–—)]?\s*');
final _decidedLabel = RegExp(
  r'\*{0,2}Decidid[oa](?:\s*\([^)]*\))?\s*[:.]?\*{0,2}\s*:?\s*',
  caseSensitive: false,
);
final _openLabel = RegExp(
  r'\*{0,2}(?:Em aberto|Pendente|Aberta)\s*:?\*{0,2}\s*:?\s*',
  caseSensitive: false,
);

/// `P1 · **Disparo:** configurável por projeto, com …` (one line).
String _decisionLine(String item) {
  var t = item.trim();
  final id = _pId.firstMatch(t);
  final pid = id?.group(1);
  if (id != null) t = t.substring(id.end);
  String? name;
  final b = _bold.firstMatch(t);
  if (b != null && !_decidedLabel.hasMatch(b.group(0)!)) {
    name = b.group(1)!.trim().replaceFirst(RegExp(r'[.:]+$'), '');
    t = t.substring(b.end);
  }
  t = t.replaceFirst(_decidedLabel, '').trim();
  if (t.startsWith(_openLabel)) t = t.replaceFirst(_openLabel, '').trim();
  final text = _firstSentence(t);
  final head = [?pid, if (name != null) '**$name:**'].join(' · ');
  if (head.isEmpty) return text;
  if (text.isEmpty) return head;
  return name == null ? '$head · $text' : '$head $text';
}

({List<String> decided, List<String> open}) _decisions(SpecDocument doc) {
  final decided = <String>[];
  final open = <String>[];
  for (final item in _items(doc.section(SpecDocument.decisionsSection))) {
    final isOpen = !_decidedLabel.hasMatch(item) && _openLabel.hasMatch(item);
    (isOpen ? open : decided).add(_decisionLine(item));
  }
  return (decided: decided, open: open);
}

List<String> _openQuestions(SpecDocument doc) => [
  for (final q in doc.openQuestions) _decisionLine('${q.id} · ${q.text}'),
];

/// `T1 · Cliente GitLab e interface (R1–R3)` (one line each).
List<String> _tasks(SpecDocument doc) {
  final out = <String>[];
  for (final item in _items(doc.section('Tarefas', exact: true))) {
    final m = RegExp(r'^\**(T\d+)\**\s*[·:.\-–—)]?\s*(.*)$').firstMatch(item);
    if (m == null) continue;
    var rest = m.group(2)!.trim();
    final b = _bold.firstMatch(rest);
    String name;
    if (b != null) {
      name = b.group(1)!.trim().replaceFirst(RegExp(r'[.:]+$'), '');
      rest = rest.substring(b.end);
      final refs = RegExp(r'^\(([^)]*)\)').firstMatch(rest);
      if (refs != null) name = '$name (${refs.group(1)})';
    } else {
      name = _firstSentence(rest)
          .split(':')
          .first
          .trim()
          .replaceFirst(RegExp(r'[.;]+$'), '');
    }
    out.add('${m.group(1)} · $name');
  }
  return out;
}
