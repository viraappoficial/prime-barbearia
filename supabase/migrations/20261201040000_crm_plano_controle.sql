-- Controle do envio da Reconquista: botão Iniciar/Pausar + quantas mensagens por dia, janela de horário e máximo por hora.
-- Iniciar liga o plano e já enfileira o que está na vez; Pausar desliga e devolve à fila o que ainda não saiu.
-- Rollback: reaplicar crm_plano_dezembro (crm_plano_lista / crm_plano_ligar) e tirar os 'coalesce' de crm_liberar_fila.

insert into public.whatsapp_ura_settings (key, value)
select k, v from (values ('crm_hora_ini', '9'), ('crm_hora_fim', '19'), ('crm_max_hora', '2')) t(k, v)
where not exists (select 1 from public.whatsapp_ura_settings s where s.key = t.k);

-- o envio de verdade passa a respeitar a janela e o ritmo configurados
do $$ declare d text;
begin
  d := pg_get_functiondef('public.crm_liberar_fila'::regproc);
  d := replace(d, 'extract(hour from sp) < 9 or extract(hour from sp) >= 19',
    'extract(hour from sp) < coalesce((select nullif(value, '''')::int from public.whatsapp_ura_settings where key = ''crm_hora_ini''), 9) or extract(hour from sp) >= coalesce((select nullif(value, '''')::int from public.whatsapp_ura_settings where key = ''crm_hora_fim''), 19)');
  d := replace(d, 'ultima_hora + n >= 2', 'ultima_hora + n >= coalesce((select nullif(value, '''')::int from public.whatsapp_ura_settings where key = ''crm_max_hora''), 2)');
  if position('crm_hora_ini' in d) = 0 or position('crm_max_hora' in d) = 0 then raise exception 'substituição não aplicou'; end if;
  execute d;
end $$;

create or replace function public.crm_plano_config(p_limite integer, p_ini integer, p_fim integer, p_max_hora integer)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._plano_staff();
  if p_limite not between 1 and 30 or p_ini not between 6 and 21 or p_fim not between 7 and 22 or p_fim <= p_ini or p_max_hora not between 1 and 6 then
    raise exception 'BAD_CONFIG' using errcode = 'P0001';
  end if;
  update public.whatsapp_ura_settings set value = p_limite::text where key = 'crm_limite_dia';
  update public.whatsapp_ura_settings set value = p_ini::text where key = 'crm_hora_ini';
  update public.whatsapp_ura_settings set value = p_fim::text where key = 'crm_hora_fim';
  update public.whatsapp_ura_settings set value = p_max_hora::text where key = 'crm_max_hora';
end $$;
revoke execute on function public.crm_plano_config(integer, integer, integer, integer) from public, anon;
grant execute on function public.crm_plano_config(integer, integer, integer, integer) to authenticated;

create or replace function public.crm_plano_ligar(p_ligar boolean)
returns integer language plpgsql security definer set search_path = '' as $$
declare n int := 0;
begin
  perform public._plano_staff();
  update public.whatsapp_ura_settings set value = case when p_ligar then '1' else '0' end where key = 'crm_plano_ativo';
  if p_ligar then
    n := public.crm_plano_enfileirar();
  else
    -- pausar: o que ainda não saiu volta para a fila do plano (a tentativa não conta)
    with canc as (
      update public.crm_fila set status = 'cancelado' where status = 'agendado' and chave like 'plano-%' returning phone)
    update public.crm_plano_alvos a set
      etapa = case a.etapa when 'tentativa1' then 'novo' when 'tentativa2' then 'tentativa1' when 'descanso' then 'tentativa2' else a.etapa end,
      tentativas = greatest(a.tentativas - 1, 0), proxima_acao = now(), updated_at = now()
     where a.phone in (select phone from canc) and a.etapa in ('tentativa1', 'tentativa2', 'descanso');
  end if;
  return n;
end $$;
revoke execute on function public.crm_plano_ligar(boolean) from public, anon;
grant execute on function public.crm_plano_ligar(boolean) to authenticated;

create or replace function public.crm_plano_lista()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare cfg jsonb;
begin
  perform public._plano_staff();
  select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) into cfg from public.whatsapp_ura_settings where key like 'crm\_%';
  return jsonb_build_object(
    'ativo', coalesce(cfg->>'crm_plano_ativo', '0') = '1',
    'limite', coalesce(nullif(cfg->>'crm_limite_dia', '')::int, 7),
    'hora_ini', coalesce(nullif(cfg->>'crm_hora_ini', '')::int, 9),
    'hora_fim', coalesce(nullif(cfg->>'crm_hora_fim', '')::int, 19),
    'max_hora', coalesce(nullif(cfg->>'crm_max_hora', '')::int, 2),
    'hoje', (select count(*) from public.crm_fila where status = 'liberado' and (liberado_em at time zone 'America/Sao_Paulo')::date = (now() at time zone 'America/Sao_Paulo')::date),
    'na_fila', (select count(*) from public.crm_fila where status = 'agendado'),
    'alvos', coalesce((select jsonb_agg(jsonb_build_object(
        'id', a.id, 'phone', a.phone, 'nome', a.client_name, 'barbeiro', b.name, 'ultima_visita', a.ultima_visita,
        'etapa', a.etapa, 'tentativas', a.tentativas, 'proxima_acao', a.proxima_acao, 'ultimo_contato', a.ultimo_contato, 'nota', a.nota,
        'chat_id', '55' || a.phone || '@c.us') order by a.ultima_visita desc nulls last)
      from public.crm_plano_alvos a left join public.barbers b on b.id = a.barber_id), '[]'::jsonb));
end $$;
revoke execute on function public.crm_plano_lista() from public, anon;
grant execute on function public.crm_plano_lista() to authenticated;
