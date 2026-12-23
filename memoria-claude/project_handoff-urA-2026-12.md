---
name: Handoff Prime — URA, Léo, WhatsApp, senha (dez/2026)
description: Estado do projeto em 23/12/2026: regras do Gabriel, infra, o que foi feito, pendências e a nova direção (trocar a IA do atendimento por URA)
type: project
---

# Handoff — Prime Barbearia (cole isto no início do chat novo)

Você vai assumir o projeto **Prime Barbearia** com o Gabriel (dono). Fale com ele em **português do Brasil, curto e claro**. Ele cola pouca coisa e não gosta de blocos longos de SSH.

## Regras fixas do Gabriel
- **Nunca vazar segredos.** Chaves ele digita com `read -rs`. A chave da WAHA é lida dentro da VPS (`docker exec waha-waha-1 printenv WAHA_API_KEY`) e nunca é impressa.
- **Não mexer** em `waha2-waha2-1` nem em outros contêineres da VPS. **Não formatar** `/mnt/hd`.
- **Push na `master` do site só com autorização** (nesta sessão ele autorizou; sempre merge/rebase, **nunca force-push**). Cada push na master do site faz deploy na Vercel.
- **Toda mudança visível ao usuário entra em "Novidades"** (tabela `public.novidades`, uma linha por dia: `data`, `titulo`, `resumo`, `publicada`, `itens` jsonb `{a,d,g,t}`; ids até agora: 3=02/12, 4=03/12, 5=04/12, 6=11/12).
- Ações destrutivas ou que mexem em dinheiro: pedir aprovação. Estorno só pelo app, com login de admin. Não negar/forçar aprovação de admin.
- Ele quer scripts entregues como arquivo (SendUserFile) e **duas linhas curtas de PowerShell**, uma de cada vez:
  `scp "$env:USERPROFILE\Downloads\<arq>" root@76.13.229.246:~/` e depois `ssh root@76.13.229.246 "bash ~/<script>.sh"`.
  (`$(...)` ou `grep` dentro da string do ssh no PowerShell roda local e quebra.)
- Se ele negar uma chamada, não repetir igual.

## Infra
- **Site/app** (arquivo único): `/home/user/prime-barbearia/index.html` — https://www.primebarbearia.app.br (staff: staff.primebarbearia.app.br). Vercel faz deploy a cada push na `master`. Branch de trabalho: `claude/opa-boa-noite-il506k`. Remotes `gabrielparcel-byte/prime-barbearia` e `viraappoficial/prime-barbearia` ("repository moved" é normal).
- **Supabase** projeto `yojvzwkvtedxqlohpuug`. Migrações em `supabase/migrations/` (aplicadas via MCP `apply_migration`). `execute_sql` só devolve o último comando. Fuso: BRT (UTC-3).
- **Bot do WhatsApp**: repo `viraappoficial/prime-whatsapp-server` (privado), branch `claude/equipe-sem-freio`. Roda na **VPS 76.13.229.246** em `/opt/assistente` (compose do bot em `/opt/assistente/proto-ia`, WAHA em `/opt/assistente/proto-ia/waha`), contêineres `waha-waha-1` (WAHA, imagem `devlikeapro/waha:noweb`, sessão `default`) e `proto-ia-assistente-1` (bot/Léo). Pacote: `tar` do repo sem node_modules/.git → `instalar-leo.sh` (backup, extrai, `docker compose up -d --build --force-recreate`). Testes do bot: `npm test` (~205 passando).
- **Edge Functions** (Supabase): `leo-equipe` (Léo da equipe, JWT), `criar-pix`, `criar-pagamento-plano`, `aviso-*`, `send-push`, `whatsapp-meta-webhook`, e a nova **`link-senha`** (ver abaixo).

## O que foi feito (resumo, mais recente por último)
- **Léo no WhatsApp**: "modo equipe"; Primeiro corte/cupom **só com Miguel e Caio** (`barbers.aceita_promocao`, trigger `appointments_promo_guard`, regra no site, staff e bot); dias fechados (`shop_closed_days`: 25/12 e 01/01) e bloqueios de agenda (24 e 31/12 a partir das 16h; folga 25/12 e 01/01 para os 3 barbeiros); mídia enviada pelo celular; dedupe/exclusão ("apagar para todos" acha o id do WhatsApp); `contextoAnterior` para retomar conversa; auditoria e treino (porteiro anti-spam, resumo recusa nome genérico de serviço, `pelo_plano` pula link de pagamento).
- **Site/app**: botão "Remover" de barbeiro agora **desativa** (RPC `barbers_desativar`); "＋ Agendar" com data livre; calendário do mês na Agenda ("Ver mês"); botão **"↩ Estornar"** em atendimento finalizado (RPC `atendimento_estornar`); player de áudio estilo WhatsApp no Zap; Zap não re-renderiza a cada 3s.
- **Relatórios** em PDF dos dias 02/12 e 03/12 (faturamento, atendimentos, custo de IA, previsão).
- **Aba de conexão do WhatsApp** (Zap → faixa de status): mostra conectado/desconectado/aguardando QR/reconectando; botões "Reconectar agora" e "Gerar QR code" (só admin/vendas); QR aparece no app. Tabelas `whatsapp_conexao` e `whatsapp_comandos`; RPCs `whatsapp_conexao_ver` e `whatsapp_conexao_pedir`; no bot `src/whatsapp-conexao.ts` (ciclo a cada poucos segundos, não reinicia de novo enquanto STARTING < 4 min, comando `qr` com sessão caída agora faz **logout + start**). A mensagem "Pedindo o QR code…" some quando o QR chega.
- **Queda do WhatsApp (07/12 19:37 → 11/12)**: login falhava ("Connection Failure"). Resolvido atualizando a imagem da WAHA (`docker compose pull` + recreate só da `waha-waha-1`), `novo-qr.sh` (logout+start) e lendo o QR com o 4G do celular da barbearia. Conectado e com `bot_enabled=true`; a trava `outbox_paused` foi ligada durante a reconexão e **desligada** depois (ela também segurava mensagens humanas enviadas pelo app). Mensagens automáticas com mais de 30 min de espera com a sessão caída são descartadas por regra do bot.
- **Redefinição de senha**: o link do e-mail logava mas a tela "Defina sua nova senha" não abria (o app recarrega na 1ª visita e perdia o evento `PASSWORD_RECOVERY`; Hotmail ainda pode "queimar" o link ao escanear). Corrigido no site (flag `prime_recovery` na sessão, aviso claro de link expirado). Criada a Edge Function **`link-senha`** (JWT; só admin; gera link de recuperação de uso único para **um** e-mail e coloca a mensagem na fila do WhatsApp da pessoa). **Falta o botão de admin no app** para chamá-la; o caso que originou isso foi o cliente Elberty (login `elberty_barreto@hotmail.com`, chat `5514996942725@c.us`).

## Pendências conhecidas
- Botão de admin "Enviar link de senha pelo WhatsApp" (usa `link-senha`).
- Instalar na VPS o pacote novo do bot (`instalar-leo.sh`; reinicia só o bot, não a WAHA).
- **Estorno do Murilo Muniz**: plano Bronze #26 (R$ 99,90) vendido como dinheiro em 03/12 e não recebido (venda 373, pagamento 319, caixa 40). Gabriel precisa **Estornar venda no Caixa com login de admin**; depois cancelar a `assinaturas` #26 (o estorno não desfaz o plano). O corte de 24/12 está no nome "Matheus" (#623) de propósito; 31/12 é o #687.
- Venda de R$ 45 "José ran" datada 04/12 (provável data errada) e dois agendamentos passados (02/12 e 03/12, R$ 174,90) ainda abertos.
- O Léo entendeu "limpeza na loja" como limpeza de pele (cliente "Gil_", 11/12); nome com "_" aparece cru. Léo respondeu "já avisei a equipe" no pedido de senha do Elberty em vez de resolver.
- Ideias ainda não confirmadas: transcrição de áudio, prompt caching para reduzir custo, UI para cadastrar dias fechados, telas da "Memória do Léo", PR de `claude/equipe-sem-freio` para a master do bot.

## NOVA DIREÇÃO (o que o Gabriel quer agora) — assuma isto
A IA no atendimento "não está dando conta": os clientes não respeitam o que ela fala. Decisão: **trocar o atendimento do WhatsApp por uma URA/bot de menu numerado (1, 2, 3…)** e **tirar o Léo (IA) do atendimento**, mantendo-o:
1. **No Prime Staff** como assistente da equipe (já existe: Edge Function `leo-equipe`).
2. **No WhatsApp só para recorrência**, bem fechado (lembrete/retorno do cliente com opções "1 agendar o mesmo corte", "2 outro dia"; consulta de agendamento). Ele ainda vai planejar esta parte.

**Já existe uma URA pronta** no bot: `src/ura.ts` (+ `src/ura-shared.ts`, `src/motor-agenda.ts`), tabelas `whatsapp_ura_sessions` e `whatsapp_ura_settings` (textos do menu editáveis), passos `menu/svc/barber/day/day_custom/time/confirm/view_appts/cancel_confirm/human`. Hoje ela fica por baixo da IA: a chave é `AI_ATENDIMENTO=1` (`config.aiEnabled`); sem ela a URA assume. Menu atual: agendar, meus agendamentos, serviços e preços, endereço e horário, falar com a equipe.

**O que a URA ainda NÃO sabe e a IA sabe** (fazer antes de desligar a IA):
- dias fechados/folgas (`shop_closed_days`, `agenda_blocks`) — hoje só trata domingo;
- regra do Primeiro corte/cupom só com Miguel e Caio (`aceita_promocao`);
- planos/assinaturas (`planos`, `assinaturas`, `plano_do_cliente`, `registrar_uso_plano`);
- link **opcional** de pagamento (InfinitePay) após agendar, só se o Gabriel quiser (ver esclarecimento no fim);
- **remarcar** (só existe cancelar);
- áudio/foto (precisa de resposta padrão ou encaminhar para a equipe — decisão pendente do Gabriel).

**Plano sugerido:** (1) ensinar à URA as regras acima, com testes; (2) testar com o número do Gabriel com a IA ainda ligada para os clientes; (3) desligar a IA do atendimento (reversível pela chave); (4) montar a recorrência; (5) registrar em "Novidades". Perguntas em aberto para ele: o que fazer com áudio/foto, e se a recorrência entra agora ou depois da URA estar redonda.

## Como começar
1. Leia `/home/user/prime-barbearia/memoria-claude/` e as skills `prime-contexto`, `prime-financeiro`, `prime-design`, `prime-design-evolucao`.
2. Clone/atualize o repo do bot (`viraappoficial/prime-whatsapp-server`, branch `claude/equipe-sem-freio`) e leia `src/ura.ts`, `src/ura-shared.ts`, `src/motor-agenda.ts`, `src/server.ts`, `proto-ia/servidor.ts`.
3. Confirme o estado atual no banco antes de agir (conexão `whatsapp_conexao`, `whatsapp_ura_settings`: `bot_enabled`, `outbox_paused`; mensagens recentes em `whatsapp_messages`). Datas e fatos acima valem até ~17/12/2026.

## Atualização de 23/12/2026
- Acesso SSH à VPS (76.13.229.246): a VPS está na conta de um amigo do Gabriel. A senha antiga de root foi trocada. O PC do Gabriel autorizou uma chave nova (ed25519). Nunca registrar senhas aqui.
- O Gabriel estava rodando `instalar-leo.sh` (pacote novo do bot) na VPS; confirmar o resultado antes de mexer lá.
- Risco: o bot e a WAHA rodam em máquina fora da conta do Gabriel; planejar migração para o home server ou VPS própria.
- Caso a investigar: cliente (final 499960680) escreveu em 22/12 às 10:24 pedindo horário 15h45 e não há resposta nas mensagens; e dois lançamentos duplicados do Juan Bezerra às 10:33 (agendamentos #907 e #908) para conferir.
- Outra sessão Claude (servidor de casa) perguntou sobre instalar "dois bots" na VPS; o Gabriel ainda não disse quais são. Não agir sem pedido direto dele.

## REGRA DO GABRIEL sobre links na URA (23/12/2026) — vale acima de tudo que está escrito antes
- **TODO cliente, novo ou antigo, recebe o link** na URA ao agendar. Essa é a regra dele. Ele já explicou isso mais de uma vez; não pergunte de novo se é para todos.
- O código atual (`src/motor-agenda.ts`, `needsSignup = !existingClient`; `src/ura.ts`) faz o **contrário**: só cliente novo recebe link (cadastro rápido) e cliente com conta agenda sem link. **Isso está errado e precisa ser mudado.**
- Cuidado ao mudar: o link de cadastro hoje **segura** o agendamento (`signup_pending`) até a pessoa se cadastrar. Para cliente que já tem conta, o link não pode segurar nem bloquear o agendamento. Defina com o Gabriel apenas **qual link** vai para quem já tem conta (confirmar/pagar ou entrar no app); a regra "todos recebem" não está em discussão.
- Quando falei em "link de pagamento" faltando na URA, era o link opcional de pagamento da InfinitePay que a IA manda depois de agendar.
