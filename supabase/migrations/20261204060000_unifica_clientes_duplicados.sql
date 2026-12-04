-- Unificação de clientes duplicados (regra do Gabriel, 04/12/2026):
-- fica como principal o cadastro com telefone; o que o outro tem e o principal não tem
-- (Instagram, e-mail, idade, plano, conta vinculada) passa pro principal; depois o duplicado sai.
-- Nunca mexe em login: a tabela clients (contas de acesso) não é tocada. Só a carteira dos
-- barbeiros (crm_clients), que não tem login e não é referenciada por outra tabela.
-- Pares conferidos em 04/12/2026: mesmo barbeiro e mesmo telefone. Fica o nome mais completo.
--   Izaque:  13 "Erick da silva"      <- 12 "Erick Silva"
--   Izaque:   8 "Henrique tolentino"  <- 7 "Henrique"
--   Miguel: 139 "enzzo bueno"         <- 147 "Enzzo"
--   Nathan:  58 "João Victor Rafael"  <- 135 "joao victor rafael" (mesma conta vinculada)
-- Ficam separados (não decide pela regra): contas com login duplicadas, o telefone
-- 44998159162 usado em 13 nomes diferentes no Izaque, e os telefones 000… do Nathan.
-- Cada par só roda se os dois ainda existem, são do mesmo barbeiro, têm o mesmo telefone
-- e não estão ligados a contas diferentes. Reaplicar é seguro.
do $$
declare
  r record;
  p public.crm_clients%rowtype;
  d public.crm_clients%rowtype;
  n int := 0;
begin
  for r in select * from (values (13::bigint, 12::bigint), (8, 7), (139, 147), (58, 135)) v(principal, dup) loop
    select * into p from public.crm_clients where id = r.principal;
    select * into d from public.crm_clients where id = r.dup;
    if p.id is null or d.id is null then continue; end if;
    if p.barber_id is distinct from d.barber_id then continue; end if;
    if right(regexp_replace(coalesce(p.phone, ''), '\D', '', 'g'), 10) <> right(regexp_replace(coalesce(d.phone, ''), '\D', '', 'g'), 10) then continue; end if;
    if p.client_id is not null and d.client_id is not null and p.client_id <> d.client_id then continue; end if;
    update public.crm_clients set
      instagram = coalesce(nullif(btrim(p.instagram), ''), d.instagram),
      email     = coalesce(nullif(btrim(p.email), ''), d.email),
      age       = coalesce(p.age, d.age),
      plan      = coalesce(p.plan, d.plan),
      client_id = coalesce(p.client_id, d.client_id)
    where id = p.id;
    delete from public.crm_clients where id = d.id;
    n := n + 1;
  end loop;
  raise notice 'clientes unificados: %', n;
end $$;
