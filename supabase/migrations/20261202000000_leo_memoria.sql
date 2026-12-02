-- Memória do Léo: (1) ficha viva de cada cliente (fatos que ele mesmo contou, jeito de falar) e (2) biblioteca de
-- gírias/expressões e respostas que o Admin APROVA antes de valerem. Só o bot (service_role) lê e grava direto; a equipe usa as funções abaixo.
-- A chave da ficha são os 8 últimos dígitos do telefone (casa com/sem o 9 e com/sem o 55).
-- Rollback: drop function public.leo_*; drop table public.leo_aprendizado; drop table public.leo_memoria;

create table if not exists public.leo_memoria (
  fone8 text primary key,
  nome text,
  resumo text not null default '',
  fatos jsonb not null default '[]'::jsonb,
  jeito text,
  editado_por_humano boolean not null default false,
  atualizado_em timestamptz not null default now()
);
alter table public.leo_memoria enable row level security;

create table if not exists public.leo_aprendizado (
  id bigserial primary key,
  tipo text not null default 'giria' check (tipo in ('giria','pergunta','regra','resposta')),
  gatilho text not null,
  significado text not null,
  exemplo text,
  status text not null default 'pendente' check (status in ('pendente','aprovado','recusado')),
  origem text not null default 'leo',
  created_at timestamptz not null default now(),
  decidido_em timestamptz,
  decidido_por uuid
);
create unique index if not exists leo_aprendizado_gatilho_uq on public.leo_aprendizado (lower(gatilho)) where status <> 'recusado';
alter table public.leo_aprendizado enable row level security;

create or replace function public._leo_admin() returns void language plpgsql security definer set search_path = '' as $$
declare v_role text;
begin
  select b.role into v_role from public.barbers b where b.id = auth.uid();
  if v_role is distinct from 'admin' then raise exception 'NOT_ALLOWED' using errcode = 'P0001'; end if;
end $$;
revoke execute on function public._leo_admin() from public, anon, authenticated;

create or replace function public.leo_memoria_get(p_phone text) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r public.leo_memoria%rowtype;
begin
  perform public._plano_staff();
  select * into r from public.leo_memoria where fone8 = right(regexp_replace(coalesce(p_phone,''), '\D', '', 'g'), 8);
  if not found then return null; end if;
  return to_jsonb(r);
end $$;
revoke execute on function public.leo_memoria_get(text) from public, anon;
grant execute on function public.leo_memoria_get(text) to authenticated;

create or replace function public.leo_memoria_salvar(p_phone text, p_resumo text, p_fatos jsonb, p_jeito text) returns void language plpgsql security definer set search_path = '' as $$
declare f8 text := right(regexp_replace(coalesce(p_phone,''), '\D', '', 'g'), 8);
begin
  perform public._plano_staff();
  if length(f8) < 8 then raise exception 'BAD_PHONE' using errcode = 'P0001'; end if;
  insert into public.leo_memoria (fone8, resumo, fatos, jeito, editado_por_humano) values (f8, left(coalesce(p_resumo,''), 800), coalesce(p_fatos, '[]'::jsonb), left(p_jeito, 300), true)
  on conflict (fone8) do update set resumo = excluded.resumo, fatos = excluded.fatos, jeito = excluded.jeito, editado_por_humano = true, atualizado_em = now();
end $$;
revoke execute on function public.leo_memoria_salvar(text, text, jsonb, text) from public, anon;
grant execute on function public.leo_memoria_salvar(text, text, jsonb, text) to authenticated;

create or replace function public.leo_memoria_apagar(p_phone text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._plano_staff();
  delete from public.leo_memoria where fone8 = right(regexp_replace(coalesce(p_phone,''), '\D', '', 'g'), 8);
end $$;
revoke execute on function public.leo_memoria_apagar(text) from public, anon;
grant execute on function public.leo_memoria_apagar(text) to authenticated;

create or replace function public.leo_aprendizado_lista(p_status text default 'pendente') returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._leo_admin();
  return coalesce((select jsonb_agg(to_jsonb(a) order by a.created_at desc) from public.leo_aprendizado a where p_status is null or a.status = p_status), '[]'::jsonb);
end $$;
revoke execute on function public.leo_aprendizado_lista(text) from public, anon;
grant execute on function public.leo_aprendizado_lista(text) to authenticated;

create or replace function public.leo_aprendizado_decidir(p_id bigint, p_status text, p_gatilho text default null, p_significado text default null) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._leo_admin();
  if p_status not in ('pendente','aprovado','recusado') then raise exception 'BAD_STATUS' using errcode = 'P0001'; end if;
  update public.leo_aprendizado set status = p_status, gatilho = coalesce(nullif(trim(p_gatilho),''), gatilho), significado = coalesce(nullif(trim(p_significado),''), significado),
         decidido_em = now(), decidido_por = auth.uid() where id = p_id;
end $$;
revoke execute on function public.leo_aprendizado_decidir(bigint, text, text, text) from public, anon;
grant execute on function public.leo_aprendizado_decidir(bigint, text, text, text) to authenticated;

create or replace function public.leo_aprendizado_novo(p_tipo text, p_gatilho text, p_significado text) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._leo_admin();
  insert into public.leo_aprendizado (tipo, gatilho, significado, status, origem, decidido_em, decidido_por)
  values (coalesce(nullif(p_tipo,''),'giria'), trim(p_gatilho), trim(p_significado), 'aprovado', 'equipe', now(), auth.uid()) on conflict do nothing;
end $$;
revoke execute on function public.leo_aprendizado_novo(text, text, text) from public, anon;
grant execute on function public.leo_aprendizado_novo(text, text, text) to authenticated;

-- biblioteca inicial (já aprovada): o que o Léo já sabe de saída
insert into public.leo_aprendizado (tipo, gatilho, significado, status, origem, decidido_em) values
 ('giria','dar um trato','pedir um corte de cabelo','aprovado','inicial',now()),
 ('giria','tem vaga','perguntar se há horário livre','aprovado','inicial',now()),
 ('giria','me encaixa aí','pedir um encaixe de horário','aprovado','inicial',now()),
 ('giria','tô chegando','já está a caminho do horário que tem marcado: não oferecer marcar de novo','aprovado','inicial',now())
on conflict do nothing;
