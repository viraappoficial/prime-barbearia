-- Abertura do caixa: o dinheiro de abertura é só o troco deixado no último fechamento.
-- No fechamento uma parte fica de troco (carry_amount) e o resto sai pro cofre ou pro banco
-- (cash_sangrias, com destino). Antes a abertura aceitava qualquer valor, e a sessão 40 abriu
-- com R$ 34 quando o troco deixado era R$ 4: os R$ 30 do cofre voltaram pra conta da gaveta.
-- Agora a abertura não pode passar do troco deixado; dinheiro a mais entra como Suprimento.
-- Abrir com menos continua permitido (a diferença fica registrada como falta).
-- Não mexe em sessões antigas. Reaplicar é seguro.
create or replace function public.cash_session_open(p_operator uuid, p_amount numeric, p_note text DEFAULT NULL::text)
 returns bigint
 language plpgsql
 security definer
 set search_path to ''
as $function$
declare
  v_admin uuid;
  v_prev  numeric;
  v_amt   numeric;
  v_id    bigint;
begin
  v_admin := public._cs_require_admin();
  if p_operator is null or coalesce(public._cs_role(p_operator), '') not in ('vendas', 'admin') then
    raise exception 'BAD_OPERATOR' using errcode = 'P0001';
  end if;
  if p_amount is null or p_amount < 0 then
    raise exception 'BAD_AMOUNT' using errcode = 'P0001';
  end if;
  v_amt := round(p_amount, 2);
  select x.carry_amount into v_prev
  from public.cash_sessions x where x.closed_at is not null
  order by x.closed_at desc, x.id desc limit 1;
  if v_prev is not null and v_amt > round(v_prev, 2) then
    raise exception 'OPENING_ABOVE_CARRY' using errcode = 'P0001';
  end if;
  begin
    insert into public.cash_sessions
      (opened_by, opened_confirmed_by, opening_amount, expected_opening, opening_difference, opening_note)
    values
      (p_operator, v_admin, v_amt, v_prev,
       case when v_prev is null then null else v_amt - v_prev end,
       nullif(trim(p_note), ''))
    returning id into v_id;
  exception when unique_violation then
    raise exception 'SESSION_ALREADY_OPEN' using errcode = 'P0001';
  end;
  return v_id;
end;
$function$;
