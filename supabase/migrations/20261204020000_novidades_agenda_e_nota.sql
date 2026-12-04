-- Aviso de novidades desta atualização (tela Novidades, aparece quando a pessoa entra no sistema).
-- Uma novidade por dia: se já tem uma publicada hoje, os itens entram nela; senão cria uma nova.
-- Reaplicar não duplica: confere pelo título do item.
do $$
declare
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_id bigint;
  v_itens jsonb := '[
    {"g":"corrigido","t":"Fechar no caixa conclui o horário da agenda","a":["admin","barbeiro","recepcao"],
     "d":"Quando o atendimento é fechado no Atendimento, o sistema acha o horário que o cliente tinha marcado com aquele barbeiro no dia e marca como concluído. Não cria mais um segundo atendimento, e o horário marcado não fica parado como Confirmado."},
    {"g":"corrigido","t":"Finalizar atendimento pela agenda","a":["admin","barbeiro","recepcao"],
     "d":"O botão Finalizar atendimento da agenda agora conclui o horário mesmo se você fechar a janela de avaliação do cliente."},
    {"g":"corrigido","t":"Número da nota não repete mais","a":["admin","recepcao"],
     "d":"O número da nota agora vem do sistema e é único para todos os aparelhos. As notas novas começam em 1001. Antes cada aparelho contava sozinho e o mesmo número aparecia em dias diferentes."}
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
