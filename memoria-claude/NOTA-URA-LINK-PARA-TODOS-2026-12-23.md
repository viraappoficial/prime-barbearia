# NOTA NOVA (23/12/2026) — URA: link para TODO cliente + Google/telefone

Substitui o que as notas antigas diziam sobre "link só pra cliente novo". Sem segredos aqui.

## Regra do Gabriel
- TODO cliente que agenda pela URA recebe o link (novo ou antigo).
- O link NUNCA segura nem bloqueia o agendamento de quem já tem conta.
- Só o agendamento de cliente NOVO fica segurado (`signup_pending=true`) até o cadastro sair.

## O que mudou (código novo, já testado: bot 206 testes, proto-ia 158, tudo verde)
Repo do bot `prime-whatsapp-server`, branch `claude/equipe-sem-freio`, commit 8f56211:
- `src/motor-agenda.ts` — `criarAgendamento` cria o link SEMPRE. `criarLinkDeCadastro(..., segurado)`: se falhar para cliente com conta, só devolve null (não há o que liberar). Resultado ganhou `segurado: boolean` (`semConta` continua existindo).
- `src/ura.ts` — mensagem por tipo: `segurado` → `signup_link_message` ("Quase lá… cadastro rápido"); com conta → novo `existing_link_message` ("Prontinho! ✅ … para ver, remarcar ou cancelar entre aqui: {link}"). Texto editável em `whatsapp_ura_settings` (chave `existing_link_message`; placeholders {link} {servicos} {dia} {hora}).
- `proto-ia/agenda-real.ts` — mesmo comportamento no caminho da IA.
- Testes: `test/signup-link.test.ts`, `proto-ia/test/agenda-real.test.ts`.

## Banco (JÁ APLICADO no Supabase `yojvzwkvtedxqlohpuug`; arquivo em `supabase/migrations/20261223000000_*.sql` só documenta)
`signup_link_confirm(p_token)`:
- guarda o telefone do link em `clients.phone` se a conta ainda não tem (tira o 55, põe o 9 se vier sem);
- se o agendamento já é de outra conta (`client_id` diferente de `auth.uid()`), responde `other_account` (ninguém rouba horário por link).

## Site (já em master / Vercel) — `index.html`
- `primeFoneDoLink()`: no 1º login com Google vindo do link, o telefone sai do link (`signup_link_info`) e a tela "Falta o telefone" não aparece. Conta antiga sem telefone também é preenchida.
- Modal `?cadastro=`: se já está logado, confirma em 1 toque (`confirmaLogado`); botão "Continuar com o Google"; card para `other_account`.
- Novidades id=8 (23/12).

## Google + e-mail antigo (pergunta do Gabriel)
- `clients` tem índice único em `email` (`clients_email_key`). Conta Google com o MESMO e-mail de conta antiga: depende do Supabase juntar as identidades (provider) — NÃO confirmado neste projeto. Se NÃO juntar, o Google cria um usuário novo e o insert em `clients` bate no índice único → o cliente cai na tela de telefone sem conta ligada.
- TESTAR (PC Mestre / Gabriel): entrar com Google usando o e-mail de um cliente antigo de teste. Esperado: mesma conta, histórico preservado. Se criar usuário novo: ligar "Link accounts with same email" (Auth › Settings) ou tratar no bootstrap (achar `clients` por e-mail e migrar o id) — decidir com o Gabriel antes.
- Telefone digitado à mão continua sem verificação; o do link é confiável (veio por WhatsApp). Possível melhoria: código por WhatsApp.

## Como testar e subir ("meter marcha")
1. `cd /opt/assistente` (ou onde está o repo) → `git pull` da branch `claude/equipe-sem-freio`; `npm test` (esperado 206) e `cd proto-ia && npm test` (158).
2. Subir o bot com o `deploy/instalar-leo.sh` / rebuild do container `proto-ia-assistente-1` (só ele; NÃO mexer em waha2, n8n, portainer, caddy, /mnt/hd).
3. Teste real: (a) número sem conta agenda pela URA → recebe "Quase lá" + link, horário segurado; (b) número COM conta agenda → recebe "Prontinho" + link, horário NÃO segurado; (c) abrir o link (a) com Google → telefone preenchido, sem tela de telefone, confirma; (d) abrir o link (b) logado → confirma em 1 toque; (e) abrir o link de outra conta → "link é de outra conta".
4. Regras fixas: nada de segredo em chat/arquivo; não force-push; estorno só pelo app.
