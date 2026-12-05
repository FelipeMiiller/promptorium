// SPEC-115 R2 · O que a crítica de abordagem devolve.
//
// Os `fromJson` são tolerantes: um campo ausente, de outro tipo ou um enum
// desconhecido vira o valor neutro, nunca uma exceção. A crítica guardada
// numa versão anterior continua abrindo.
import 'package:flutter/foundation.dart';

/// Gravidade de uma opção (R2). `grave` só quando fere uma regra do projeto
/// ou um princípio de custo alto de reverter.
enum CritiqueSeverity {
  ok('ok', 'OK'),
  attention('atencao', 'Atenção'),
  serious('grave', 'Grave');

  const CritiqueSeverity(this.key, this.label);

  /// Valor do JSON (schema e banco). Não renomear.
  final String key;
  final String label;

  /// Desconhecido = [attention]: nem esconde um problema nem alarma.
  static CritiqueSeverity fromKey(Object? key) {
    final k = '$key'.toLowerCase().trim();
    for (final s in values) {
      if (s.key == k || s.name == k) return s;
    }
    return attention;
  }
}

/// De onde vem um princípio (R7, R8): a base do app ou a do projeto.
enum CritiquePrincipleSource {
  app('app', 'app'),
  project('projeto', 'projeto');

  const CritiquePrincipleSource(this.key, this.label);

  final String key;
  final String label;

  static CritiquePrincipleSource fromKey(Object? key) {
    final k = '$key'.toLowerCase().trim();
    return k == 'projeto' || k == 'project' ? project : app;
  }
}

String _str(Object? v) => v is String ? v.trim() : (v == null ? '' : '$v');

String? _optStr(Object? v) {
  final s = _str(v);
  return s.isEmpty ? null : s;
}

List<String> _strList(Object? v) => [
  if (v is List)
    for (final e in v)
      if (_str(e).isNotEmpty) _str(e),
];

int _int(Object? v) => switch (v) {
  int i => i,
  num n => n.toInt(),
  String s => int.tryParse(s) ?? 0,
  _ => 0,
};

Map<String, Object?> _map(Object? v) =>
    v is Map ? v.map((k, v) => MapEntry('$k', v)) : const {};

/// Um princípio citado (R2): ID, fonte e por que se aplica — ou por que
/// **não** se aplica ([applies] falso), para não virar dogma.
@immutable
class CritiquePrinciple {
  const CritiquePrinciple({
    required this.id,
    required this.source,
    required this.reason,
    this.name = '',
    this.file,
    this.applies = true,
  });

  /// `CA-01`, `SOLID-S`, `PRJ-02`.
  final String id;
  final String name;
  final CritiquePrincipleSource source;
  final String reason;

  /// Arquivo do projeto onde o princípio está (`docs/arquitetura/x.md`).
  final String? file;

  /// Falso quando a crítica diz que o princípio não vale neste caso.
  final bool applies;

  factory CritiquePrinciple.fromJson(Object? json) {
    final j = _map(json);
    return CritiquePrinciple(
      id: _str(j['id']),
      name: _str(j['name']),
      source: CritiquePrincipleSource.fromKey(j['source']),
      reason: _str(j['reason']),
      file: _optStr(j['file']),
      applies: j['applies'] is bool ? j['applies'] as bool : true,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'source': source.key,
    'reason': reason,
    if (file != null) 'file': file,
    'applies': applies,
  };

  @override
  bool operator ==(Object other) =>
      other is CritiquePrinciple &&
      other.id == id &&
      other.name == name &&
      other.source == source &&
      other.reason == reason &&
      other.file == file &&
      other.applies == applies;

  @override
  int get hashCode => Object.hash(id, name, source, reason, file, applies);
}

/// Um risco de uma opção (R2). [registeredId] é o `DT-NN`/`DP-NN` criado por
/// "Registrar como débito/decisão" (R6, T5); fica no próprio risco.
@immutable
class CritiqueRisk {
  const CritiqueRisk({required this.text, this.principleId, this.registeredId});

  final String text;

  /// O princípio que o risco toca, quando há um.
  final String? principleId;
  final String? registeredId;

  /// Aceita tanto `"texto"` quanto `{"text": …}`.
  factory CritiqueRisk.fromJson(Object? json) {
    if (json is String) return CritiqueRisk(text: json.trim());
    final j = _map(json);
    return CritiqueRisk(
      text: _str(j['text']),
      principleId: _optStr(j['principle']),
      registeredId: _optStr(j['registeredId']),
    );
  }

  Map<String, Object?> toJson() => {
    'text': text,
    if (principleId != null) 'principle': principleId,
    if (registeredId != null) 'registeredId': registeredId,
  };

  CritiqueRisk withRegisteredId(String? id) =>
      CritiqueRisk(text: text, principleId: principleId, registeredId: id);

  @override
  bool operator ==(Object other) =>
      other is CritiqueRisk &&
      other.text == text &&
      other.principleId == principleId &&
      other.registeredId == registeredId;

  @override
  int get hashCode => Object.hash(text, principleId, registeredId);
}

/// A crítica de uma opção do gate (R2).
@immutable
class OptionCritique {
  const OptionCritique({
    required this.key,
    required this.summary,
    required this.severity,
    this.pros = const [],
    this.risks = const [],
    this.principles = const [],
  });

  /// Chave da opção no gate (`1`, `2`, `P3`, `plano`).
  final String key;

  /// Uma linha.
  final String summary;
  final List<String> pros;
  final List<CritiqueRisk> risks;
  final List<CritiquePrinciple> principles;
  final CritiqueSeverity severity;

  factory OptionCritique.fromJson(Object? json) {
    final j = _map(json);
    return OptionCritique(
      key: _str(j['key']),
      summary: _str(j['summary']),
      severity: CritiqueSeverity.fromKey(j['severity']),
      pros: _strList(j['pros']),
      risks: [
        if (j['risks'] case final List l)
          for (final r in l) CritiqueRisk.fromJson(r),
      ].where((r) => r.text.isNotEmpty).toList(),
      principles: [
        if (j['principles'] case final List l)
          for (final p in l) CritiquePrinciple.fromJson(p),
      ].where((p) => p.id.isNotEmpty).toList(),
    );
  }

  Map<String, Object?> toJson() => {
    'key': key,
    'summary': summary,
    'severity': severity.key,
    'pros': pros,
    'risks': [for (final r in risks) r.toJson()],
    'principles': [for (final p in principles) p.toJson()],
  };

  OptionCritique copyWith({List<CritiqueRisk>? risks}) => OptionCritique(
    key: key,
    summary: summary,
    severity: severity,
    pros: pros,
    risks: risks ?? this.risks,
    principles: principles,
  );
}

/// A crítica de um gate (R2, R4, R5): a leitura geral, as opções e quem a
/// gerou.
@immutable
class ApproachCritique {
  const ApproachCritique({
    required this.overall,
    required this.options,
    this.filesRead = const [],
    this.provider = '',
    this.model,
    this.tokens = 0,
    this.createdAt,
    this.inputOptions = const [],
  });

  /// Leitura geral da abordagem, em até três linhas.
  final String overall;
  final List<OptionCritique> options;

  /// Arquivos do repositório que a execução leu (R1).
  final List<String> filesRead;

  /// `claude` / `codex`, o modelo informado e os tokens (rodapé, R4).
  final String provider;
  final String? model;
  final int tokens;
  final DateTime? createdAt;

  /// As opções que o gate pôs na mesa (`key`, `title`, `detail`,
  /// `suggested`), guardadas com a crítica (R5): as alternativas das
  /// Decisões da spec são geradas por IA e só vivem na memória; ao reabrir
  /// o app, a tela as recupera daqui e a mesma entrada não roda de novo.
  final List<Map<String, Object?>> inputOptions;

  /// A crítica da opção [key], quando existe.
  OptionCritique? option(String key) =>
      options.where((o) => o.key == key).firstOrNull;

  /// A pior gravidade entre as opções ([CritiqueSeverity.ok] sem opções).
  CritiqueSeverity get worst => options.fold(
    CritiqueSeverity.ok,
    (w, o) => o.severity.index > w.index ? o.severity : w,
  );

  /// No máximo três linhas, como pede R2.
  static String clampOverall(String text) => text
      .trim()
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .take(3)
      .join('\n');

  /// A resposta da execução (o JSON do schema) mais quem a gerou.
  factory ApproachCritique.fromJson(
    Object? json, {
    String? provider,
    String? model,
    int? tokens,
    DateTime? createdAt,
  }) {
    final j = _map(json);
    return ApproachCritique(
      overall: clampOverall(_str(j['overall'])),
      options: [
        if (j['options'] case final List l)
          for (final o in l) OptionCritique.fromJson(o),
      ].where((o) => o.key.isNotEmpty).toList(),
      filesRead: _strList(j['filesRead']),
      provider: provider ?? _str(j['provider']),
      model: model ?? _optStr(j['model']),
      tokens: tokens ?? _int(j['tokens']),
      createdAt:
          createdAt ?? DateTime.tryParse(_str(j['createdAt']))?.toLocal(),
      inputOptions: [
        if (j['inputOptions'] case final List l)
          for (final o in l)
            if (o is Map) {for (final e in o.entries) '${e.key}': e.value},
      ],
    );
  }

  Map<String, Object?> toJson() => {
    'overall': overall,
    'options': [for (final o in options) o.toJson()],
    'filesRead': filesRead,
    'provider': provider,
    if (model != null) 'model': model,
    'tokens': tokens,
    if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
    if (inputOptions.isNotEmpty) 'inputOptions': inputOptions,
  };

  ApproachCritique copyWith({
    List<OptionCritique>? options,
    String? provider,
    String? model,
    int? tokens,
    DateTime? createdAt,
    List<Map<String, Object?>>? inputOptions,
  }) => ApproachCritique(
    overall: overall,
    options: options ?? this.options,
    filesRead: filesRead,
    provider: provider ?? this.provider,
    model: model ?? this.model,
    tokens: tokens ?? this.tokens,
    createdAt: createdAt ?? this.createdAt,
    inputOptions: inputOptions ?? this.inputOptions,
  );

  /// Grava o ID registrado (R6) no risco [riskIndex] da opção [optionKey].
  ApproachCritique withRegisteredRisk(
    String optionKey,
    int riskIndex,
    String? registeredId,
  ) => copyWith(
    options: [
      for (final o in options)
        if (o.key == optionKey && riskIndex >= 0 && riskIndex < o.risks.length)
          o.copyWith(
            risks: [
              for (final (i, r) in o.risks.indexed)
                i == riskIndex ? r.withRegisteredId(registeredId) : r,
            ],
          )
        else
          o,
    ],
  );
}

/// A chave da opção diz algo a quem lê: a tecla do modal (`1`–`4`) ou o ID
/// de uma etapa (`R3`). `rec`, `alt1`, `decidida` e `plano` são internas e
/// não aparecem na tela nem no texto do débito.
bool critiqueKeyIsLabel(String key) =>
    RegExp(r'^(?:\d+|[A-Z]{1,4}-?\d+)$').hasMatch(key);
