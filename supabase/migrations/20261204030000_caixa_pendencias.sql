-- Fechamento do caixa só com os atendimentos baixados.
-- caixa_pendencias(): lista os horários que já passaram e ainda estão como pendente/confirmado
--   (desde 01/12/2026), com as vendas sem horário ligado que podem ser deles.
--   Antes de listar, conclui sozinho o horário que já tem venda ligada e só não foi marcado.
-- caixa_resolver_pendencia(): marca "não compareceu" ou liga uma venda já feita ao horário.
-- Receber (dinheiro, Pix, cartão) usa o fluxo normal do Atendimento, que já conclui o horário.
-- Só admin e vendas (quem opera o caixa). Reaplicar é seguro.

create or replace function public.caixa_pendencias()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoje  date := (now() at time zone 'America/Sao_Paulo')::date;
  v_min   int  := extract(hour from now() at time zone 'America/Sao_Paulo')::int * 60
                + extract(minute from now() at time zone 'America/Sao_Paulo')::int;
  v_auto  int;
  v_tarde int;
  v_lista jsonb;
begin
  if not exists (select 1 from public.barbers b where b.id = auth.uid() and b.role in ('admin', 'vendas')) then
    raise exception 'STAFF_ONLY' using errcode = 'P0001';
  end if;

  -- venda já ligada ao horário, mas o horário ficou como confirmado: só faltava concluir
  with c as (
    update public.appointments a set status = 'concluido'
    where a.status in ('pendente', 'confirmado')
      and a.day >= date '2026-12-01'
      and (a.day < v_hoje or (a.day = v_hoje and coalesce(public._hhmm_to_min_legacy(a.time), 0) <= v_min))
      and exists (select 1 from public.sales s where s.appointment_id = a.id)
    returning 1
  ) select count(*) into v_auto from c;

  select count(*) into v_tarde
  from public.appointments a
  where a.status in ('pendente', 'confirmado') and a.day = v_hoje
    and coalesce(public._hhmm_to_min_legacy(a.time), 0) > v_min;

  select coalesce(jsonb_agg(x order by x->>'day', x->>'time'), '[]'::jsonb) into v_lista
  from (
    select jsonb_build_object(
      'id', a.id, 'day', a.day, 'time', a.time,
      'client_name', a.client_name, 'client_phone', a.client_phone,
      'barber_id', a.barber_id, 'barber', b.name,
      'services', to_jsonb(coalesce(a.services, '{}'::text[])),
      'discount_price', a.discount_price, 'payment_status', a.payment_status,
      'em_andamento', a.iniciado_em is not null,
      'candidatas', coalesce((
        select jsonb_agg(v order by (v->>'mesmo_barbeiro')::boolean desc, v->>'time')
        from (
          select jsonb_build_object(
            'nota_id', s.nota_id,
            'client_name', max(s.client_name),
            'date', min(s.date),
            'time', min(s.time),
            'barber', max(sb.name),
            'mesmo_barbeiro', bool_or(s.barber_id = a.barber_id),
            'valor', coalesce((select sum(p.value) from public.sale_payments p where p.nota_id = s.nota_id),
                              sum(s.value))
          ) v
          from public.sales s
          left join public.barbers sb on sb.id = s.barber_id
          where s.nota_id is not null
            and s.date between a.day and v_hoje
            and coalesce(s.type, 'servico') not in ('produto', 'assinatura')
            and (
              -- mesmo barbeiro só no mesmo dia; telefone ou nome igual vale até hoje (venda lançada depois)
              (s.barber_id = a.barber_id and s.date = a.day)
              or (a.client_phone is not null and length(regexp_replace(a.client_phone, '\D', '', 'g')) >= 10
                  and right(regexp_replace(coalesce(s.client_phone, ''), '\D', '', 'g'), 10)
                    = right(regexp_replace(a.client_phone, '\D', '', 'g'), 10))
              or lower(btrim(coalesce(s.client_name, ''))) = lower(btrim(coalesce(a.client_name, '-')))
            )
          group by s.nota_id
          -- só nota que ainda não está ligada a nenhum horário
          having bool_and(s.appointment_id is null)
             and not exists (select 1 from public.sales s2 where s2.nota_id = s.nota_id and s2.appointment_id is not null)
          order by bool_or(s.barber_id = a.barber_id) desc, min(s.date), min(s.time)
          limit 6
        ) q
      ), '[]'::jsonb)
    ) x
    from public.appointments a
    left join public.barbers b on b.id = a.barber_id
    where a.status in ('pendente', 'confirmado')
      and a.day >= date '2026-12-01'
      and (a.day < v_hoje or (a.day = v_hoje and coalesce(public._hhmm_to_min_legacy(a.time), 0) <= v_min))
  ) t;

  return jsonb_build_object('pendentes', v_lista, 'mais_tarde', v_tarde, 'auto_concluidos', v_auto, 'hoje', v_hoje);
end;
$$;

create or replace function public.caixa_resolver_pendencia(p_appt bigint, p_acao text, p_nota bigint default null)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_a    public.appointments%rowtype;
begin
  if not exists (select 1 from public.barbers b where b.id = auth.uid() and b.role in ('admin', 'vendas')) then
    raise exception 'STAFF_ONLY' using errcode = 'P0001';
  end if;

  select * into v_a from public.appointments where id = p_appt for update;
  if not found then
    raise exception 'NOT_FOUND' using errcode = 'P0001';
  end if;
  -- outro aparelho já resolveu: não faz nada de novo
  if v_a.status not in ('pendente', 'confirmado') then
    return 'JA_RESOLVIDO';
  end if;

  if p_acao = 'nao_compareceu' then
    update public.appointments set status = 'nao_compareceu' where id = p_appt;
    return 'OK';
  end if;

  if p_acao = 'vincular' then
    if p_nota is null or not exists (select 1 from public.sales where nota_id = p_nota) then
      raise exception 'NOTA_NAO_ACHADA' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.sales where nota_id = p_nota and appointment_id is not null and appointment_id <> p_appt) then
      raise exception 'NOTA_JA_LIGADA' using errcode = 'P0001';
    end if;
    if exists (select 1 from public.sales where nota_id = p_nota and (date < v_a.day or date > v_hoje)) then
      raise exception 'NOTA_OUTRO_DIA' using errcode = 'P0001';
    end if;
    update public.sales set appointment_id = p_appt where nota_id = p_nota and appointment_id is null;
    update public.appointments set status = 'concluido' where id = p_appt;
    return 'OK';
  end if;

  raise exception 'ACAO_INVALIDA' using errcode = 'P0001';
end;
$$;

revoke all on function public.caixa_pendencias() from public, anon;
revoke all on function public.caixa_resolver_pendencia(bigint, text, bigint) from public, anon;
grant execute on function public.caixa_pendencias() to authenticated;
grant execute on function public.caixa_resolver_pendencia(bigint, text, bigint) to authenticated;
