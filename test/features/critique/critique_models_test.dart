import 'package:flutter_test/flutter_test.dart';
import 'package:promptorium/core/providers/structured_schema.dart';
import 'package:promptorium/features/critique/critique_models.dart';
import 'package:promptorium/features/critique/critique_schema.dart';

void main() {
  group('modelos da crítica (R2)', () {
    final json = {
      'overall': 'linha 1\nlinha 2\n\nlinha 3\nlinha 4',
      'filesRead': ['lib/cart_widget.dart', ''],
      'options': [
        {
          'key': '2',
          'summary': 'Caso de uso CalcularFrete',
          'pros': ['Testável sem widget'],
          'risks': [
            {'text': 'Mais um arquivo', 'principle': 'TS-04'},
            'risco em texto',
            {'text': ''},
          ],
          'principles': [
            {
              'id': 'PRJ-02',
              'name': 'Regra de negócio em lib/domain/',
              'source': 'projeto',
              'reason': 'o projeto manda',
              'file': 'docs/arquitetura/camadas.md',
              'applies': true,
            },
            {
              'id': 'TS-04',
              'name': 'YAGNI',
              'source': 'app',
              'reason': 'não vale se o frete ganhar regra por região',
              'file': '',
              'applies': false,
            },
            {'name': 'sem id'},
          ],
          'severity': 'ok',
        },
        {'key': '1', 'severity': 'grave'},
        {'summary': 'sem chave'},
      ],
    };

    test('fromJson lê tudo e descarta o que não serve', () {
      final c = ApproachCritique.fromJson(
        json,
        provider: 'claude',
        model: 'sonnet',
        tokens: 2400,
      );
      expect(c.overall.split('\n'), hasLength(3));
      expect(c.filesRead, ['lib/cart_widget.dart']);
      expect(c.options.map((o) => o.key), ['2', '1']);
      final o = c.option('2')!;
      expect(o.severity, CritiqueSeverity.ok);
      expect(o.risks, hasLength(2));
      expect(o.risks.first.principleId, 'TS-04');
      expect(o.risks.last.text, 'risco em texto');
      expect(o.principles, hasLength(2));
      expect(o.principles.first.source, CritiquePrincipleSource.project);
      expect(o.principles.first.file, 'docs/arquitetura/camadas.md');
      expect(o.principles.last.applies, isFalse);
      expect(o.principles.last.file, isNull);
      expect(c.worst, CritiqueSeverity.serious);
      expect((c.provider, c.model, c.tokens), ('claude', 'sonnet', 2400));
    });

    test('toJson → fromJson preserva a crítica', () {
      final c = ApproachCritique.fromJson(
        json,
        provider: 'codex',
        model: 'gpt',
        tokens: 10,
        createdAt: DateTime.utc(2026, 12, 5, 10),
      );
      final back = ApproachCritique.fromJson(c.toJson());
      expect(back.toJson(), c.toJson());
      expect(back.createdAt!.toUtc(), DateTime.utc(2026, 12, 5, 10));
    });

    test('JSON estranho não lança', () {
      for (final bad in [
        null,
        3,
        'x',
        [],
        {'options': 'x'},
      ]) {
        final c = ApproachCritique.fromJson(bad);
        expect(c.options, isEmpty);
        expect(c.overall, '');
      }
      expect(CritiqueSeverity.fromKey('???'), CritiqueSeverity.attention);
      expect(CritiqueSeverity.fromKey('GRAVE'), CritiqueSeverity.serious);
      expect(CritiqueSeverity.fromKey('atencao'), CritiqueSeverity.attention);
      expect(OptionCritique.fromJson({'key': 1, 'pros': 'x'}).pros, isEmpty);
    });

    test('R6: o ID registrado fica no risco', () {
      final c = ApproachCritique.fromJson(json);
      final next = c.withRegisteredRisk('2', 0, 'DT-09');
      expect(next.option('2')!.risks.first.registeredId, 'DT-09');
      expect(next.option('2')!.risks.last.registeredId, isNull);
      expect(
        ApproachCritique.fromJson(next.toJson())
            .option('2')!
            .risks
            .first
            .registeredId,
        'DT-09',
      );
      // Índice fora do intervalo: nada muda.
      expect(c.withRegisteredRisk('2', 9, 'DT-10').toJson(), c.toJson());
    });
  });

  test('o schema segue o subconjunto estrito (SPEC-100 R3)', () {
    expect(codexSchemaProblems(critiqueSchema), isEmpty);
    expect(codexSchemaProblems(codexCompatibleSchema(critiqueSchema)), isEmpty);
  });
}
