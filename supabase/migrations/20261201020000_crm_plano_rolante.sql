-- A lista do plano de reconquista passa a se renovar sozinha todo dia:
--   • entra quem completou p_dias (15) sem cortar, e cortou nos últimos p_janela (90) dias;
--   • a última visita de quem já está na lista é atualizada com as vendas novas;
--   • quem marcou/respondeu e voltou a passar de 15 dias sem cortar volta para "novo" (ciclo recomeça);
--   • recusou e numero_errado nunca voltam.
-- Roda 8:20 BRT; o envio (crm_plano_enfileirar) roda 8:30.
-- Rollback: select cron.unschedule('crm-plano-montar'); drop function public.crm_plano_montar(int, int);

drop function if exists public.crm_plano_montar(date, date);

create or replace function public.crm_plano_montar(p_dias integer default 15, p_janela integer default 90)
returns integer language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  create temp table _plano_g on commit drop as
    with v as (
      select s.client_name, s.barber_id, s.date,
             regexp_replace(regexp_replace(coalesce(s.client_phone, ''), '\D', '', 'g'), '^55(\d{10,11})$', '\1') fone
      from public.sales s
      where s.type is distinct from 'produto' and coalesce(trim(s.client_name), '') <> ''
        and s.date >= current_date - 365)
    select fone, max(client_name) nome, max(date) ultima, (array_agg(barber_id order by date desc))[1] barber
    from v where fone ~ '^\d{10,11}$' group by fone;

  -- 1. última visita sempre em dia
  update public.crm_plano_alvos a set ultima_visita = g.ultima, updated_at = now()
    from _plano_g g where g.fone = a.phone and g.ultima > coalesce(a.ultima_visita, '1900-01-01');

  -- 2. quem já esteve no plano e voltou a passar de p_dias sem cortar recomeça o ciclo
  update public.crm_plano_alvos set etapa = 'novo', tentativas = 0, proxima_acao = now(), updated_at = now()
   where etapa in ('agendou', 'respondeu')
     and ultima_visita <= current_date - p_dias
     and (ultimo_contato is null or ultimo_contato < now() - make_interval(days => p_dias));

  -- 3. entram os novos "sem cortar há p_dias"
  with ins as (
    insert into public.crm_plano_alvos (phone, client_name, barber_id, ultima_visita, proxima_acao)
    select g.fone, g.nome, g.barber, g.ultima, now()
    from _plano_g g
    where g.ultima <= current_date - p_dias and g.ultima >= current_date - p_janela
      and not exists (select 1 from public.appointments a
                       where right(regexp_replace(coalesce(a.client_phone, ''), '\D', '', 'g'), 8) = right(g.fone, 8)
                         and a.status in ('pendente', 'confirmado') and a.day >= current_date)
    on conflict (phone) do nothing
    returning 1)
  select count(*) into n from ins;
  return n;
end $$;
revoke execute on function public.crm_plano_montar(integer, integer) from public, anon, authenticated;

select cron.unschedule('crm-plano-montar') where exists (select 1 from cron.job where jobname = 'crm-plano-montar');
select cron.schedule('crm-plano-montar', '20 11 * * 1-6', 'select public.crm_plano_montar();');
