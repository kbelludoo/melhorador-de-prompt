# Comparação de prompts em modelos locais

VISÃO A/B de prompts originais e otimizados em modelos reais, comparar qualidade, custo e tokens. P0 inferência local sem API paga, parâmetros e tarefas iguais por par, sem excluir falhas. P1 >=2 modelos e >=8 pares cada, máximo 64 tokens de saída e 120 s por chamada. Verificar branches, incorporar melhorias compatíveis, publicar resultados após auditoria. CLI e JSONL reproduzíveis. Qualidade medida, não exigir que o otimizado vença. Verificar pares, regressão, custo e tempo.

ESCOPO E INTERFACES Use o executor [ab_modelos.nim](../../avaliador/ab_modelos.nim) com llama-server e arquivos GGUF. Compare entrada, saída e latência, separando os pares inalterados. Defina critérios antes de executar. Trate outras análises como exploratórias.

PRONTO QUANDO Todos os pares estiverem registrados, as somas conferirem e a revisão cega indicar no máximo defeitos menores em até duas rodadas.

ENTREGAS E AMBIENTE [Relatório, JSONL e instruções](../../resultados/ab-local/README.md). Windows e Python 3.11+. Uma rodada de revisão, zero defeitos apontados. O ensaio mede custo de API e não inclui consumo elétrico.

FIXO × VARIÁVEL Mantenha tarefas, gabaritos, limites e parâmetros. Varie modelo e formulação.
