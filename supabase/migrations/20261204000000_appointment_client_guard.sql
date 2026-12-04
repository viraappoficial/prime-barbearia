-- Já aplicada direto no banco de produção em 04/12/2026; este arquivo deixa a mudança registrada no repositório.
-- Reaplicar é seguro: create or replace + drop trigger if exists.

-- Trava: cliente logado só pode cancelar e avaliar o próprio agendamento.
-- Vale só para chamadas diretas do app (papel authenticated/anon) de quem não é da equipe.
-- Funções do banco (security definer), webhooks e o servidor (service_role) não passam por aqui.
create or replace function public._appointment_client_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_staff boolean;
  v_new jsonb;
  v_old jsonb;
  v_livres text[] := array['status','rating','rating_comment','rating_by'];
  k text;
begin
  if current_user not in ('authenticated', 'anon') then
    return new;
  end if;
  v_staff := exists (select 1 from public.barbers b where b.id = auth.uid());
  if v_staff then
    return new;
  end if;

  if tg_op = 'INSERT' then
    -- agendamento novo do cliente sempre nasce pendente e sem pagamento
    new.status := 'pendente';
    new.payment_status := 'nenhum';
    new.reserved_until := null;
    new.is_encaixe := false;
    new.iniciado_em := null;
    new.rating := null; new.rating_comment := null; new.rating_by := null;
    new.client_rating := null; new.client_rating_comment := null; new.barber_reply := null;
    new.reminder_sent_at := null;
    return new;
  end if;

  -- UPDATE: fora status e avaliação, nada muda
  v_new := to_jsonb(new);
  v_old := to_jsonb(old);
  foreach k in array v_livres loop
    v_new := v_new - k;
    v_old := v_old - k;
  end loop;
  if v_new is distinct from v_old then
    raise exception 'CLIENT_FORBIDDEN' using errcode = 'P0001', detail = 'Cliente só pode cancelar ou avaliar o agendamento.';
  end if;

  if new.status is distinct from old.status then
    if new.status = 'cancelado' and old.status in ('pendente', 'confirmado') then
      null;
    elsif new.status = 'concluido' and old.status = 'confirmado'
          and old.day <= (now() at time zone 'America/Sao_Paulo')::date then
      null;
    else
      raise exception 'CLIENT_FORBIDDEN' using errcode = 'P0001', detail = 'Mudança de status não permitida para o cliente.';
    end if;
  end if;

  if (new.rating, new.rating_comment, new.rating_by) is distinct from (old.rating, old.rating_comment, old.rating_by) then
    if new.status <> 'concluido' then
      raise exception 'CLIENT_FORBIDDEN' using errcode = 'P0001', detail = 'Avaliação só depois do atendimento.';
    end if;
    if new.rating is not null and (new.rating < 1 or new.rating > 5) then
      raise exception 'CLIENT_FORBIDDEN' using errcode = 'P0001', detail = 'Nota de 1 a 5.';
    end if;
    if new.rating_by is not null and new.rating_by <> 'cliente' then
      raise exception 'CLIENT_FORBIDDEN' using errcode = 'P0001', detail = 'Avaliação do cliente.';
    end if;
  end if;

  return new;
end;
$$;

revoke execute on function public._appointment_client_guard() from public, anon, authenticated;

drop trigger if exists appointments_aa_client_guard on public.appointments;
create trigger appointments_aa_client_guard
  before insert or update on public.appointments
  for each row execute function public._appointment_client_guard();
