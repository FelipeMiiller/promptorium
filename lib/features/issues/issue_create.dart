import 'package:drift/drift.dart' show Value;

import '../../core/git/issue_host.dart' show IssueHostClient;
import '../../data/db/app_database.dart';
import '../../data/repos/specs_repo.dart';
import '../specs/spec_service.dart';

// SPEC-116 R7: the body moved to issue_body.dart (`issueBodyFromSpec`).
export 'issue_body.dart';

/// "Criar issue" (SPEC-074 R11): a spec without `issue:` gets an issue on
/// GitHub, and only then the link.

/// Creates the issue on the host (`gh` / `glab`) and only then writes
/// `issue: N` in the file of [spec] (R11). A failure of the CLI leaves the
/// spec as it was. Returns the number of the issue.
Future<int> createIssueForSpec({
  required IssueHostClient client,
  required SpecService service,
  required SpecsRepo repo,
  required Workspace ws,
  required Spec spec,
  required String title,
  required String body,
  List<String> labels = const [],
  String? milestone,
  String? assignee,
}) async {
  // SPEC-116 R17: look again right before creating.
  final before = await service.read(ws, spec);
  final linked = before == null ? null : SpecDocument.parse(before).issue;
  if (linked != null) {
    throw SpecException('${spec.code} já está ligada à issue #$linked.');
  }
  final n = await client.create(
    title: title.trim(),
    body: body,
    labels: labels,
    milestone: milestone,
    assignee: assignee,
  );
  final text = await service.read(ws, spec);
  if (text == null) {
    throw SpecException(
      'A issue #$n foi criada, mas o arquivo de ${spec.code} sumiu: escreva '
      'issue: $n no cabeçalho da spec.',
    );
  }
  final saved = await service.save(
    ws,
    spec,
    SpecDocument.parse(text).withIssue(n),
  );
  await repo.update(
    saved.id,
    const SpecsCompanion(issueState: Value(IssueState.open)),
  );
  return n;
}
