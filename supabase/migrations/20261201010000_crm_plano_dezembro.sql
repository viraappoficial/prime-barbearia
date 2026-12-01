-- Plano de ação de dezembro (CRM de reconquista): clientes de novembro que não voltaram desde 16/11.
-- Fluxo: novo → tentativa1 (+3 dias) → tentativa2 (+4 dias) → descanso (30 dias). Quem responde vira "respondeu", quem marca vira "agendou",
-- e "numero_errado" / "recusou" saem para sempre. Nada é enviado enquanto whatsapp_ura_settings.crm_plano_ativo <> '1'.
-- Quem envia de verdade continua sendo crm_liberar_fila (9h–19h, sem domingo, 2 por hora, crm_limite_dia por dia).
-- Rollback: select cron.unschedule('crm-plano-enfileirar'); drop function crm_plano_*; drop table crm_plano_alvos;

create table if not exists public.crm_plano_alvos (
  id bigserial primary key,
  phone text not null unique,                 -- só dígitos, sem 55 (mesmo formato de crm_fila)
  client_name text not null,
  barber_id uuid,
  ultima_visita date,
  etapa text not null default 'novo'
    check (etapa in ('novo','tentativa1','tentativa2','respondeu','agendou','adiado','recusou','numero_errado','descanso','chamar')),
  tentativas int not null default 0,
  proxima_acao timestamptz,
  ultimo_contato timestamptz,
  nota text,
  origem text not null default 'dez2026',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.crm_plano_alvos enable row level security;   -- sem policy: só pelas funções abaixo (security definer) e service_role

insert into public.whatsapp_ura_settings (key, value)
select 'crm_plano_ativo', '0' where not exists (select 1 from public.whatsapp_ura_settings where key = 'crm_plano_ativo');
update public.whatsapp_ura_settings set value = '7' where key = 'crm_limite_dia';

-- ── 1. monta a lista (pode rodar de novo: só acrescenta quem ainda não está) ──
create or replace function public.crm_plano_montar(p_inicio date default '2026-11-01', p_corte date default '2026-11-16')
returns integer language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  with v as (
    select s.client_name, s.barber_id, s.date,
           regexp_replace(regexp_replace(coalesce(s.client_phone, ''), '\D', '', 'g'), '^55(\d{10,11})$', '\1') fone
    from public.sales s
    where s.type is distinct from 'produto' and coalesce(trim(s.client_name), '') <> '' and s.date >= p_inicio
  ), g as (
    select fone, max(client_name) nome, max(date) ultima,
           (array_agg(barber_id order by date desc))[1] barber
    from v where fone ~ '^\d{10,11}$' group by fone
  ), ins as (
    insert into public.crm_plano_alvos (phone, client_name, barber_id, ultima_visita, proxima_acao)
    select g.fone, g.nome, g.barber, g.ultima, now()
    from g
    where g.ultima < p_corte
      and not exists (select 1 from public.appointments a where right(regexp_replace(coalesce(a.client_phone,''),'\D','','g'), 8) = right(g.fone, 8)
                        and a.status in ('pendente','confirmado') and a.day >= current_date)
    on conflict (phone) do nothing
    returning 1)
  select count(*) into n from ins;
  return n;
end $$;
revoke execute on function public.crm_plano_montar(date, date) from public, anon, authenticated;

-- ── 2. enfileira o que está na hora (respeita o orçamento do dia) ──
create or replace function public.crm_plano_enfileirar()
returns integer language plpgsql security definer set search_path = '' as $$
declare
  r record; n int := 0; limite int; ja int; cap int; corpo text; nome text; lote uuid := gen_random_uuid();
  sp timestamp := now() at time zone 'America/Sao_Paulo';
  t1 text[] := array[
    'Fala, {n}! Aqui é o Léo, da Prime 💈 Faz um tempinho que você não aparece por aqui. Já deu uma cortada no cabelo? Se quiser, eu já vejo um horário pra você.',
    'Oi {n}, aqui é o Léo da Prime. Como tá o cabelo? Já tá na hora de dar um trato? 😅',
    'Fala, {n}! Léo, da Prime. Já faz umas semanas do seu último corte, né? Quer que eu veja um horário pra manter o visual em dia?'];
  t2 text[] := array[
    'E aí, {n}, tudo certo? Passando de novo pra ver se você quer garantir um horário aqui na Prime essa semana 💈',
    '{n}, abriu uns horários essa semana aqui na Prime. Quer que eu reserve um pra você?'];
  t3 text[] := array[
    'Última por aqui, {n} 😄 Se quiser cortar, é só me chamar que eu encontro um horário. Valeu!'];
begin
  if coalesce((select value from public.whatsapp_ura_settings where key = 'crm_plano_ativo'), '0') <> '1' then return 0; end if;
  if extract(dow from sp) = 0 then return 0; end if;

  -- quem respondeu ou marcou sai do ciclo de mensagens
  update public.crm_plano_alvos a set etapa = 'respondeu', updated_at = now()
   where a.etapa in ('novo','tentativa1','tentativa2') and a.ultimo_contato is not null
     and exists (select 1 from public.whatsapp_messages m where m.direction = 'inbound' and m.created_at > a.ultimo_contato
                   and right(regexp_replace(coalesce(m.contact_phone,''),'\D','','g'), 8) = right(a.phone, 8));
  update public.crm_plano_alvos a set etapa = 'agendou', updated_at = now()
   where a.etapa in ('novo','tentativa1','tentativa2','respondeu')
     and exists (select 1 from public.appointments p where right(regexp_replace(coalesce(p.client_phone,''),'\D','','g'), 8) = right(a.phone, 8)
                   and p.status in ('pendente','confirmado','concluido') and p.day >= '2026-12-01'::date and p.created_at > coalesce(a.ultimo_contato, a.created_at) - interval '1 day');
  update public.crm_plano_alvos set etapa = 'novo', tentativas = 0, proxima_acao = now(), updated_at = now()
   where etapa = 'descanso' and proxima_acao <= now();

  select coalesce((select nullif(value, '')::int from public.whatsapp_ura_settings where key = 'crm_limite_dia'), 7) into limite;
  select count(*) into ja from public.crm_fila where status <> 'cancelado' and (created_at at time zone 'America/Sao_Paulo')::date = sp::date;
  cap := limite - ja;
  if cap <= 0 then return 0; end if;

  for r in select * from public.crm_plano_alvos
            where etapa in ('novo','tentativa1','tentativa2') and coalesce(proxima_acao, now()) <= now()
            order by case etapa when 'tentativa2' then 0 when 'tentativa1' then 1 else 2 end, ultima_visita desc nulls last
            limit cap for update skip locked loop
    nome := initcap(split_part(trim(r.client_name), ' ', 1));
    corpo := case r.etapa when 'novo' then t1[1 + floor(random() * array_length(t1, 1))::int]
                          when 'tentativa1' then t2[1 + floor(random() * array_length(t2, 1))::int]
                          else t3[1] end;
    corpo := replace(corpo, '{n}', nome);
    insert into public.crm_fila (lote, chave, phone, client_name, modelo, body, agendado_para, status, barber_id)
      values (lote, 'plano-' || r.phone || '-' || (r.tentativas + 1), r.phone, r.client_name, 'voltar', corpo,
              now() + random() * interval '6 hours', 'agendado', r.barber_id);
    update public.crm_plano_alvos set
      tentativas = tentativas + 1, ultimo_contato = now(), updated_at = now(),
      etapa = case etapa when 'novo' then 'tentativa1' when 'tentativa1' then 'tentativa2' else 'descanso' end,
      proxima_acao = now() + case etapa when 'novo' then interval '3 days' when 'tentativa1' then interval '4 days' else interval '30 days' end
      where id = r.id;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke execute on function public.crm_plano_enfileirar() from public, anon, authenticated;

select cron.unschedule('crm-plano-enfileirar') where exists (select 1 from cron.job where jobname = 'crm-plano-enfileirar');
select cron.schedule('crm-plano-enfileirar', '30 11 * * 1-6', 'select public.crm_plano_enfileirar();');   -- 8:30 BRT, segunda a sábado

-- ── 3. telas da equipe (admin e vendas) ──
create or replace function public._plano_staff() returns void language plpgsql security definer set search_path = '' as $$
declare v_role text;
begin
  select b.role into v_role from public.barbers b where b.id = auth.uid();
  if v_role is null or v_role not in ('admin', 'vendas') then raise exception 'NOT_ALLOWED' using errcode = 'P0001'; end if;
end $$;
revoke execute on function public._plano_staff() from public, anon, authenticated;

create or replace function public.crm_plano_lista()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform public._plano_staff();
  return jsonb_build_object(
    'ativo', coalesce((select value from public.whatsapp_ura_settings where key = 'crm_plano_ativo'), '0') = '1',
    'limite', coalesce((select nullif(value, '')::int from public.whatsapp_ura_settings where key = 'crm_limite_dia'), 7),
    'hoje', (select count(*) from public.crm_fila where status = 'liberado' and (liberado_em at time zone 'America/Sao_Paulo')::date = (now() at time zone 'America/Sao_Paulo')::date),
    'alvos', coalesce((select jsonb_agg(jsonb_build_object(
        'id', a.id, 'phone', a.phone, 'nome', a.client_name, 'barbeiro', b.name, 'ultima_visita', a.ultima_visita,
        'etapa', a.etapa, 'tentativas', a.tentativas, 'proxima_acao', a.proxima_acao, 'ultimo_contato', a.ultimo_contato, 'nota', a.nota,
        'chat_id', '55' || a.phone || '@c.us') order by a.ultima_visita desc nulls last)
      from public.crm_plano_alvos a left join public.barbers b on b.id = a.barber_id), '[]'::jsonb));
end $$;
revoke execute on function public.crm_plano_lista() from public, anon;
grant execute on function public.crm_plano_lista() to authenticated;

create or replace function public.crm_plano_ligar(p_ligar boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._plano_staff();
  update public.whatsapp_ura_settings set value = case when p_ligar then '1' else '0' end where key = 'crm_plano_ativo';
end $$;
revoke execute on function public.crm_plano_ligar(boolean) from public, anon;
grant execute on function public.crm_plano_ligar(boolean) to authenticated;

create or replace function public.crm_plano_marcar(p_id bigint, p_etapa text, p_nota text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._plano_staff();
  if p_etapa not in ('novo','respondeu','agendou','adiado','recusou','numero_errado','chamar','descanso') then raise exception 'BAD_STAGE' using errcode = 'P0001'; end if;
  update public.crm_plano_alvos set etapa = p_etapa, nota = coalesce(p_nota, nota), updated_at = now(),
         proxima_acao = case when p_etapa = 'novo' then now() else proxima_acao end
   where id = p_id;
end $$;
revoke execute on function public.crm_plano_marcar(bigint, text, text) from public, anon;
grant execute on function public.crm_plano_marcar(bigint, text, text) to authenticated;
