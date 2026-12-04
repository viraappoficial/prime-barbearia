-- Horários ocupados do dia, numa fonte só pro site e pro Léo.
-- Problema (04/12/2026): o site montava a lista de horários lendo a tabela appointments direto, e a
-- regra de acesso só deixa o cliente ver os PRÓPRIOS agendamentos. Pro cliente (ou visitante) a agenda
-- dos outros parecia vazia: o site oferecia horário já marcado e só na hora de reservar o banco dizia
-- "Esse horário acabou de ser ocupado". Ex.: Nathan, sáb 05/12, aparecia 14:15, 15:00, 16:00... todos marcados.
-- agenda_ocupacao(p_day): devolve só barbeiro, hora e duração de cada agendamento ativo, os bloqueios e
-- as reservas de 5 min. Nada de nome, telefone ou serviço do cliente. Reaplicar é seguro.
create or replace function public.agenda_ocupacao(p_day date)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'agendamentos', coalesce((
      select jsonb_agg(jsonb_build_object('id', a.id, 'barber_id', a.barber_id, 'time', a.time,
                                          'duration', coalesce(a.duration, 45), 'status', a.status) order by a.time)
      from public.appointments a
      where a.day = p_day and a.barber_id is not null and a.time is not null
        and a.status not in ('cancelado', 'nao_compareceu')
    ), '[]'::jsonb),
    'bloqueios', coalesce((
      select jsonb_agg(jsonb_build_object('barber_id', bl.barber_id, 'start_time', bl.start_time, 'end_time', bl.end_time) order by bl.start_time)
      from public.agenda_blocks bl where bl.day = p_day
    ), '[]'::jsonb),
    'reservas', coalesce((
      select jsonb_agg(jsonb_build_object('barber_id', r.barber_id, 'time', r.time, 'duration', r.duration) order by r.time)
      from public.agenda_reservas r where r.day = p_day and r.expires_at > now()
    ), '[]'::jsonb)
  )
$$;

revoke all on function public.agenda_ocupacao(date) from public;
grant execute on function public.agenda_ocupacao(date) to anon, authenticated, service_role;
