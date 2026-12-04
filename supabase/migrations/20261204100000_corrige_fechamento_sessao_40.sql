-- Correção pedida pelo Gabriel em 04/12/2026 ("sim"): o fechamento da sessão 40 (04/12 16:15) foi lançado
-- com R$ 34 contados, mas a gaveta tinha R$ 144,90 (contados por ele logo depois, na abertura).
-- Isso registrou uma falta de R$ 144,90 e troco de R$ 34; a sessão 41 abriu com R$ 34.
-- Corrige: sessão 40 contado R$ 144,90, troco R$ 144,90, falta R$ 34 (esperado R$ 178,90);
-- sessão 41 abre com R$ 144,90 (igual ao troco). Nada foi pro cofre nesse fechamento.
-- Só mexe se os valores ainda forem os errados, então reaplicar não faz nada.
update public.cash_sessions
   set counted_cash = 144.90, carry_amount = 144.90, difference = 144.90 - expected_cash,
       close_note = concat_ws(' | ', nullif(close_note, ''), 'Corrigido em 04/12: contado era R$ 144,90, foi lançado R$ 34')
 where id = 40 and counted_cash = 34 and carry_amount = 34 and expected_cash = 178.90;

update public.cash_closures
   set counted_value = 144.90, difference = 144.90 - expected_value
 where cash_session_id = 40 and counted_value = 34 and expected_value = 178.90;

update public.cash_sessions
   set opening_amount = 144.90, expected_opening = 144.90, opening_difference = 0,
       opening_note = concat_ws(' | ', nullif(opening_note, ''), 'Corrigido em 04/12: gaveta tinha R$ 144,90')
 where id = 41 and opening_amount = 34 and expected_opening = 34 and closed_at is null;
