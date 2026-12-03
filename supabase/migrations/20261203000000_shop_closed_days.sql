-- Dias em que a barbearia fecha (feriado etc.). O site não oferece o dia (nem lista de espera) e o Léo não marca.
-- Leitura pública; só admin cadastra/remove. Cadastrar:  insert into shop_closed_days (day, reason) values ('2027-04-21', 'Tiradentes');
create table if not exists public.shop_closed_days (
  day        date primary key,
  reason     text check (char_length(reason) <= 140),
  created_by uuid default auth.uid(),
  created_at timestamptz not null default now()
);
comment on table public.shop_closed_days is 'Dias em que a barbearia fecha (feriado etc.). O site não oferece o dia nem a lista de espera; o Léo não marca.';
alter table public.shop_closed_days enable row level security;
create policy shop_closed_days_read on public.shop_closed_days for select to anon, authenticated using (true);
create policy shop_closed_days_admin_insert on public.shop_closed_days for insert to authenticated
  with check (exists (select 1 from public.barbers b where b.id = auth.uid() and b.role = 'admin'));
create policy shop_closed_days_admin_delete on public.shop_closed_days for delete to authenticated
  using (exists (select 1 from public.barbers b where b.id = auth.uid() and b.role = 'admin'));
insert into public.shop_closed_days (day, reason) values ('2026-12-25', 'Natal'), ('2027-01-01', 'Ano Novo')
  on conflict (day) do nothing;
