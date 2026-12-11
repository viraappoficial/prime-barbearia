-- Conexão do WhatsApp dentro do app: status ao vivo + QR code para reconectar.
-- O app (navegador) não alcança a WAHA (fica na VPS, atrás de chave). Quem faz a ponte é o servidor do bot, que tem acesso aos dois lados:
--   • a cada ciclo grava em whatsapp_conexao o estado da sessão (WORKING, FAILED, SCAN_QR_CODE...) e, quando está esperando leitura, o QR code;
--   • lê whatsapp_comandos (pedidos feitos no app: "reiniciar" a sessão ou "qr") e executa na WAHA.
-- Segurança: as tabelas não têm acesso direto (só service_role, o bot). O app usa duas funções:
--   whatsapp_conexao_ver()   — qualquer pessoa da equipe vê o status; o QR só vai para admin e recepção (quem lê o QR liga o WhatsApp dele ao sistema).
--   whatsapp_conexao_pedir() — só admin e recepção pedem reiniciar / gerar QR (no máximo um pedido igual a cada 20 s).
-- Rollback: drop function public.whatsapp_conexao_ver(); drop function public.whatsapp_conexao_pedir(text);
--           drop table public.whatsapp_comandos; drop table public.whatsapp_conexao;
create table if not exists public.whatsapp_conexao (
  id integer primary key default 1 check (id = 1),                       -- uma linha só
  status text not null default 'DESCONHECIDO',                           -- WORKING | SCAN_QR_CODE | FAILED | STOPPED | STARTING | INACESSIVEL | DESCONHECIDO
  detalhe jsonb,                                                         -- { numero, nome } quando conectado
  qr_data text,                                                          -- imagem do QR (data URL) enquanto espera a leitura
  qr_em timestamptz,
  status_desde timestamptz not null default now(),                       -- desde quando está nesse status
  atualizado_em timestamptz not null default now()                       -- batimento do servidor: se parar de mudar, o servidor está fora
);
insert into public.whatsapp_conexao (id) values (1) on conflict do nothing;

create table if not exists public.whatsapp_comandos (
  id bigint generated always as identity primary key,
  comando text not null check (comando in ('reiniciar', 'qr')),
  pedido_por uuid,
  status text not null default 'pendente' check (status in ('pendente', 'feito', 'erro')),
  resultado text,
  criado_em timestamptz not null default now(),
  feito_em timestamptz
);
create index if not exists whatsapp_comandos_pend_idx on public.whatsapp_comandos (status, id);

alter table public.whatsapp_conexao enable row level security;
alter table public.whatsapp_comandos enable row level security;
revoke all on public.whatsapp_conexao, public.whatsapp_comandos from public, anon, authenticated;

create or replace function public.whatsapp_conexao_ver()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r public.whatsapp_conexao%rowtype; v_role text; v_pode boolean;
begin
  select b.role into v_role from public.barbers b where b.id = auth.uid();
  if v_role is null or v_role = 'inativo' then raise exception 'NOT_ALLOWED' using errcode = 'P0001'; end if;
  v_pode := v_role in ('admin', 'vendas');
  select * into r from public.whatsapp_conexao where id = 1;
  return jsonb_build_object(
    'status', r.status, 'detalhe', r.detalhe, 'status_desde', r.status_desde, 'atualizado_em', r.atualizado_em,
    'servidor_vivo', r.atualizado_em > now() - interval '3 minutes',
    'pode_reconectar', v_pode,
    'qr_data', case when v_pode and r.status = 'SCAN_QR_CODE' then r.qr_data end,
    'qr_em', case when v_pode and r.status = 'SCAN_QR_CODE' then r.qr_em end,
    'pedido_pendente', exists (select 1 from public.whatsapp_comandos c where c.status = 'pendente' and c.criado_em > now() - interval '3 minutes'));
end $$;
revoke all on function public.whatsapp_conexao_ver() from public, anon;
grant execute on function public.whatsapp_conexao_ver() to authenticated;

create or replace function public.whatsapp_conexao_pedir(p_cmd text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_role text; v_id bigint;
begin
  select b.role into v_role from public.barbers b where b.id = auth.uid();
  if v_role is null or v_role not in ('admin', 'vendas') then raise exception 'NOT_ALLOWED' using errcode = 'P0001'; end if;
  if p_cmd not in ('reiniciar', 'qr') then raise exception 'BAD_CMD' using errcode = 'P0001'; end if;
  select id into v_id from public.whatsapp_comandos where comando = p_cmd and status = 'pendente' and criado_em > now() - interval '20 seconds' order by id desc limit 1;
  if v_id is null then
    insert into public.whatsapp_comandos (comando, pedido_por) values (p_cmd, auth.uid()) returning id into v_id;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;
revoke all on function public.whatsapp_conexao_pedir(text) from public, anon;
grant execute on function public.whatsapp_conexao_pedir(text) to authenticated;
