-- Estorno de atendimento finalizado por engano (botão "Estornar" na Agenda).
-- Um passo só no banco (tudo ou nada), só admin: cancela a venda do atendimento no caixa ABERTO (mesmo sale_reverse do Caixa: o dinheiro sai
-- do caixa, fica o registro em sale_reversals) e devolve o horário para "confirmado" para ser iniciado e finalizado de novo.
-- Durante o estorno os gatilhos de aviso ficam quietos (app.estorno_atendimento = 'on'): senão o barbeiro receberia "cliente cancelou"
-- e o cliente receberia uma confirmação de horário que já estava marcado.
-- Erros (P0001): NOT_ADMIN, NOT_FOUND, NOT_CONCLUIDO, NO_OPEN_SESSION, FIADO_PAGO.
-- Rollback: drop function public.atendimento_estornar(bigint); e reaplicar _avisos_equipe_trg (20261201000000) e notify_appointment_confirmed sem a condição app.estorno_atendimento.

create or replace function public._avisos_equipe_trg() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(current_setting('app.estorno_atendimento', true), '') = 'on' then return new; end if;
  if new.payment_status = 'pago' and old.payment_status is distinct from 'pago' then
    insert into public.avisos_equipe (appointment_id, kind) values (new.id, 'pago');
  end if;
  if new.status = 'cancelado' and old.status is distinct from 'cancelado' then
    insert into public.avisos_equipe (appointment_id, kind)
    values (new.id, case when new.payment_status = 'pago' then 'cancelado_pago' else 'cancelado' end);
  end if;
  return new;
end;
$$;

do $$
declare d text; n text;
begin
  select pg_get_functiondef('public.notify_appointment_confirmed'::regproc) into d;
  n := replace(d, E'if NEW.status = ''confirmado'' and (OLD.status is distinct from ''confirmado'') then',
                  E'if NEW.status = ''confirmado'' and (OLD.status is distinct from ''confirmado'') and coalesce(current_setting(''app.estorno_atendimento'', true), '''') <> ''on'' then');
  if n = d then raise exception 'não achei a condição a trocar em notify_appointment_confirmed'; end if;
  execute n;
end $$;

create or replace function public.atendimento_estornar(p_appointment_id bigint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_admin uuid; v_st text; v_nota bigint; v_n int := 0;
begin
  v_admin := public._cs_require_admin();
  select status into v_st from public.appointments where id = p_appointment_id for update;
  if not found then raise exception 'NOT_FOUND' using errcode = 'P0001'; end if;
  if v_st <> 'concluido' then raise exception 'NOT_CONCLUIDO' using errcode = 'P0001'; end if;
  perform set_config('app.estorno_atendimento', 'on', true);
  for v_nota in select distinct s.nota_id from public.sales s where s.appointment_id = p_appointment_id and s.nota_id is not null loop
    perform public.sale_reverse(v_admin, v_nota, 'Erro de lançamento', 'Finalizado sem querer (estorno pela agenda)');
    v_n := v_n + 1;
  end loop;
  -- o atendimento já ocupava esse horário antes de ser finalizado: voltar a "confirmado" não cria conflito novo (e não pode falhar por
  -- causa de outro agendamento que já estava sobreposto), então a trava de sobreposição é dispensada só neste passo
  perform set_config('app.encaixe_force', 'on', true);
  update public.appointments set status = 'confirmado', iniciado_em = null where id = p_appointment_id;
  perform set_config('app.encaixe_force', 'off', true);
  perform set_config('app.estorno_atendimento', 'off', true);
  return jsonb_build_object('ok', true, 'vendas', v_n);
end;
$$;
revoke all on function public.atendimento_estornar(bigint) from public, anon;
grant execute on function public.atendimento_estornar(bigint) to authenticated;
