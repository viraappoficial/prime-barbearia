---
name: feedback-novidades-apos-alteracoes
description: "Sempre que terminar alterações visíveis para a equipe do Prime Staff, lançar na tela de Novidades (tabela novidades), sem esperar o usuário pedir."
metadata:
  node_type: memory
  type: feedback
---

Depois de concluir e subir qualquer alteração que a equipe (admin, barbeiro, recepção) vá perceber no Prime Staff, registrar na tela de **Novidades** (Gestão › Novidades, tabela `public.novidades`) e já publicar, sem pedir de novo.

**Why:** Em 2026-11-30 o Gabriel pediu a janela "o que mudou" (aparece até 3 vezes por pessoa) e definiu como regra: "Fica como regra sempre que terminamos as alterações já lançar nessa tela". A equipe fica sabendo do que mudou sem depender dele para avisar.

**How to apply:**
- Escrever só o que a pessoa nota: tela nova, fluxo diferente, erro corrigido. Ficam de fora refatoração, migration sem efeito visível e mudança interna.
- Itens no formato `{"g": "novo|melhor|corrigido|breve", "t": "título curto", "d": "uma ou duas frases", "a": ["admin","barbeiro","recepcao"]}`. Marcar em `a` só os perfis que usam aquilo.
- Uma novidade por dia: se já existe uma publicada hoje, acrescentar os itens nela (update do `itens`); se for outro dia, criar uma nova com `publicada = true`. Isso evita reabrir a janela várias vezes no mesmo dia.
- Itens "breve" só quando o Gabriel já decidiu fazer; não prometer o que ainda está em estudo.
- Linguagem simples, sem termo técnico, como falaria com o Nathan.
- Avisar o Gabriel em uma linha o que foi lançado na tela. Só o conteúdo muda, não o código: é um insert/update na tabela.
- A contagem das 3 vezes é por usuário (`novidades_vistas`). Publicar uma novidade nova faz a janela voltar para todos.
