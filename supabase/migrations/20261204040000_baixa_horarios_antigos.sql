-- Decisão do Gabriel (04/12/2026): os horários de julho a novembro que ficaram parados como
-- confirmado saem como concluídos, baixados no débito, SEM lançar venda nem pagamento
-- (não entra nada no faturamento nem no DRE). Os de dezembro ficam como estão e aparecem
-- no fechamento do caixa pra serem baixados (ex.: 603 Neytan 02/12, 576 Pedro Yuri 03/12).
-- Lista fechada de ids, conferida em 04/12/2026 (83 horários). Só mexe em quem ainda está aberto.
-- O 17 já tinha venda ligada: só conclui, sem a observação de "sem venda". Reaplicar é seguro.
update public.appointments
set status = 'concluido',
    notes  = case when exists (select 1 from public.sales s where s.appointment_id = appointments.id)
                  then notes
                  else concat_ws(' · ', nullif(btrim(notes), ''),
                         'Baixado no débito em 04/12/2026 (ajuste de horário antigo, sem venda lançada)')
             end
where status in ('pendente', 'confirmado')
  and day between date '2026-07-01' and date '2026-11-30'
  and id in (16,17,56,58,62,64,65,66,70,71,72,75,76,77,78,79,80,81,82,83,84,85,86,88,97,98,99,100,
             101,102,104,105,106,109,110,111,112,113,128,129,130,141,142,157,158,221,234,258,259,260,
             268,272,313,314,331,356,377,378,379,386,387,388,389,396,424,456,464,465,473,482,487,488,
             496,500,501,506,507,517,518,519,520,532,557);
