-- Cupom e "Primeiro corte" só com os barbeiros marcados em barbers.aceita_promocao (a partir de 03/12/2026: Miguel e Caio; Nathan não).
-- Vale para agendamento NOVO ou que MUDE de barbeiro, de serviço ou de cupom; agendamentos que já existem não são mexidos.
-- A trava é no banco (gatilho appointments_promo_guard): site, Léo, encaixe e "Alterar" da equipe passam todos por ela.
-- Para liberar outro barbeiro: update public.barbers set aceita_promocao = true where id = '...';
-- Rollback: drop trigger appointments_promo_guard on public.appointments; drop function public._promo_barber_guard();
--           reaplicar barbers_public sem a coluna; alter table public.barbers drop column aceita_promocao;
alter table public.barbers add column if not exists aceita_promocao boolean not null default true;
update public.barbers set aceita_promocao = false where id = '745bd1c6-f5b0-412f-9011-07c4d789a80f';   -- Nathan

create or replace view public.barbers_public as
  select id, name, role, is_barber, hours, created_at, bio, experience, specialties, fun_fact, instagram_handle, photo_url, aceita_promocao
  from public.barbers;

create or replace function public._promo_barber_guard() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status not in ('pendente', 'confirmado') or new.barber_id is null then return new; end if;
  if (new.coupon_code is not null and btrim(new.coupon_code) <> '')
     or exists (select 1 from unnest(coalesce(new.services, '{}')) sv where lower(btrim(sv)) = 'primeiro corte') then
    if exists (select 1 from public.barbers b where b.id = new.barber_id and b.aceita_promocao = false) then
      raise exception 'PROMO_BARBER' using errcode = 'P0001';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists appointments_promo_guard on public.appointments;
create trigger appointments_promo_guard before insert or update of barber_id, services, coupon_code on public.appointments
  for each row execute function public._promo_barber_guard();
