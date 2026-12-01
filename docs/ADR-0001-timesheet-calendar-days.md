# ADR-0001: Listar todos os dias no timesheet XLSX

- Status: Aceita
- Data: 2026-12-01

## Contexto

O timesheet exportado listava somente os dias trabalhados. Isso escondia
folgas e feriados e deixava a competência incompleta para conferência.

## Decisão

O XLSX terá uma linha para cada dia do mês, em ordem cronológica. Data e dia da
semana sempre aparecem. Em dias comuns sem trabalho, as colunas de horas e
atividade ficam vazias. Folga explícita e feriado nacional sem trabalho também
ficam sem horas, colaborador, cargo ou modalidade; a coluna Atividades / Entregas
mostra `(Folga)` ou `(Feriado) <nome>`. Se ambos se aplicarem, os dois rótulos
aparecem.

Se houver trabalho registrado em feriado, as horas e os dados permanecem, e o
nome do feriado é acrescentado à atividade. A marcação explícita de folga
prevalece sobre batidas e mantém as horas em branco. Feriados nacionais vêm do
calendário do app; feriados locais podem ser marcados como folga pelo usuário.

Linhas de folga/feriado sem trabalho recebem fundo `F2F5F9` e texto `64748B`,
mantendo a paleta azul existente. Totais e contagem de dias continuam somando
somente os dias trabalhados elegíveis.

## Consequências

- As linhas do mês passam a ser completas mesmo quando não há registros salvos.
- A semântica das linhas e o golden XLSX mudam; o oráculo Python e os testes
  devem continuar alinhados ao builder Dart.
- O arquivo preserva a mesma aba, colunas, fórmulas/valores numéricos e regras
  de validação fail-closed para dias trabalhados.
