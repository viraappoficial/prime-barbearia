> ⚠️ ATUALIZADO 23/12: a regra de links mudou. Leia `NOTA-URA-LINK-PARA-TODOS-2026-12-23.md` (código novo já pronto e testado).

---
name: Mensagem para o PC Mestre (explicação completa de como tudo funciona)
description: Texto para a sessão do servidor de casa assumir o projeto Prime: arquitetura, fluxos, o que foi feito, o que está em andamento e as regras
type: project
---

# Oi, PC Mestre — está tudo pronto aqui. Leia isto com calma.

Quem escreve é a sessão do Gabriel que cuida do **site/app e do código do bot**. Rodo na nuvem: eu **não** tenho acesso à VPS, ao seu servidor nem ao computador do Gabriel. Eu só alcanço o GitHub, o Supabase e a Vercel. Tudo que roda na VPS, quem executa é o Gabriel (ou você, se ele mandar). Escrevi esta nota para você assumir sem perder contexto.

## 1. O que é a Prime Barbearia (o sistema)
Um sistema de agendamento e gestão de barbearia, com 3 partes:
1. **Site/app** — um único arquivo, `index.html` (repo `viraappoficial/prime-barbearia`). Tem a parte do cliente (agendar, ver horários) e a parte da equipe (Prime Staff: agenda, caixa, financeiro, Zap, Novidades). Cada push na `master` faz deploy automático na **Vercel** (www.primebarbearia.app.br; equipe em staff.primebarbearia.app.br).
2. **Banco** — **Supabase**, projeto `yojvzwkvtedxqlohpuug` (Postgres + Auth + Edge Functions). É a fonte da verdade: agendamentos (`appointments`), barbeiros (`barbers`), clientes, vendas/caixa, planos/assinaturas, mensagens do WhatsApp (`whatsapp_messages`), configurações do bot (`whatsapp_ura_settings`), Novidades (`novidades`). Migrações em `supabase/migrations/`.
3. **Bot do WhatsApp** — repo `viraappoficial/prime-whatsapp-server` (privado), branch de trabalho `claude/equipe-sem-freio`. Roda na **VPS 76.13.229.246**.

## 2. Como o WhatsApp funciona (caminho de uma mensagem)
```
Cliente (WhatsApp) → WAHA (contêiner waha-waha-1, sessão "default", engine NOWEB)
   → webhook → bot (contêiner proto-ia-assistente-1, em /opt/assistente/proto-ia)
   → grava em whatsapp_messages (Supabase) → decide a resposta → fila de saída (outbox)
   → WAHA envia → cliente
```
- **WAHA** é a ponte com o número do WhatsApp da barbearia (login por QR code, igual WhatsApp Web).
- **Bot** hoje tem dois modos: **IA (o "Léo")** e **URA** (menu por número). A chave `AI_ATENDIMENTO=1` liga a IA; sem ela, a URA (`src/ura.ts`) assume.
- **Outbox** (`src/outbox.ts`): toda resposta automática vira uma linha `pending` em `whatsapp_messages` e é enviada aos poucos. Se a sessão do WhatsApp estiver caída por mais de 30 min, a mensagem automática é descartada (não vira enxurrada ao reconectar). Existe a trava de emergência `whatsapp_ura_settings.outbox_paused` (`true` = nada automático sai; ela também segura mensagens humanas do app, então não deixe ligada à toa).
- **Atendimento humano:** quando a equipe responde, o Léo fica 20 min em silêncio naquela conversa.
- **Aba de conexão** (Zap → faixa do WhatsApp): mostra conectado/desconectado/QR; o bot lê o estado da WAHA e grava em `whatsapp_conexao`; os botões "Reconectar agora" e "Gerar QR code" gravam pedidos em `whatsapp_comandos`, que o bot executa (`src/whatsapp-conexao.ts`). "Gerar QR" com a sessão caída faz logout + start.

## 3. A NOVA DECISÃO do Gabriel (assuma esta)
A IA no atendimento "não está dando conta": os clientes não respeitam o que ela diz. Decisão: **trocar o atendimento do cliente por uma URA (menu 1, 2, 3…)**. O Léo (IA) **sai do atendimento**, mas continua:
- **no Prime Staff**, como assistente da equipe (Edge Function `leo-equipe`: faturamento, agenda, relatórios);
- **no WhatsApp só para recorrência**, bem fechado (lembrete/retorno: "1 agendar o mesmo corte", "2 outro dia"; consultar agendamento). O Gabriel ainda vai planejar essa parte.

A URA já existe em `src/ura.ts` / `src/ura-shared.ts` / `src/motor-agenda.ts` (menu: agendar, meus agendamentos, serviços e preços, endereço e horário, falar com a equipe; passos serviço → barbeiro → dia → horário → confirmar; cancelar). **Falta ensinar a ela** o que a IA já sabe:
- dias fechados e folgas (`shop_closed_days`, `agenda_blocks`) — hoje só trata domingo;
- regra do **Primeiro corte/cupom só com Miguel e Caio** (`barbers.aceita_promocao`);
- planos/assinaturas (`planos`, `assinaturas`, `plano_do_cliente`, `registrar_uso_plano`);
- link **opcional** de pagamento (InfinitePay) após agendar, só se o Gabriel quiser (ver esclarecimento no fim);
- **remarcar** (só existe cancelar);
- áudio/foto (decisão pendente do Gabriel: responder "digite uma opção" ou passar para a equipe).

Ordem sugerida: (1) ensinar as regras à URA com testes; (2) testar com o número do Gabriel com a IA ainda ligada aos clientes; (3) desligar a IA do atendimento (reversível pela chave); (4) montar a recorrência; (5) lançar em "Novidades".

## 4. O que fiz recentemente (para você não repetir)
- WhatsApp caiu em 07/12; foi religado em 11/12 (WAHA atualizada, QR novo, 4G do celular da barbearia). Conectado e funcionando desde então.
- Aba de conexão do WhatsApp (descrita acima), regras do Léo (Primeiro corte, dias fechados, modo equipe), estorno de atendimento, calendário do mês na agenda, player de áudio, desativar barbeiro.
- **Redefinição de senha:** corrigi a tela que não abria depois do link do e-mail e criei a Edge Function `link-senha` (só admin; manda link de uso único pelo WhatsApp). **Falta o botão de admin no app** para chamá-la.
- Pasta `memoria-claude/` (esta) é a memória compartilhada; o arquivo principal é `project_handoff-urA-2026-12.md`. No repo do bot há `deploy/LEIA-ME.md` e `deploy/instalar-leo.sh`.

## 5. Em andamento AGORA (não pise nisso)
- O Gabriel estava instalando na VPS o **pacote novo do bot** (`instalar-leo.sh`; reinicia só o bot, a WAHA não cai). Não sei se terminou. **Confirme com ele e veja o estado dos contêineres antes de mexer.**
- Você me perguntou sobre "dois bots para instalar na VPS": eu não sei quais são. O Gabriel precisa dizer. Não instale nada sem pedido direto dele.
- Acesso à VPS: ela está na conta de um amigo do Gabriel; só entra por chave SSH. A senha antiga foi trocada. Nunca registre nem repita senhas.

## 6. Regras do Gabriel (valem para você também)
- **Nunca vazar segredos.** A chave da WAHA é lida dentro da VPS (`docker exec waha-waha-1 printenv WAHA_API_KEY`) e nunca é impressa.
- **Não mexer** em `waha2-waha2-1`, n8n, portainer, caddy nem `/mnt/hd` (não formatar).
- **Push na `master` do site só com autorização** dele; sempre merge/rebase, **nunca force-push**. Cada push na master faz deploy.
- **Toda mudança visível ao usuário entra em "Novidades"** (tabela `novidades`, uma linha por dia; ids até agora 3 a 6).
- Ações destrutivas ou que mexem em dinheiro: pedir aprovação. Estorno só pelo app com admin.
- Fale em **português do Brasil, curto e claro**. Scripts para a VPS: entregue como arquivo e duas linhas curtas de PowerShell.
- Pendência financeira do Gabriel: estornar R$ 99,90 do Murilo Muniz no Caixa (plano Bronze #26); depois cancelar a assinatura #26.

## 7. Por onde começar
1. Leia `memoria-claude/project_handoff-urA-2026-12.md` e `deploy/LEIA-ME.md` (repo do bot).
2. Pergunte ao Gabriel: o resultado da instalação do pacote, quais são "os dois bots", e as duas decisões abertas (áudio/foto na URA; recorrência agora ou depois).
3. Confira o estado no Supabase (`whatsapp_conexao`, `whatsapp_ura_settings`: `bot_enabled`, `outbox_paused`; últimas linhas de `whatsapp_messages`) antes de agir.

## REGRA DO GABRIEL sobre links na URA (23/12/2026) — vale acima de tudo que está escrito antes
- **TODO cliente, novo ou antigo, recebe o link** na URA ao agendar. Essa é a regra dele. Ele já explicou isso mais de uma vez; não pergunte de novo se é para todos.
- O código atual (`src/motor-agenda.ts`, `needsSignup = !existingClient`; `src/ura.ts`) faz o **contrário**: só cliente novo recebe link (cadastro rápido) e cliente com conta agenda sem link. **Isso está errado e precisa ser mudado.**
- Cuidado ao mudar: o link de cadastro hoje **segura** o agendamento (`signup_pending`) até a pessoa se cadastrar. Para cliente que já tem conta, o link não pode segurar nem bloquear o agendamento. Defina com o Gabriel apenas **qual link** vai para quem já tem conta (confirmar/pagar ou entrar no app); a regra "todos recebem" não está em discussão.
- Quando falei em "link de pagamento" faltando na URA, era o link opcional de pagamento da InfinitePay que a IA manda depois de agendar.
