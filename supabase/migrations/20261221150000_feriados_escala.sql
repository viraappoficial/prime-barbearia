-- Escala de feriado: por dia e barbeiro, se trabalha e em qual horário. Convive com shop_closed_days (dia fechado para todos).
-- Regra: se o dia tem linhas aqui, só trabalha quem tem works = true (no horário da linha); quem não tem linha fica de folga.
-- Sem linhas, vale o horário normal da semana. Leitura pública (o site precisa); escrita só da equipe (admin, barbeiro, recepção).
create table if not exists public.shop_day_schedule (
  day        date not null,
  barber_id  uuid not null references public.barbers(id) on delete cascade,
  works      boolean not null default true,
  open_time  text,
  close_time text,
  updated_by uuid default auth.uid(),
  updated_at timestamptz not null default now(),
  primary key (day, barber_id),
  check (not works or (open_time ~ '^\d\d:\d\d$' and close_time ~ '^\d\d:\d\d$' and open_time < close_time))
);
comment on table public.shop_day_schedule is 'Escala por dia (feriado etc.): quem trabalha e em que horário. Sem linhas no dia = horário normal da semana.';
alter table public.shop_day_schedule enable row level security;
create policy shop_day_schedule_read on public.shop_day_schedule for select to anon, authenticated using (true);
create policy shop_day_schedule_staff_write on public.shop_day_schedule for all to authenticated
  using (exists (select 1 from public.barbers b where b.id = auth.uid() and b.role in ('admin','barbeiro','recepcao')))
  with check (exists (select 1 from public.barbers b where b.id = auth.uid() and b.role in ('admin','barbeiro','recepcao')));

-- Novidade de hoje (mesma regra das outras: entra na do dia; reaplicar não duplica, confere pelo título).
do $$
declare
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_id bigint;
  v_itens jsonb := '[
    {"g":"novo","t":"Feriados e escala em Gestão › Feriados","a":["admin"],
     "d":"Agora dá pra marcar, dia a dia, se a barbearia abre num feriado e quem trabalha (com o horário de cada um). O site só mostra os barbeiros e horários da escala; dia fechado some do calendário de agendamento."}
  ]'::jsonb;
  v_novos jsonb;
begin
  select id into v_id from public.novidades where data = v_hoje and publicada order by id desc limit 1;
  if v_id is null then
    insert into public.novidades (data, titulo, resumo, itens, publicada)
    values (v_hoje, 'Novidades de hoje', 'O que mudou hoje. Só aparece o que vale para o seu perfil.', v_itens, true);
  else
    select coalesce(jsonb_agg(i), '[]'::jsonb) into v_novos
    from jsonb_array_elements(v_itens) i
    where not exists (
      select 1 from public.novidades n, jsonb_array_elements(n.itens) e
      where n.id = v_id and e->>'t' = i->>'t'
    );
    update public.novidades set itens = itens || v_novos where id = v_id;
  end if;
end $$;
