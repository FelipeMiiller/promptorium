// SPEC-115 R1, R2 · Schema da resposta da crítica de abordagem.
//
// Segue o subconjunto estrito de SPEC-100 R3 (todos os campos em
// `required`, `additionalProperties: false`): roda igual no Claude Code e
// no Codex sem variante. O que é opcional aceita string vazia.

const _string = {'type': 'string'};
const _strings = {'type': 'array', 'items': _string};

/// Schema da resposta de [CritiqueService] (`runStructured`).
const critiqueSchema = <String, Object?>{
  'type': 'object',
  'additionalProperties': false,
  'required': ['overall', 'options', 'filesRead'],
  'properties': {
    'overall': {
      'type': 'string',
      'description': 'Leitura geral da abordagem, no máximo três linhas.',
    },
    'filesRead': {
      ..._strings,
      'description': 'Caminhos relativos dos arquivos que você leu.',
    },
    'options': {
      'type': 'array',
      'items': {
        'type': 'object',
        'additionalProperties': false,
        'required': [
          'key',
          'summary',
          'pros',
          'risks',
          'principles',
          'severity',
        ],
        'properties': {
          'key': {
            'type': 'string',
            'description': 'A chave da opção, igual à da entrada.',
          },
          'summary': {'type': 'string', 'description': 'Uma linha.'},
          'pros': _strings,
          'risks': {
            'type': 'array',
            'items': {
              'type': 'object',
              'additionalProperties': false,
              'required': ['text', 'principle'],
              'properties': {
                'text': _string,
                'principle': {
                  'type': 'string',
                  'description': 'ID do princípio tocado, ou vazio.',
                },
              },
            },
          },
          'principles': {
            'type': 'array',
            'items': {
              'type': 'object',
              'additionalProperties': false,
              'required': ['id', 'name', 'source', 'reason', 'file', 'applies'],
              'properties': {
                'id': _string,
                'name': _string,
                'source': {
                  'type': 'string',
                  'enum': ['app', 'projeto'],
                },
                'reason': _string,
                'file': {
                  'type': 'string',
                  'description': 'Arquivo do projeto do princípio, ou vazio.',
                },
                'applies': {'type': 'boolean'},
              },
            },
          },
          'severity': {
            'type': 'string',
            'enum': ['ok', 'atencao', 'grave'],
          },
        },
      },
    },
  },
};
