-- Contas fixas: modelos que viram despesa pendente todo mês (aluguel = fixa; energia/água/internet = variável, com valor estimado).
-- gerar_despesas_fixas(mês) é idempotente (índice único fixa+competência). Uma conta gerada é uma despesa normal: editável, baixável, removível.
-- Rollback: select cron.unschedule('gerar-despesas-fixas'); drop function public.gerar_despesas_fixas(date);
--   alter table public.expenses drop column fixa_id, drop column competencia, drop column valor_estimado; drop table public.despesas_fixas;

create table if not exists public.despesas_fixas (
  id bigserial primary key,
  nome text not null,
  category text not null references public.chart_of_accounts(slug),
  supplier_id bigint references public.suppliers(id) on delete set null,
  tipo text not null check (tipo in ('fixa','variavel')),
  valor numeric(12,2) not null check (valor > 0),
  dia_vencimento int not null check (dia_vencimento between 1 and 31),
  parcelas_restantes int check (parcelas_restantes is null or parcelas_restantes >= 0),
  ativo boolean not null default true,
  created_at timestamptz not null default now()
);
alter table public.despesas_fixas enable row level security;
drop policy if exists despesas_fixas_admin on public.despesas_fixas;
create policy despesas_fixas_admin on public.despesas_fixas for all to authenticated
  using (exists (select 1 from public.barbers b where b.id = auth.uid() and b.role = 'admin'))
  with check (exists (select 1 from public.barbers b where b.id = auth.uid() and b.role = 'admin'));
grant select, insert, update, delete on public.despesas_fixas to authenticated;
grant usage, select on sequence public.despesas_fixas_id_seq to authenticated;

alter table public.expenses
  add column if not exists fixa_id bigint references public.despesas_fixas(id) on delete set null,
  add column if not exists competencia date,
  add column if not exists valor_estimado boolean not null default false;
create unique index if not exists expenses_fixa_competencia_uq on public.expenses (fixa_id, competencia) where fixa_id is not null;

create or replace function public.gerar_despesas_fixas(p_mes date default current_date)
returns integer language plpgsql security definer set search_path = public as $$
declare mes date := date_trunc('month', p_mes)::date; r record; v_due date; v_valor numeric; criadas int := 0; n int;
begin
  if not (coalesce(auth.role(), 'service_role') = 'service_role'
          or exists (select 1 from public.barbers b where b.id = auth.uid() and b.role = 'admin')) then
    raise exception 'sem permissão';
  end if;
  for r in select * from public.despesas_fixas where ativo and (parcelas_restantes is null or parcelas_restantes > 0) order by id loop
    v_due := mes + (least(r.dia_vencimento, extract(day from (mes + interval '1 month' - interval '1 day'))::int) - 1);
    v_valor := r.valor;
    if r.tipo = 'variavel' then   -- começa pelo último valor real (ou, na falta, o último estimado) dessa conta
      select e.value into v_valor from public.expenses e where e.fixa_id = r.id and e.competencia < mes
        order by e.valor_estimado asc, e.competencia desc limit 1;
      v_valor := coalesce(v_valor, r.valor);
    end if;
    insert into public.expenses (name, value, date, due_date, category, supplier_id, payment_type, status, fixa_id, competencia, valor_estimado)
    values (r.nome, v_valor, v_due, v_due, r.category, r.supplier_id, 'normal', 'pendente', r.id, mes, r.tipo = 'variavel')
    on conflict (fixa_id, competencia) where fixa_id is not null do nothing;
    get diagnostics n = row_count;
    if n > 0 then
      criadas := criadas + 1;
      if r.parcelas_restantes is not null then
        update public.despesas_fixas set parcelas_restantes = parcelas_restantes - 1, ativo = (parcelas_restantes - 1) > 0 where id = r.id;
      end if;
    end if;
  end loop;
  return criadas;
end $$;
revoke execute on function public.gerar_despesas_fixas(date) from public, anon;
grant execute on function public.gerar_despesas_fixas(date) to authenticated, service_role;

-- todo dia às 00:10 (São Paulo); só cria o que ainda não existe no mês corrente
select cron.unschedule('gerar-despesas-fixas') where exists (select 1 from cron.job where jobname = 'gerar-despesas-fixas');
select cron.schedule('gerar-despesas-fixas', '10 3 * * *', $$select public.gerar_despesas_fixas(current_date)$$);

-- contas já conhecidas (valores do histórico de ago/set; ajustáveis na tela)
insert into public.despesas_fixas (nome, category, tipo, valor, dia_vencimento)
select * from (values
  ('Aluguel','aluguel','fixa',2000::numeric,10),
  ('Parcela barbearia','outros','fixa',1500::numeric,24),
  ('Copel','energia','variavel',550::numeric,10),
  ('Sanepar','agua_internet','variavel',120::numeric,10),
  ('Internet','agua_internet','variavel',100::numeric,10)
) v(nome,category,tipo,valor,dia)
where not exists (select 1 from public.despesas_fixas);
