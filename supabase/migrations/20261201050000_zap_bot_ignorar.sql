-- Contato pessoal (família, amigo) que o Léo não deve atender: marca no contato, respeitada pelo bot (situacao.ignorado).
-- Rollback: drop function public.zap_bot_ignorar(text, boolean); alter table public.whatsapp_contacts drop column bot_ignorar;
alter table public.whatsapp_contacts add column if not exists bot_ignorar boolean not null default false;

create or replace function public.zap_bot_ignorar(p_chat_id text, p_ignorar boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v_role text;
begin
  select b.role into v_role from public.barbers b where b.id = auth.uid();
  if v_role is null then raise exception 'NOT_ALLOWED' using errcode = 'P0001'; end if;
  insert into public.whatsapp_contacts (chat_id, bot_ignorar) values (p_chat_id, p_ignorar)
  on conflict (chat_id) do update set bot_ignorar = excluded.bot_ignorar;
end $$;
revoke execute on function public.zap_bot_ignorar(text, boolean) from public, anon;
grant execute on function public.zap_bot_ignorar(text, boolean) to authenticated;
