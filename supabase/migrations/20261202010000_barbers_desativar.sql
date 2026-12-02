-- "Remover" da equipe passa a DESATIVAR: o cadastro do barbeiro está preso ao login (auth.users, ON DELETE CASCADE) e a dezenas de registros de
-- histórico (vendas, pagamentos, clientes, agendamentos), então apagar nunca funcionou. Desativar tira o acesso e a pessoa das listas e mantém o histórico.
-- Rollback: update public.barbers set role='barbeiro' where role='inativo'; update auth.users set banned_until=null where id=<id>; drop function public.barbers_desativar(uuid);
create or replace function public.barbers_desativar(p_id uuid) returns jsonb language plpgsql security definer set search_path = public, auth as $$
declare v_alvo public.barbers%rowtype; v_futuros int; v_banido boolean := true;
begin
  perform public._leo_admin();
  if p_id = auth.uid() then raise exception 'SELF' using errcode = 'P0001'; end if;
  select * into v_alvo from public.barbers where id = p_id;
  if not found then raise exception 'NOT_FOUND' using errcode = 'P0001'; end if;
  if v_alvo.role = 'admin' and (select count(*) from public.barbers where role = 'admin' and id <> p_id) = 0 then
    raise exception 'LAST_ADMIN' using errcode = 'P0001';
  end if;
  update public.barbers set role = 'inativo', is_barber = false where id = p_id;
  delete from public.push_subscriptions where barber_id = p_id;
  begin update auth.users set banned_until = 'infinity'::timestamptz where id = p_id;
  exception when others then v_banido := false; end;
  select count(*) into v_futuros from public.appointments where barber_id = p_id and status in ('pendente','confirmado') and day >= current_date;
  return jsonb_build_object('ok', true, 'futuros', v_futuros, 'login_bloqueado', v_banido);
end $$;
revoke execute on function public.barbers_desativar(uuid) from public, anon;
grant execute on function public.barbers_desativar(uuid) to authenticated;
