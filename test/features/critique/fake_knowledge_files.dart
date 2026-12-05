import 'package:path/path.dart' as p;
import 'package:promptorium/features/critique/knowledge_base.dart';

/// Disco em memória para o leitor da base do projeto.
class FakeKnowledgeFiles implements KnowledgeFiles {
  FakeKnowledgeFiles([Map<String, String>? files, Set<String>? dirs])
    : files = {...?files},
      dirs = {...?dirs};

  final Map<String, String> files;
  final Set<String> dirs;

  @override
  Future<List<String>?> listMarkdown(String dir) async {
    final inside = [
      for (final f in files.keys)
        if (p.dirname(f) == dir && f.endsWith('.md')) f,
    ]..sort();
    if (inside.isEmpty && !dirs.contains(dir)) return null;
    return inside;
  }

  @override
  Future<String?> read(String path) async => files[path];

  @override
  Future<void> write(String path, String content) async {
    files[path] = content;
    dirs.add(p.dirname(path));
  }
}
