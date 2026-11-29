-- Reserva temporária de horário ("cadeira do cinema"): ao tocar num horário no agendamento, ele fica reservado
-- por 5 minutos para aquela sessão (token) e aparece como "reservando" para os outros. Só melhora a experiência:
-- a trava de verdade continua sendo _agenda_block_guard (sobreposição de agendamentos), que ignora reservas.
-- Sem policies: a tabela só é acessada pelas funções abaixo (security definer).
-- Rollback: drop function public.reservar_horario(uuid,date,text,integer,text), public.liberar_horario(text), public.reservas_ativas(date,text); drop table public.agenda_reservas;

create table if not exists public.agenda_reservas (
  id uuid primary key default gen_random_uuid(),
  barber_id uuid not null references public.barbers(id) on delete cascade,
  day date not null,
  time text not null,
  duration integer not null check (duration between 15 and 300),
  token text not null check (char_length(token) between 16 and 80),
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
create index if not exists agenda_reservas_dia_idx on public.agenda_reservas (day, barber_id);
create index if not exists agenda_reservas_token_idx on public.agenda_reservas (token);
alter table public.agenda_reservas enable row level security;
revoke all on public.agenda_reservas from anon, authenticated;

create or replace function public.reservar_horario(p_barber uuid, p_day date, p_time text, p_duration integer, p_token text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_start int; v_end int; v_hoje date := (now() at time zone 'America/Sao_Paulo')::date; v_exp timestamptz := now() + interval '5 minutes';
begin
  if p_token is null or char_length(p_token) < 16 or char_length(p_token) > 80 then return jsonb_build_object('ok', false, 'motivo', 'invalido'); end if;
  if p_day is null or p_day < v_hoje or p_day > v_hoje + 120 then return jsonb_build_object('ok', false, 'motivo', 'invalido'); end if;
  v_start := public._hhmm_to_min_legacy(p_time);
  if v_start is null or coalesce(p_duration, 0) < 15 or p_duration > 300 then return jsonb_build_object('ok', false, 'motivo', 'invalido'); end if;
  if not exists (select 1 from public.barbers b where b.id = p_barber and b.role <> 'vendas') then return jsonb_build_object('ok', false, 'motivo', 'invalido'); end if;
  v_end := v_start + p_duration;

  perform pg_advisory_xact_lock(hashtext(p_barber::text || p_day::text));
  delete from public.agenda_reservas where expires_at <= now();   -- limpa as vencidas; a reserva anterior desta sessão só sai se a nova der certo

  if exists (select 1 from public.appointments a where a.barber_id = p_barber and a.day = p_day and a.status in ('pendente','confirmado')
        and public._hhmm_to_min_legacy(a.time) is not null
        and public._hhmm_to_min_legacy(a.time) < v_end and v_start < public._hhmm_to_min_legacy(a.time) + coalesce(a.duration, 45)) then
    return jsonb_build_object('ok', false, 'motivo', 'ocupado');
  end if;
  if exists (select 1 from public.agenda_blocks bl where bl.barber_id = p_barber and bl.day = p_day
        and public._hhmm_to_min_legacy(bl.start_time) < v_end and v_start < public._hhmm_to_min_legacy(bl.end_time)) then
    return jsonb_build_object('ok', false, 'motivo', 'bloqueado');
  end if;
  if exists (select 1 from public.agenda_reservas r where r.barber_id = p_barber and r.day = p_day and r.token <> p_token
        and public._hhmm_to_min_legacy(r.time) < v_end and v_start < public._hhmm_to_min_legacy(r.time) + r.duration) then
    return jsonb_build_object('ok', false, 'motivo', 'reservado');
  end if;
  if (select count(*) from public.agenda_reservas where token <> p_token) >= 60 then return jsonb_build_object('ok', false, 'motivo', 'muitas'); end if;

  delete from public.agenda_reservas where token = p_token;
  insert into public.agenda_reservas (barber_id, day, time, duration, token, expires_at) values (p_barber, p_day, p_time, p_duration, p_token, v_exp);
  return jsonb_build_object('ok', true, 'expira', v_exp);
end $$;

create or replace function public.liberar_horario(p_token text)
returns void language sql security definer set search_path = public as $$
  delete from public.agenda_reservas where token = p_token;
$$;

create or replace function public.reservas_ativas(p_day date, p_token text default '')
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('barber_id', r.barber_id, 'time', r.time, 'duration', r.duration,
           'minha', r.token = coalesce(p_token, ''), 'expira', r.expires_at) order by r.time), '[]'::jsonb)
  from public.agenda_reservas r where r.day = p_day and r.expires_at > now();
$$;

revoke execute on function public.reservar_horario(uuid,date,text,integer,text), public.liberar_horario(text), public.reservas_ativas(date,text) from public;
grant execute on function public.reservar_horario(uuid,date,text,integer,text), public.liberar_horario(text), public.reservas_ativas(date,text) to anon, authenticated, service_role;
