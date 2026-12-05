import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/features/critique/knowledge_base.dart';

/// Os quatro temas que vêm com o app (R7): todo princípio com ID do prefixo
/// do tema, nome e os quatro campos; IDs únicos; soma bem abaixo de 40 KB.
void main() {
  final pubspec = File('pubspec.yaml').readAsStringSync();

  test('os temas estão registrados no pubspec', () {
    expect(pubspec, contains('- assets/knowledge/'));
  });

  var total = 0;
  final seen = <String>{};
  for (final theme in knowledgeThemes) {
    test('${theme.asset}: todo princípio tem todos os campos', () {
      final file = File(theme.asset);
      expect(file.existsSync(), isTrue, reason: theme.asset);
      final text = file.readAsStringSync();
      total += utf8.encode(text.trim()).length;
      final loaded = LoadedKnowledgeTheme.parse(theme, text);
      expect(loaded.principles.length, inInclusiveRange(6, 10));
      // Nenhum título `## ` fora do formato `## ID · Nome`.
      final h2 = RegExp(r'^## ', multiLine: true).allMatches(text).length;
      expect(h2, loaded.principles.length);
      for (final pr in loaded.principles) {
        expect(pr.id, startsWith(theme.prefix), reason: pr.id);
        expect(pr.name.trim(), isNotEmpty, reason: pr.id);
        expect(pr.missingFields, isEmpty, reason: pr.id);
        expect(seen.add(pr.id), isTrue, reason: 'ID repetido: ${pr.id}');
      }
    });
  }

  test('a soma dos quatro fica bem abaixo de 40 KB', () {
    expect(total, greaterThan(0));
    expect(total, lessThan(knowledgeAppBaseLimitBytes * 3 ~/ 4));
  });
}
