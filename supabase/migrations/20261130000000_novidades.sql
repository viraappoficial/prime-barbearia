-- Novidades do Prime Staff: janela de "o que mudou" que aparece até 3 vezes por pessoa a cada atualização.
-- O texto é escrito pelo admin em Gestão (tabela novidades). A contagem fica por usuário (novidades_vistas), então vale em qualquer aparelho.
-- Só a novidade publicada mais recente é considerada. A contagem e o "Entendi" passam por funções (security definer), o usuário não escreve na tabela.
-- Rollback: drop function public.novidade_para_mim(boolean), public.novidade_encerrar(bigint); drop table public.novidades_vistas, public.novidades;

create table if not exists public.novidades (
  id bigserial primary key,
  data date not null default current_date,
  titulo text not null check (char_length(titulo) between 3 and 120),
  resumo text check (resumo is null or char_length(resumo) <= 300),
  itens jsonb not null default '[]'::jsonb,
  publicada boolean not null default false,
  created_at timestamptz not null default now()
);
create table if not exists public.novidades_vistas (
  user_id uuid not null references auth.users(id) on delete cascade,
  novidade_id bigint not null references public.novidades(id) on delete cascade,
  vezes integer not null default 0,
  encerrada boolean not null default false,
  ultima timestamptz not null default now(),
  primary key (user_id, novidade_id)
);
alter table public.novidades enable row level security;
alter table public.novidades_vistas enable row level security;

drop policy if exists novidades_admin on public.novidades;
create policy novidades_admin on public.novidades for all to authenticated
  using (exists (select 1 from public.barbers b where b.id = auth.uid() and b.role = 'admin'))
  with check (exists (select 1 from public.barbers b where b.id = auth.uid() and b.role = 'admin'));
drop policy if exists novidades_equipe_le on public.novidades;
create policy novidades_equipe_le on public.novidades for select to authenticated
  using (publicada and exists (select 1 from public.barbers b where b.id = auth.uid()));
drop policy if exists novidades_vistas_proprias on public.novidades_vistas;
create policy novidades_vistas_proprias on public.novidades_vistas for select to authenticated using (user_id = auth.uid());

revoke all on public.novidades, public.novidades_vistas from anon;
grant select, insert, update, delete on public.novidades to authenticated;
grant usage, select on sequence public.novidades_id_seq to authenticated;
grant select on public.novidades_vistas to authenticated;

-- devolve a novidade publicada mais recente, se esta pessoa ainda não encerrou nem chegou a 3 vezes; conta uma vez (p_contar)
create or replace function public.novidade_para_mim(p_contar boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n public.novidades%rowtype; v public.novidades_vistas%rowtype; vezes int;
begin
  if auth.uid() is null or not exists (select 1 from public.barbers b where b.id = auth.uid()) then return null; end if;
  select * into n from public.novidades where publicada order by data desc, id desc limit 1;
  if not found then return null; end if;
  select * into v from public.novidades_vistas where user_id = auth.uid() and novidade_id = n.id;
  if found and (v.encerrada or v.vezes >= 3) then return null; end if;
  vezes := coalesce(v.vezes, 0);
  if p_contar then
    insert into public.novidades_vistas (user_id, novidade_id, vezes) values (auth.uid(), n.id, 1)
    on conflict (user_id, novidade_id) do update set vezes = public.novidades_vistas.vezes + 1, ultima = now()
    returning public.novidades_vistas.vezes into vezes;
  end if;
  return jsonb_build_object('id', n.id, 'data', n.data, 'titulo', n.titulo, 'resumo', n.resumo, 'itens', n.itens, 'vezes', vezes);
end $$;

create or replace function public.novidade_encerrar(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not exists (select 1 from public.barbers b where b.id = auth.uid()) then return; end if;
  if not exists (select 1 from public.novidades where id = p_id and publicada) then return; end if;
  insert into public.novidades_vistas (user_id, novidade_id, vezes, encerrada) values (auth.uid(), p_id, 0, true)
  on conflict (user_id, novidade_id) do update set encerrada = true, ultima = now();
end $$;

revoke execute on function public.novidade_para_mim(boolean), public.novidade_encerrar(bigint) from public, anon;
grant execute on function public.novidade_para_mim(boolean), public.novidade_encerrar(bigint) to authenticated;
