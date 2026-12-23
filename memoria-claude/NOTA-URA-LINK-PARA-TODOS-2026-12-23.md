# NOTA NOVA (23/12/2026, versão 2) — URA: agendamento SÓ pelo link

**Esta versão substitui a anterior e as notas antigas.** Sem segredos aqui.

## Regra do Gabriel (definitiva)
1. Cliente manda "oi/bom dia" → bot mostra o menu numerado (1 agendar, 2 ver agendamentos, 3 …).
2. Opção **1 = manda o link do site** (`PRIME_SITE_ORIGIN/?agendar`) para TODO cliente, novo ou antigo. O bot NÃO agenda mais pelo chat.
3. O cliente agenda no site. Quando o agendamento nasce, o bot reconhece e manda "Recebemos seu agendamento ✅" no WhatsApp. Depois o barbeiro confirma e o aviso de confirmação que já existia (gatilho `appointment_confirmed_template`) sai igual.
4. Quem entra com Google costuma não ter telefone: o site OBRIGA completar o telefone antes de usar o app/agendar (tela "Falta o telefone"). O telefone é necessário para o aviso do passo 3.
5. Conta antiga com o mesmo e-mail do Google deve continuar (histórico preservado) — ver "Pendente" abaixo.

## Código (bot `prime-whatsapp-server`, branch `claude/equipe-sem-freio`; 210 testes verdes)
- `src/ura.ts`: opção "agendar" responde com `agendar_link_message` (editável em `whatsapp_ura_settings`, placeholder `{link}`). Setting `agendar_modo = chat` religa o fluxo antigo pelo chat (só usado nos testes antigos).
- `src/agendamento-site.ts` (NOVO) + `src/server.ts`: a cada 30 s acha agendamentos novos (criados nos últimos 15 min, `wa_ack_at` nulo, não `signup_pending`), pega o telefone (`client_phone` ou `clients.phone`) e enfileira `site_booking_ack_message` ({servicos} {dia} {hora}). Uma vez só por agendamento. Desliga com `site_booking_ack_enabled = false`.
- `src/motor-agenda.ts`/`proto-ia/agenda-real.ts`: mudança anterior (link pra todos no fluxo de chat) continua válida só se `agendar_modo=chat`.
- Teste novo: `test/agendar-link.test.ts`.

## Banco (JÁ APLICADO em `yojvzwkvtedxqlohpuug`)
- `appointments.wa_ack_at` (todos os existentes foram marcados como já avisados → nada velho é disparado).
- Settings `agendar_link_message` e `site_booking_ack_message`.
- `signup_link_confirm` agora salva o telefone do link e bloqueia link de outra conta (uso futuro; não é o caminho principal).

## Site (já em master) — `index.html`
- `caEnter()`: conta sem telefone volta pra tela do telefone mesmo se a pessoa fechou o app (obrigatório).
- Bootstrap do Google e modal `?cadastro=` com telefone vindo do link continuam, mas não são o caminho principal.
- Novidades id 8.

## Pendente / testar (PC Mestre + Gabriel)
- Google com e-mail de cliente ANTIGO: precisa dar a mesma conta (histórico preservado). Não confirmado: se criar usuário novo, o insert em `clients` bate no índice único de e-mail. Se acontecer, ligar "link accounts with same email" no Supabase Auth ou migrar por e-mail no bootstrap — decidir com o Gabriel.
- Telefone digitado não é verificado (possível código por WhatsApp no futuro).
- Opção 3 "cancelar" e outras seguem como estavam.

## Subir
1. `git pull` da branch; `npm test` (210) e `cd proto-ia && npm test` (158).
2. Rebuild só do `proto-ia-assistente-1` (não mexer em waha2, n8n, portainer, caddy, /mnt/hd).
3. Teste real: mandar "oi" → "1" → recebe o link; agendar no site → em até ~30 s chega "Recebemos seu agendamento"; entrar com Google sem telefone → tela do telefone aparece e não dá para pular.
