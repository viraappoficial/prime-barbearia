-- Aviso de novidades: faixa "Tem atualização do sistema" quando sai versão nova com a página aberta.
-- Entra na novidade de hoje (mesma regra da 20261204020000). Reaplicar não duplica: confere pelo título.
do $$
declare
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
  v_id bigint;
  v_itens jsonb := '[
    {"g":"melhor","t":"Aviso quando o sistema é atualizado","a":["admin","barbeiro","recepcao"],
     "d":"Se o sistema for atualizado enquanto a página está aberta, aparece uma faixa verde embaixo pedindo pra atualizar. É só tocar nela. Assim ninguém fica usando a versão antiga sem saber."}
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
