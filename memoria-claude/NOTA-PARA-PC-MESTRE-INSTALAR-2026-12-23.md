# NOTA PARA O PC MESTRE (23/12/2026) — REVISAR, TESTAR E INSTALAR

Escrita pelo Claude da nuvem (sessão do site). **Esta nota é a versão atual e substitui as outras sobre URA/link.** Sem segredos. Se algo aqui conflitar com notas antigas (`MENSAGEM-PARA-PC-MESTRE.md`, `project_handoff-urA-2026-12.md`), vale esta.

## O que o Gabriel decidiu (dito por ele)
1. **Agendamento é SÓ pelo link do site** — cliente novo e antigo. O bot NÃO agenda mais pelo chat.
2. Fluxo: cliente manda "oi/bom dia" → menu numerado → opção **1** = recebe o link do site (`PRIME_SITE_ORIGIN/?agendar`) → agenda no site → o bot reconhece o agendamento novo e manda "Recebemos seu agendamento ✅" → depois o barbeiro confirma e sai o aviso de confirmação que já existia. Opções 2 (ver meus agendamentos), cancelar etc. continuam no chat.
3. Cliente que entra com **Google** muitas vezes não tem telefone: o site **obriga** completar o telefone (tela "Falta o telefone") antes de usar o app/agendar. O telefone é o que permite o bot avisar.
4. Conta antiga com o mesmo e-mail do Google **permanece** (histórico preservado). VERIFICADO no banco: o Supabase liga o Google à conta existente (a conta do dono criada por e-mail em 14/07 ganhou a identidade Google em 22/12 mantendo cadastro e 6 agendamentos).
5. **Léo DESLIGADO no WhatsApp** (cliente é atendido pela URA por menu). O **Léo assistente dentro do Prime Staff continua** (Edge Function `leo-equipe`; não passa pelo bot). Mais tarde pode voltar só para recorrência — não agora.

## O que foi feito (todo código testado: bot 210 testes, proto-ia 158)
Repo do bot `prime-whatsapp-server`, branch `claude/equipe-sem-freio`:
- `src/ura.ts`: opção "agendar" responde `agendar_link_message` (whatsapp_ura_settings, `{link}`). `agendar_modo=chat` religa o fluxo antigo (só os testes antigos usam).
- `src/agendamento-site.ts` (NOVO) + `src/server.ts`: a cada 30 s acha agendamentos criados nos últimos 15 min com `wa_ack_at` nulo e que não estão `signup_pending`, pega o telefone (`client_phone` ou `clients.phone`) e enfileira `site_booking_ack_message`. Uma vez por agendamento. Desliga com `site_booking_ack_enabled=false`.
- `proto-ia/docker-compose.yml`: `AI_ATENDIMENTO` agora tem padrão **0** (antes 1) → Léo fora do WhatsApp.
- `deploy/instalar-leo.sh`: além de instalar, troca `AI_ATENDIMENTO=1` por `0` no `.env` (com backup) e confere no fim se o Léo está desligado e se os arquivos novos estão no contêiner.
- Mudança anterior (link também no fluxo de chat) em `src/motor-agenda.ts` e `proto-ia/agenda-real.ts`: só vale com `agendar_modo=chat`.
- Testes novos: `test/agendar-link.test.ts` (+ ajustes em `ura.test.ts`, `signup-link.test.ts`, `meta.test.ts`, `proto-ia/test/agenda-real.test.ts`).

Banco (Supabase `yojvzwkvtedxqlohpuug`) — **JÁ APLICADO, não reaplicar**:
- `appointments.wa_ack_at` (todos os agendamentos existentes foram marcados como já avisados, para não disparar nada velho); settings `agendar_link_message` e `site_booking_ack_message`.
- `signup_link_confirm` salva o telefone do link e bloqueia link de outra conta (caminho secundário).

Site (já em master/Vercel) — `index.html`: `caEnter()` volta para a tela do telefone se a conta não tem número (não dá para pular); Google/telefone via link; Novidades id 8.

## PEDIDO AO PC MESTRE
1. **Releia o código** antes de instalar: `git diff 9f6d7d8..HEAD` na branch `claude/equipe-sem-freio` (principalmente `src/ura.ts`, `src/agendamento-site.ts`, `src/server.ts`, `proto-ia/docker-compose.yml`, `deploy/instalar-leo.sh`) e no site `index.html` (`caEnter`, `primeFoneDoLink`, bloco `?cadastro`). Procure: mensagem duplicada, disparo em massa de agendamentos antigos, telefone vazio, loop na tela do telefone. Se achar erro, corrija e rode os testes.
2. `git pull`; `npm test` (esperado 210 passando) e `cd proto-ia && npm test` (158).
3. **Instalar**: `bash ~/instalar-leo.sh` (pacote `bot-atual.tgz` em `~`; o script faz backup, desliga o Léo do WhatsApp, reconstrói só `proto-ia-assistente-1`). O resultado final deve dizer INSTALADO e "Léo desligado no WhatsApp".
4. **NÃO mexer** em `waha-waha-1` (WhatsApp conectado), waha2, n8n, portainer, caddy, `/mnt/hd`. Não formatar nada.
5. Conferir que a fila de saída (`outbox_paused`) está desligada e que nenhuma mensagem velha vai sair (a fila deve estar vazia).
6. **Teste real (com o celular do Gabriel):** (a) "oi" → menu; (b) "1" → chega o link `.../?agendar`; (c) agendar pelo site → em ~30 s chega "Recebemos seu agendamento"; (d) entrar no site com uma conta Google nova → tela do telefone aparece e não dá pra pular; (e) "2" mostra os agendamentos; (f) o Léo NÃO responde mais cliente no WhatsApp; (g) o Léo do Prime Staff ainda responde.
7. Reportar ao Gabriel o que passou/falhou. Se algo falhar: restaurar com a linha de volta que o próprio script imprime.

## Limitações conhecidas
- Telefone digitado não é verificado (qualquer número com 10+ dígitos passa). Melhoria futura: código por WhatsApp.
- URA ainda sem: dias fechados, regra do Primeiro corte/promo, planos, remarcar, áudio/foto. Léo de recorrência no WhatsApp: a planejar.
- Pendências do site não ligadas a isto: botão admin "Enviar link de senha pelo WhatsApp" (função `link-senha` já existe), estorno Murilo, duplicados #907/#908.

---
## ATUALIZAÇÃO 23/12 (tarde) — feito direto no banco, NADA para instalar
1. **Cardápio de cortes:** desativados (`services.active=false`, nada apagado, histórico intacto) todos os combos (ids 9–13) e os cortes Social (1) e Raspado (3). Ficam ativos: **Corte Degradê R$45 (id 2)**, **Corte Infantil R$35 (id 4)**, mais Acabamento, Barba Express, Barbaterapia, Sobrancelha, tratamentos e o "Primeiro corte" (id 22, promo — decisão do Gabriel pendente se sai também). Para voltar um serviço: `update services set active=true where id=…`.
2. **Atendimento:** liberados para o bot os 13 contatos que estavam "assumidos pela equipe" (`assumed_by`/`handoff_requested` limpos). A equipe pode assumir de novo pelo botão no Prime Staff.
3. **Nomes trocados no Zap (em análise, sem mudança ainda):** o nome exibido vem de `whatsapp_contacts.wa_name` (nome de perfil que o cliente escolheu no WhatsApp, ex.: "F", ".", "v", emojis), gravado a cada mensagem (`src/evolution-webhook.ts:27`, `proto-ia/chat-app.ts:70`) e sobrescrito sempre que o cliente muda o perfil. A URA também usa `wa_name` como nome do agendamento (`src/ura.ts:213`). Aguardando o Gabriel definir a regra do nome (WhatsApp vs. nome do cadastro).

## ATUALIZAÇÃO 23/12 (noite) — nomes (precisa REINSTALAR o bot)
Regra do Gabriel: **nome do cadastro do Prime primeiro; sem cadastro, o nome do WhatsApp; senão o telefone.**
- Site (já em master): `baZapTitleFor` e o título do painel do cliente no Zap usam `clients.name` antes de `wa_name`.
- Bot (branch `claude/equipe-sem-freio`): `src/motor-agenda.ts` ganhou `nomeUtil()` — nome de perfil do WhatsApp com menos de 2 letras ("F", ".", emoji) não vira nome de agendamento; teste `test/nome-util.test.ts`. 211 testes verdes.
- **PEDIDO:** `git pull`, `npm test`, rebuild com `bash ~/instalar-leo.sh` (gerar `~/bot-atual.tgz` com `git archive --format=tar.gz -o ~/bot-atual.tgz HEAD`). Mudança pequena e sem risco; não mexe em WAHA/waha2/n8n/portainer/caddy/`/mnt/hd`.

## ATUALIZAÇÃO 23/12 (madrugada) — menu sem "Falar com a equipe"
- `src/ura.ts`: tirada a opção "Falar com a equipe 🙋" do menu. Menu agora: 1 agendar, 2 ver meus agendamentos, 3 serviços e preços, 4 endereço e horário. Se o cliente digitar "atendente", ainda cai no handoff.
- Banco (já feito pelo site): serviço "Corte Degradê" virou "Corte"; Acabamento, combos e outros cortes inativos.
- Para instalar: `cd ~/prime-whatsapp-server && git pull && npm test` (211 ok) e depois `git archive --format=tar.gz -o ~/bot-atual.tgz HEAD && bash ~/instalar-leo.sh`. Não mexer em WAHA/waha2/n8n/portainer/caddy.
