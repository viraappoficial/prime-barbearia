-- "Me lembra daqui 7 dias": o cliente adiado volta sozinho na data combinada, com uma mensagem de lembrete própria.
-- crm_plano_marcar('adiado') passa a gravar a data (7 dias por padrão); o Léo grava a data que o cliente pediu.
-- Rollback: reaplicar crm_plano_dezembro (versão anterior de crm_plano_enfileirar e crm_plano_marcar).

create or replace function public.crm_plano_marcar(p_id bigint, p_etapa text, p_nota text default null)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public._plano_staff();
  if p_etapa not in ('novo','respondeu','agendou','adiado','recusou','numero_errado','chamar','descanso') then raise exception 'BAD_STAGE' using errcode = 'P0001'; end if;
  update public.crm_plano_alvos set etapa = p_etapa, nota = coalesce(p_nota, nota), updated_at = now(),
         proxima_acao = case when p_etapa = 'novo' then now() when p_etapa = 'adiado' then now() + interval '7 days' else proxima_acao end
   where id = p_id;
end $$;

do $$ declare d text;
begin
  d := pg_get_functiondef('public.crm_plano_enfileirar'::regproc);
  d := replace(d, 't3 text[] := array[',
    E't4 text[] := array[\n    ''Fala, {n}! Léo, da Prime 💈 Você pediu pra eu te lembrar do corte, lembra? Quer que eu veja um horário?'',\n    ''Oi {n}, é o Léo da Prime! Passando como combinado pra lembrar do seu corte. Qual dia fica bom pra você?''];\n  t3 text[] := array[');
  d := replace(d, E'  update public.crm_plano_alvos set etapa = ''novo'', tentativas = 0, proxima_acao = now(), updated_at = now()\n   where etapa = ''descanso''',
    E'  update public.crm_plano_alvos set etapa = ''novo'', tentativas = 0, proxima_acao = now(), nota = ''lembrete'', updated_at = now()\n   where etapa = ''adiado'' and proxima_acao is not null and proxima_acao <= now();\n  update public.crm_plano_alvos set etapa = ''novo'', tentativas = 0, proxima_acao = now(), updated_at = now()\n   where etapa = ''descanso''');
  d := replace(d, 'corpo := case r.etapa when ''novo'' then', 'corpo := case when r.nota = ''lembrete'' then t4[1 + floor(random() * array_length(t4, 1))::int] when r.etapa = ''novo'' then');
  d := replace(d, 'when ''tentativa1'' then t2[', 'when r.etapa = ''tentativa1'' then t2[');
  d := replace(d, 'tentativas = tentativas + 1, ultimo_contato = now(), updated_at = now(),', 'tentativas = tentativas + 1, ultimo_contato = now(), updated_at = now(), nota = case when nota = ''lembrete'' then null else nota end,');
  if position('lembrete' in d) = 0 or position('t4[1' in d) = 0 then raise exception 'substituição não aplicou'; end if;
  execute d;
end $$;
