-- Número da nota gerado pelo banco, único para todos os aparelhos.
-- Antes cada aparelho contava a nota sozinho (localStorage), e as notas 1, 2, 3... se repetiam em dias diferentes.
-- As notas novas começam em 1001, então dá para separar de olho as antigas (até 130) das novas.

create sequence if not exists public.nota_seq;

do $$
declare
  v_usado bigint;
  v_atual bigint;
begin
  select coalesce(max(m), 0) into v_usado from (
    select max(nota_id) m from public.sales
    union all select max(nota_id) from public.sale_payments
    union all select max(nota_id) from public.fiado_charges
    union all select max(nota_id) from public.sale_reversals
    union all select max(nota_id) from public.assinaturas
    union all select max(nota_id) from public.uso_plano
  ) x;
  select case when is_called then last_value else 0 end into v_atual from public.nota_seq;
  -- nunca volta para trás (reaplicar a migração é seguro)
  perform setval('public.nota_seq', greatest(1000, v_usado, v_atual), true);
end $$;

-- só a equipe pega número de nota
create or replace function public.proxima_nota()
returns bigint
language plpgsql
security definer
set search_path = public
as $$
begin
  if not exists (select 1 from public.barbers b where b.id = auth.uid() and b.role <> 'inativo') then
    raise exception 'STAFF_ONLY' using errcode = 'P0001', detail = 'Só a equipe pode gerar número de nota.';
  end if;
  return nextval('public.nota_seq');
end;
$$;

revoke all on sequence public.nota_seq from public, anon, authenticated;
revoke all on function public.proxima_nota() from public, anon;
grant execute on function public.proxima_nota() to authenticated;
