-- Trava do caixa: não fecha com atendimento sem baixa, e dá pra receber na própria tela de pendências.
-- Fechar com pendência só com motivo (observação começando por 'Liberado com pendência: ').
-- Não mexe em RLS nem em tabela. Reaplicar é seguro.

-- recebimento de pendência pode entrar num caixa de dia anterior (o que está sendo fechado)
create or replace function public._cs_stamp_payment()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.cash_session_id := public._cs_open_or_raise(coalesce(current_setting('app.caixa_pendencia', true), '') = 'on');
  new.operator_id := auth.uid();
  return new;
end;
$$;

-- há atendimento de dia anterior sem baixa? (segura as vendas novas na tela)
create or replace function public.caixa_tem_atraso()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.barbers b where b.id = auth.uid())
     and exists (select 1 from public.appointments a
       where a.status in ('pendente', 'confirmado') and a.day >= date '2026-12-01'
         and a.day < (now() at time zone 'America/Sao_Paulo')::date
         and not exists (select 1 from public.sales s where s.appointment_id = a.id));
$$;

create or replace function public.caixa_receber_pendencia(
  p_appt bigint, p_metodo text, p_valor numeric default null, p_bandeira text default null)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_a       public.appointments%rowtype;
  v_valor   numeric := round(coalesce(p_valor, 0), 2);
  v_gateway text;
  v_fone    text;
  v_nota    bigint;
begin
  if not exists (select 1 from public.barbers b where b.id = auth.uid() and b.role in ('admin', 'vendas')) then
    raise exception 'STAFF_ONLY' using errcode = 'P0001';
  end if;
  if p_metodo is null or p_metodo not in ('dinheiro', 'pix_direto', 'debito', 'credito', 'pix_online') then
    raise exception 'BAD_METODO' using errcode = 'P0001';
  end if;

  select * into v_a from public.appointments where id = p_appt for update;
  if not found then raise exception 'NOT_FOUND' using errcode = 'P0001'; end if;
  if v_a.status not in ('pendente', 'confirmado') then return 'JA_RESOLVIDO'; end if;
  if exists (select 1 from public.sales where appointment_id = p_appt) then
    update public.appointments set status = 'concluido' where id = p_appt;
    return 'JA_RESOLVIDO';
  end if;
  if v_a.day > (now() at time zone 'America/Sao_Paulo')::date then
    raise exception 'FUTURO' using errcode = 'P0001';
  end if;

  if p_metodo = 'pix_online' then
    select round(p.amount, 2), p.provider_payment_id into v_valor, v_gateway
      from public.appointment_payments p where p.appointment_id = p_appt and p.status = 'aprovado'
      order by p.paid_at desc limit 1;
    if not found then raise exception 'SEM_PIX_ONLINE' using errcode = 'P0001'; end if;
  elsif v_a.payment_status = 'pago' then
    raise exception 'PAGO_ONLINE' using errcode = 'P0001';
  end if;
  if v_valor <= 0 then raise exception 'BAD_AMOUNT' using errcode = 'P0001'; end if;
  if p_metodo in ('debito', 'credito') and coalesce(btrim(p_bandeira), '') = '' then
    raise exception 'SEM_BANDEIRA' using errcode = 'P0001';
  end if;

  v_fone := regexp_replace(coalesce(v_a.client_phone, ''), '\D', '', 'g');
  if length(v_fone) > 11 and left(v_fone, 2) = '55' then v_fone := substr(v_fone, 3); end if;

  -- cliente com plano ativo pode não dever nada: esse caso passa pelo Atendimento, que desconta o saldo
  if p_metodo <> 'pix_online' and exists (select 1 from public.assinaturas s
      where s.status = 'ativa' and (s.fim is null or s.fim >= v_a.day)
        and (s.client_id = v_a.client_id
             or (length(v_fone) >= 10 and right(regexp_replace(coalesce(s.client_phone, ''), '\D', '', 'g'), 10) = right(v_fone, 10)))) then
    raise exception 'TEM_PLANO' using errcode = 'P0001';
  end if;

  perform set_config('app.caixa_pendencia', 'on', true);
  v_nota := nextval('public.nota_seq');
  insert into public.sale_payments (nota_id, barber_id, method, value, parcelas, bandeira, gateway_payment_id)
  values (v_nota, v_a.barber_id, p_metodo, v_valor, case when p_metodo = 'credito' then 1 end,
          case when p_metodo in ('debito', 'credito') then btrim(p_bandeira) end, v_gateway);
  insert into public.sales (barber_id, client_name, client_phone, appointment_id, service, value, date, time, nota_id, qty)
  values (v_a.barber_id, v_a.client_name, nullif(v_fone, ''), v_a.id, array_to_string(v_a.services, ' + '),
          v_valor, v_a.day, v_a.time, v_nota, 1);
  update public.appointments set status = 'concluido' where id = p_appt;
  perform set_config('app.caixa_pendencia', '', true);
  return 'OK';
end;
$$;

create or replace function public._cs_trava_pendencias()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_min  int  := extract(hour from now() at time zone 'America/Sao_Paulo')::int * 60
               + extract(minute from now() at time zone 'America/Sao_Paulo')::int;
begin
  if coalesce(new.close_note, '') ~ '^Liberado com pendência: .{5,}' then return new; end if;
  if exists (select 1 from public.appointments a
      where a.status in ('pendente', 'confirmado') and a.day >= date '2026-12-01'
        and (a.day < v_hoje or (a.day = v_hoje and coalesce(public._hhmm_to_min_legacy(a.time), 0) <= v_min))
        and not exists (select 1 from public.sales s where s.appointment_id = a.id)) then
    raise exception 'PENDENCIAS' using errcode = 'P0001';
  end if;
  return new;
end;
$$;

drop trigger if exists cash_sessions_trava_pendencias on public.cash_sessions;
create trigger cash_sessions_trava_pendencias
  before update on public.cash_sessions
  for each row when (old.closed_at is null and new.closed_at is not null)
  execute function public._cs_trava_pendencias();

revoke all on function public.caixa_tem_atraso() from public, anon;
revoke all on function public.caixa_receber_pendencia(bigint, text, numeric, text) from public, anon;
revoke all on function public._cs_trava_pendencias() from public, anon, authenticated;
grant execute on function public.caixa_tem_atraso() to authenticated;
grant execute on function public.caixa_receber_pendencia(bigint, text, numeric, text) to authenticated;

-- aviso na tela Novidades
do $$
declare
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_id bigint;
  v_itens jsonb := '[
    {"g":"melhor","t":"Caixa só fecha com tudo baixado","a":["admin","barbeiro","recepcao"],
     "d":"Ao fechar o caixa aparecem os atendimentos sem baixa, separados por barbeiro. Toque na forma de pagamento, em Não veio, ou escolha a venda em que já foi cobrado. Se ficar atendimento de dia anterior, o sistema pede pra resolver antes de vender."}
  ]'::jsonb;
begin
  select id into v_id from public.novidades where data = v_hoje and publicada order by id desc limit 1;
  if v_id is null then
    insert into public.novidades (data, titulo, resumo, itens, publicada)
    values (v_hoje, 'Novidades de hoje', 'O que mudou hoje. Só aparece o que vale para o seu perfil.', v_itens, true);
  elsif not exists (select 1 from public.novidades n, jsonb_array_elements(n.itens) e
                    where n.id = v_id and e->>'t' = 'Caixa só fecha com tudo baixado') then
    update public.novidades set itens = itens || v_itens where id = v_id;
  end if;
end $$;
