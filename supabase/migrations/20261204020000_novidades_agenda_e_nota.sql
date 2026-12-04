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
     "d":"O número da nota agora vem do sistema e é único para todos os aparelhos. As notas novas começam em 1001. Antes cada aparelho contava sozinho e o mesmo número aparecia em dias diferentes."},
    {"g":"novo","t":"Caixa só fecha com os atendimentos baixados","a":["admin","recepcao"],
     "d":"Ao fechar o caixa aparece a lista dos horários que já passaram e não foram cobrados, de hoje e dos dias anteriores. Em cada um dá pra Receber (dinheiro, Pix, cartão), marcar Não compareceu ou escolher a venda em que ele já foi cobrado. Cada um sai da lista na hora e o fechamento libera quando zerar."},
    {"g":"melhor","t":"Horários antigos sem baixa foram fechados","a":["admin"],
     "d":"Os horários de julho a novembro que estavam parados como Confirmado foram marcados como concluídos, baixados no débito, sem lançar venda. O faturamento desses meses não mudou. Os de dezembro aparecem no fechamento do caixa pra baixar."},
    {"g":"corrigido","t":"Abertura do caixa usa só o troco","a":["admin","recepcao"],
     "d":"Ao abrir o caixa, o valor é só o troco que ficou na gaveta no último fechamento. O que foi pro cofre ou pro banco não volta mais pra conta da gaveta. Se colocar dinheiro a mais na gaveta, lance como Suprimento."},
    {"g":"melhor","t":"Clientes repetidos na carteira","a":["admin","barbeiro","recepcao"],
     "d":"Cadastros repetidos do mesmo cliente na carteira do barbeiro foram unidos, ficando o que tem telefone e com o Instagram e o e-mail do outro. Ao cadastrar alguém com o mesmo telefone e o mesmo primeiro nome, o sistema completa o cadastro que já existe em vez de criar outro. Logins de cliente não mudaram."}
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
