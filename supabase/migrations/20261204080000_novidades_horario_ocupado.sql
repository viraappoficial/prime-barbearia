-- Aviso de novidades: horário ocupado com X no site e Léo conferindo o horário antes do resumo.
-- Entra na novidade de hoje (mesma regra da 20261204020000). Reaplicar não duplica: confere pelo título.
do $$
declare
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_id bigint;
  v_itens jsonb := '[
    {"g":"corrigido","t":"Agendamento pelo site mostra só horário livre","a":["admin","barbeiro","recepcao"],
     "d":"O site oferecia ao cliente horários que já estavam marcados e só na hora de reservar dizia que o horário tinha acabado de ser ocupado. Agora a lista usa a agenda completa do barbeiro, e o horário já marcado aparece com um X, sem dar pra escolher."},
    {"g":"melhor","t":"Léo confere o horário antes de pedir a confirmação","a":["admin","barbeiro","recepcao"],
     "d":"Quando o cliente escolhe um horário, o Léo confere na hora se ele ainda está livre antes de mostrar o resumo. Se alguém marcou nesse meio tempo, ele já avisa e oferece os horários que sobraram, em vez de pedir confirmação de um horário ocupado."}
  ]'::jsonb;
  v_novos jsonb;
begin
  select id into v_id from public.novidades where data = v_hoje and publicada order by id desc limit 1;
  if v_id is null then
    insert into public.novidades (data, titulo, resumo, itens, publicada)
    values (v_hoje, 'Novidades de hoje', 'O que mudou hoje. Só aparece o que vale para o seu perfil.', v_itens, true);
  else
    select coalesce(jsonb_agg(i), '[]'::jsonb) into v_novos
    from jsonb_array_elements(v_itens) i
    where not exists (
      select 1 from public.novidades n, jsonb_array_elements(n.itens) e
      where n.id = v_id and e->>'t' = i->>'t'
    );
    update public.novidades set itens = itens || v_novos where id = v_id;
  end if;
end $$;
