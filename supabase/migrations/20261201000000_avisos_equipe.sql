-- Fila de avisos do bot (Léo) ao barbeiro/equipe: pagamento confirmado e cancelamento de agendamento.
-- Quem preenche é o gatilho abaixo; quem lê e envia (service_role) é o servidor do WhatsApp. Ninguém do site acessa.
-- Rollback: drop trigger avisos_equipe_trg on public.appointments; drop function public._avisos_equipe_trg(); drop table public.avisos_equipe;
create table if not exists public.avisos_equipe (
  id bigserial primary key,
  appointment_id bigint not null,
  kind text not null check (kind in ('pago', 'cancelado', 'cancelado_pago')),
  created_at timestamptz not null default now(),
  sent_at timestamptz
);
create index if not exists avisos_equipe_pendentes on public.avisos_equipe (id) where sent_at is null;
alter table public.avisos_equipe enable row level security;   -- sem policy: só service_role

create or replace function public._avisos_equipe_trg()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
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
revoke execute on function public._avisos_equipe_trg() from public, anon, authenticated, service_role;

drop trigger if exists avisos_equipe_trg on public.appointments;
create trigger avisos_equipe_trg after update on public.appointments
  for each row execute function public._avisos_equipe_trg();
