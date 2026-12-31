import 'ai_prompt_texts.dart';

const _next = 'Próximos passos – tabela: Tarefa | Responsável | Prazo';
const _again = 'Trechos para ouvir de novo – com o horário';

/// Report prompts in Portuguese (see ai_prompts.dart).
const ptPrompts = PromptTexts(
  langLabel: 'Idioma do relatório: ',
  pair: '{a}, com o mesmo texto abaixo de cada parágrafo em {b}',
  meetingLang: 'o idioma principal da reunião',
  pageA3: 'A3 paisagem, 1 página',
  pageA4: 'A4 retrato, 1–2 páginas',
  stamp: '- No alto à direita, três campos de assinatura vazios: Elaborado (作成) | Verificado (確認) | Aprovado (承認).',
  mark: '- No rodapé de cada página, à esquerda: "MeetNote · {site}" em cinza, 9pt, com link para {url}; número da página à direita. Marca d\'água: a palavra "MeetNote" em cinza bem claro, na diagonal, atrás do conteúdo.',
  ownRole: 'responsável pela ata da reunião',
  ownDoc: 'um relatório conforme o meu modelo',
  frame: '''
Você é {role}. Com base na transcrição da reunião em anexo, escreva {doc}. {langLine}

CONTEÚDO (nesta ordem; omita os itens sem conteúdo)
{sections}

REGRAS
- Use apenas o que está na transcrição; se faltar algo, escreva "não está claro". Ela vem de reconhecimento de voz e pode ter palavras erradas: marque os pontos duvidosos com ⚠ e o horário.
- Separe o que foi decidido, o que ainda está em discussão e o que você recomenda.
- Frases curtas; números, nomes e datas exatos.{rule}

FORMATO (relatório empresarial japonês)
- Gere um arquivo PDF (Word, se não for possível): {page}, margens de 2 cm, com números de página.
- No alto: título do relatório centralizado, 16pt em negrito; data à direita; abaixo, um quadro de duas colunas (rótulo cinza | conteúdo): reunião, data e hora, participantes, duração.{stamp}
- Seções numeradas, títulos de 12pt em negrito sobre cinza claro; texto de 10,5pt; uma só fonte.
- Tabelas com bordas finas em toda a largura, primeira linha cinza; nunca divida uma linha entre páginas.{mark}
- Se não puder gerar um arquivo, responda no chat com o mesmo formato.''',
  reports: {
    'exec': PromptText(
      'analista de reuniões',
      'um relatório de análise que começa pela conclusão',
      [
        'Conclusão principal – 4–6 frases com os números mais importantes',
        'Contexto e objetivo – um parágrafo curto',
        'Números principais – tabela: Item | Número | Significado, comparação, condições',
        'Conteúdo por tema – um subitem por tema, 3–6 frases e o resultado',
        'Decisões necessárias – tabela: Assunto | Situação | Proposta e motivo',
        'O que foi acordado – tópicos com números e condições',
        'Riscos – tabela: Risco | Impacto | Como tratar, o mais importante primeiro',
        _next,
        _again,
      ],
      'Dê detalhes suficientes para quem não participou: em cada tema, quem disse o quê, por quê, os números e o resultado. Inclua todos os valores, quantidades, percentuais e datas importantes, como foram ditos e com a unidade; não calcule números novos. Se a reunião foi curta, o relatório também será; não repita ideias para encher páginas.',
      'A4 retrato, cerca de 3 páginas',
    ),
    'facts': PromptText(
      'responsável por reunir os dados da reunião',
      'uma lista completa de datas, números e tarefas',
      [
        'Visão geral – quantas datas, números e tarefas; o que exige atenção primeiro',
        'Datas e prazos, em ordem – tabela: Nº | Data, hora, prazo | Conteúdo | Dito por | Observações | Minuto',
        'Números – tabela: Nº | Número, unidade | A que se refere | Dito por | Observações | Minuto',
        'Tarefas – tabela: Nº | Tarefa | Responsável | Prazo | Observações | Minuto',
        'O que não bate ou não está claro – tabela: Item | Por quê | A quem perguntar',
      ],
      'Liste tudo, inclusive o que foi citado de passagem; não selecione nem junte linhas. As observações dizem se está decidido, previsto ou em discussão, as condições e o valor anterior, se mudou. Mantenha expressões como "próxima sexta" como foram ditas e acrescente a data só quando for certa. "Minuto" é o tempo na transcrição. Antes de terminar, releia a transcrição do início ao fim e acrescente o que faltar.',
      'A4 paisagem, quantas páginas forem necessárias',
    ),
    'minutes': PromptText(
      'responsável pela ata da reunião',
      'a ata da reunião (議事録)',
      [
        'Objetivo e resultado – 2–3 frases',
        'Conteúdo por tema – tabela: Tema | Principais opiniões (quem) | Resultado',
        'Decisões – tabela: Nº | Decisão | Decidido por',
        _next,
        'Pendências e próxima reunião – tópicos',
      ],
    ),
    'tasks': PromptText(
      'responsável por coordenar tarefas',
      'uma planilha de atribuição e acompanhamento de tarefas',
      [
        'Visão geral – número de tarefas, a mais urgente',
        'Lista de tarefas – tabela: Nº | Tarefa | Responsável | Prazo | Prioridade (alta/média/baixa) | Situação',
        'Tarefas sem responsável ou sem prazo – tabela: Tarefa | O que falta | Sugestão',
        'Dependências – o que precisa terminar antes',
      ],
    ),
    'daily': PromptText(
      'integrante da equipe que presta contas à chefia',
      'um relatório diário ou semanal (日報・週報)',
      [
        'Destaques – 2–3 frases',
        'Trabalho feito – tabela: Trabalho | Resultado | Andamento',
        'Problemas e ações – tabela: Problema | Causa | Ação',
        'Plano do próximo período – tabela: Tarefa | Responsável | Prazo',
        'Apoio necessário da chefia',
      ],
    ),
    'horenso': PromptText(
      'integrante da equipe de uma empresa japonesa',
      'um relatório Ho-Ren-So (報告・連絡・相談)',
      [
        'Conclusão – 1–2 frases',
        'Relato (報告) – tabela: Assunto | Situação | Resultado',
        'Aviso (連絡) – tabela: Informação | Quem precisa saber | Quando',
        'Consulta (相談) – tabela: Questão | Opções | Opinião de quem relata | Resposta necessária até',
      ],
    ),
    'ringi': PromptText(
      'a pessoa que pede a aprovação',
      'um pedido de aprovação (稟議書)',
      [
        'O que se pede – tabela: Pedido | Valor | Período | Fornecedor',
        'Motivo e objetivo',
        'Comparação das opções – tabela: Opção | Custo | Vantagens | Desvantagens',
        'Benefício esperado – somente números que foram ditos',
        'Riscos e prevenção – tabela: Risco | Prevenção',
        'O que ainda falta antes de enviar o pedido',
      ],
    ),
    'trip': PromptText(
      'a pessoa que fez a viagem a trabalho',
      'um relatório de viagem a trabalho (出張報告書)',
      [
        'Dados da viagem – tabela: Destino | Datas | Viajantes | Objetivo',
        'Principais resultados – 2–3 frases',
        'Visitas – tabela: Organização, pessoas | Conteúdo | Resultado',
        'Observações e propostas',
        _next,
      ],
    ),
    'logic': PromptText(
      'especialista em análise de argumentos',
      'uma análise lógica da reunião',
      [
        'Resumo e nota de lógica – de 0 a 10, explicada em 2–4 frases',
        'Principais argumentos – tabela: Quem | Afirmação | Evidência | Avaliação (sólido/fraco/sem fundamento)',
        'Contradições e falácias – tabela: Horário | Conteúdo | Por quê',
        'Informações que faltam e perguntas em aberto',
        'Recomendações – numeradas',
      ],
      'Acompanhe cada observação com o horário e uma citação curta e exata.',
    ),
    'visit': PromptText(
      'representante de vendas',
      'um relatório de reunião comercial (商談報告書)',
      [
        'Resultado e chance de fechamento – alta/média/baixa, e por quê',
        'Cliente – tabela: Empresa | Pessoas, cargos | Quem decide | Orçamento | Para quando',
        'Necessidades e problemas – tabela: Necessidade | O que o cliente disse | Importância',
        'Perguntas, receios e respostas – tabela: Pergunta | Resposta dada | A complementar',
        'Concorrentes citados',
        _next,
      ],
    ),
    'proposal': PromptText(
      'consultor(a) de soluções',
      'uma proposta para o cliente (提案書)',
      [
        'Nosso entendimento das suas necessidades',
        'Solução proposta – tabela: Problema | Solução | Benefício',
        'Escopo e cronograma – tabela: Fase | Conteúdo | Período',
        'Custo – tabela: Item | Valor | Observação',
        'Próximos passos',
      ],
      'O cliente vai ler este documento: nada de comentários internos. Escreva "a confirmar" para preços ou compromissos que ninguém citou.',
    ),
    'negotiation': PromptText(
      'responsável pela negociação de contratos',
      'um relatório de negociação de contrato',
      [
        'Situação geral – 2–3 frases',
        'Comparação das condições – tabela: Cláusula | Nosso lado | Outro lado | Situação (acordado/em aberto/em desacordo)',
        'Concessões – tabela: Lado | Concessão | Em troca de',
        'Riscos para um advogado ou a chefia verificar',
        'Plano para a próxima rodada',
      ],
      'Nunca registre uma gentileza ou promessa vaga como acordo.',
    ),
    'complaint': PromptText(
      'responsável pelo atendimento ao cliente',
      'um relatório de reclamação (クレーム報告書)',
      [
        'Dados – tabela: Cliente | Produto ou serviço | Data | Gravidade',
        'O que aconteceu – tabela: Horário | Fato',
        'Causa – confirmada e suspeita',
        'Ações – tabela: Imediata | Duradoura | Responsável | Prazo',
        'Resposta ao cliente',
      ],
      'Separe fatos de suposições; não culpe indivíduos.',
    ),
    'marketing': PromptText(
      'líder de marketing',
      'um relatório da reunião de marketing',
      [
        'Objetivo e conclusão – 2–3 frases',
        'Resultados atuais – tabela: Indicador | Realizado | Meta',
        'Público e mensagem – tabela: Público | Necessidade | Mensagem',
        'Plano – tabela: Canal | Conteúdo | Orçamento | Responsável | Prazo',
        'Ideias ainda não decididas',
      ],
    ),
    'partnership': PromptText(
      'responsável por parcerias',
      'um relatório das conversas de parceria',
      [
        'Conclusão – o quanto os dois lados estão prontos',
        'Partes – tabela: Organização | Pessoas, cargos | O que desejam',
        'Cooperação – tabela: Item | O que o lado A faz | O que o lado B faz | Situação',
        'Condições e custos',
        'Diferenças ainda a discutir',
        _next,
      ],
    ),
    'production': PromptText(
      'gerente de produção',
      'um relatório da reunião de produção (生産会議)',
      [
        'Situação geral – 2–3 frases',
        'Produção – tabela: Produto, linha | Plano | Realizado | Diferença | Motivo',
        'Problemas por QCDS – tabela: Qualidade, custo, entrega, segurança | Problema | Contramedida',
        'Recursos (4M) – pessoas, máquinas, materiais, método',
        _next,
      ],
    ),
    'cause': PromptText(
      'engenheiro(a) da qualidade',
      'um relatório de causa raiz e ação corretiva (なぜなぜ分析・是正処置)',
      [
        'Problema – tabela: O quê | Onde | Quando | Quantidade | Impacto',
        'Contenção',
        'Cinco porquês – tabela: Porquê 1 a 5 | Resposta | Evidência',
        'Correção e prevenção – tabela: Ação | Responsável | Prazo | Como verificar',
        'Aplicação em outros locais (横展開)',
      ],
      'A cadeia de porquês usa só o que foi dito; marque cada passo suposto como "hipótese".',
    ),
    'a3': PromptText(
      'responsável por resolver problemas pelo método Toyota',
      'um relatório A3 de solução de problemas',
      [
        'Contexto',
        'Situação atual – com números',
        'Meta',
        'Análise das causas',
        'Contramedidas – tabela: Causa | Contramedida',
        'Plano – tabela: Tarefa | Responsável | Prazo',
        'Resultados e acompanhamento',
      ],
      'Tudo em uma página paisagem com duas colunas: seções 1–4 à esquerda, 5–7 à direita.',
    ),
    'kaizen': PromptText(
      'líder da equipe de melhoria',
      'uma proposta Kaizen (改善提案書)',
      [
        'Melhoria e efeito esperado – 1–2 frases',
        'Antes e depois – tabela: Item | Antes (改善前) | Depois (改善後)',
        'Efeito – tabela: Tempo, custo, qualidade, segurança | Ganho',
        'Custo e condições',
        _next,
      ],
    ),
    'safety': PromptText(
      'responsável pela segurança do trabalho',
      'uma ata de reunião de segurança (KY・危険予知)',
      [
        'Trabalho e área',
        'Perigos – tabela: Perigo | O que pode acontecer | Nível (alto/médio/baixo) | Medida | Responsável',
        'Acidentes e quase acidentes (ヒヤリハット) – citados na reunião',
        'Meta de ação de hoje – 1 frase',
        'Presença – tabela: Nome | Assinatura',
      ],
    ),
    'site': PromptText(
      'mestre ou gerente de obra',
      'uma ata de reunião de obra (工事打合せ簿)',
      [
        'Obra – tabela: Nome | Etapa | Partes presentes',
        'Andamento – tabela: Item | Plano | Realizado | Motivo do atraso',
        'Pedidos e respostas – tabela: De | Conteúdo | Resposta | Prazo',
        'Mudanças de projeto e custos extras',
        'Segurança e qualidade',
        _next,
      ],
    ),
    'progress': PromptText(
      'gerente de projeto',
      'um relatório de andamento do projeto (進捗報告書)',
      [
        'Situação geral – 🟢 no prazo, 🟡 atenção, 🔴 atrasado; e por quê',
        'Andamento – tabela: Item | Plano | Realizado | Situação',
        'Problemas (課題) – tabela: Problema | Impacto | Ação | Responsável | Prazo',
        'Riscos – tabela: Risco | Probabilidade | Prevenção',
        'Próximos marcos e decisões necessárias',
      ],
    ),
    'requirements': PromptText(
      'analista de requisitos',
      'um documento de requisitos (要件定義書)',
      [
        'Objetivo e escopo – o que está dentro e fora',
        'Usuários e processo atual',
        'Requisitos funcionais – tabela: ID | Requisito | Quem precisa | Prioridade (obrigatório/recomendado/opcional)',
        'Outros requisitos – velocidade, segurança, operação',
        'Restrições e premissas',
        'Perguntas para o cliente – tabela: Pergunta | Por que importa | Prazo',
      ],
    ),
    'incident': PromptText(
      'engenheiro(a) de operações',
      'um relatório de incidente de sistema (障害報告書)',
      [
        'Resumo – tabela: Início | Recuperação | Alcance do impacto | Gravidade',
        'Linha do tempo – tabela: Horário | Fato | Tratado por',
        'Causa direta e causa raiz',
        'Medidas – tabela: Temporária | Permanente | Responsável | Prazo',
        'Aviso a clientes e usuários',
      ],
    ),
    'interview': PromptText(
      'recrutador(a)',
      'uma ficha de avaliação de entrevista (面接評価シート)',
      [
        'Candidato(a) – tabela: Nome | Vaga | Experiência | Disponível a partir de',
        'Avaliação – tabela: Critério | Nota 1–5 | Resposta em que se baseia',
        'Pontos fortes e pontos a perguntar',
        'Desejos do(a) candidato(a) – salário, condições',
        'Resultado sugerido e próximo passo',
      ],
      'Avalie somente pelos requisitos da vaga; nunca use idade, sexo, estado civil, origem, religião ou saúde. O resultado é uma sugestão: quem entrevista decide.',
    ),
    'one_on_one': PromptText(
      'gestor(a) direto(a)',
      'um registro de conversa individual (1on1面談記録)',
      [
        'Pontos principais – 2–3 frases',
        'O que foi bem',
        'Dificuldades e apoio – tabela: Dificuldade | Apoio | Quem',
        'Metas e desenvolvimento – tabela: Meta | Primeiro passo | Prazo',
        'Para a próxima vez',
      ],
      'Tom respeitoso; escreva o que foi dito, sem supor sentimentos.',
    ),
    'training': PromptText(
      'responsável por treinamentos',
      'um relatório de treinamento (研修報告書)',
      [
        'Curso – tabela: Nome | Instrutor(a) | Participantes | Objetivo',
        'Conteúdo – tabela: Parte | Pontos principais',
        'Perguntas e respostas – tabela: Pergunta | Resposta',
        'O que foi aprendido e como aplicar no trabalho',
        'Sugestões para o próximo curso',
      ],
    ),
    'lecture': PromptText(
      'assistente de ensino',
      'anotações da aula para revisão',
      [
        'A aula em 3 frases',
        'Conceitos – tabela: Termo | Explicação | Exemplo dado',
        'Roteiro da aula – com o horário',
        'Tarefas e datas de entrega',
        'Autoavaliação – 5 perguntas com respostas',
      ],
      'Seja fiel ao que foi ensinado; marque como "acréscimo" tudo o que você adicionar.',
    ),
    'health': PromptText(
      'secretário(a) médico(a)',
      'um registro de consulta no formato SOAP',
      [
        'S – O que o paciente relatou',
        'O – Exame e medições – tabela: Item | Resultado',
        'A – Avaliação do profissional',
        'P – Plano – tabela: Medicamento ou ação | Como | Retorno',
        'Orientações e perguntas em aberto',
      ],
      'Nunca faça diagnóstico nem acrescente medicamentos ou doses. Marque com ⚠ um nome ou dose duvidosos. Termine com: "Rascunho, a ser confirmado pelo profissional".',
    ),
    'legal': PromptText(
      'assistente jurídico(a)',
      'um resumo da consulta jurídica',
      [
        'Questão consultada – 2–3 frases',
        'Fatos em ordem – tabela: Data | Fato | Prova',
        'Orientação dada – tabela: Questão | Orientação | Certeza',
        'Documentos que faltam',
        'Prazos importantes e próximos passos – tabela: Tarefa | Responsável | Prazo',
      ],
      'Escreva apenas o que foi dito; nunca acrescente uma lei por conta própria. Marque cada lei citada como "a verificar".',
    ),
    'finance': PromptText(
      'analista financeiro(a)',
      'um relatório financeiro e orçamentário',
      [
        'Conclusão – 2–3 frases',
        'Principais números – tabela: Item | Orçado | Realizado | Diferença',
        'Motivos das diferenças',
        'Gastos a aprovar – tabela: Item | Valor | Motivo | Quando',
        'Riscos de fluxo de caixa',
        _next,
      ],
      'Mantenha cada número como foi dito, com unidade e período. Marque o que você calcular como "calculado a partir de"; aponte números que não batem.',
    ),
    'realestate': PromptText(
      'consultor(a) imobiliário(a)',
      'um relatório de consultoria e visita a imóveis',
      [
        'Necessidades do cliente – tabela: Região | Tipo | Área | Orçamento | Quando',
        'Imóveis vistos – tabela: Endereço | Preço | Vantagens | Desvantagens | Reação do cliente',
        'Pontos jurídicos e financeiros a verificar',
        'Nível de interesse e motivos',
        _next,
      ],
    ),
    'event': PromptText(
      'integrante da secretaria do evento',
      'um relatório de seminário ou evento',
      [
        'Resumo – 3–5 frases',
        'Palestras – tabela: Palestrante | Tema | Mensagem principal',
        'Citações – palavras exatas, com o horário',
        'Perguntas e respostas – tabela: Pergunta | Resposta',
        'Conclusões e próximos passos',
      ],
    ),
  },
);
