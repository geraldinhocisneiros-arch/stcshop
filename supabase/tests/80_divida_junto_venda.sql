-- Rode depois de todas as migrations e dos testes 10 a 70.
-- Cliente deve 160, compra um grip de 39,90 e passa tudo no crédito.
\set ON_ERROR_STOP 1
select set_config('test.uid','11111111-1111-1111-1111-111111111111',false);
update shop_cash_sessions set status='fechado', closed_at=now() where status='aberto';
select shop_open_cash(0) as caixa \gset
update shop_products set promo_price=null, promo_until=null, stock_qty=50 where id='aaaaaaaa-0000-0000-0000-000000000001';
select set_config('test.uid','22222222-2222-2222-2222-222222222222',false);  -- vendedor
insert into shop_customers (id,name) values ('cccccccc-0000-0000-0000-000000000080','Davi Barros');
select set_config('test.uid','11111111-1111-1111-1111-111111111111',false);
select shop_customer_adjust('cccccccc-0000-0000-0000-000000000080','ajuste_debito',160,'saldo anterior') is not null as divida;
select set_config('test.uid','22222222-2222-2222-2222-222222222222',false);
-- pagamento não fecha compra + dívida: bloqueia
do $$ begin perform shop_finalize_sale('[{"product_id":"aaaaaaaa-0000-0000-0000-000000000001","qty":1,"unit_price":39.9}]','[{"method":"credito","amount":39.9}]',0,null,null,null,'cccccccc-0000-0000-0000-000000000080',160);
  raise exception 'devia falhar'; exception when others then raise notice 'nao fecha: %', sqlerrm; end $$;
-- receber mais do que ele deve: bloqueia
do $$ begin perform shop_finalize_sale('[{"product_id":"aaaaaaaa-0000-0000-0000-000000000001","qty":1,"unit_price":39.9}]','[{"method":"credito","amount":239.9}]',0,null,null,null,'cccccccc-0000-0000-0000-000000000080',200);
  raise exception 'devia falhar'; exception when others then raise notice 'a mais: %', sqlerrm; end $$;
-- pagar dívida lançando na conta: bloqueia
do $$ begin perform shop_finalize_sale('[{"product_id":"aaaaaaaa-0000-0000-0000-000000000001","qty":1,"unit_price":39.9}]','[{"method":"conta","amount":199.9}]',0,null,null,null,'cccccccc-0000-0000-0000-000000000080',160);
  raise exception 'devia falhar'; exception when others then raise notice 'conta: %', sqlerrm; end $$;
-- dívida sem cliente: bloqueia
do $$ begin perform shop_finalize_sale('[{"product_id":"aaaaaaaa-0000-0000-0000-000000000001","qty":1,"unit_price":39.9}]','[{"method":"credito","amount":199.9}]',0,null,null,null,null,160);
  raise exception 'devia falhar'; exception when others then raise notice 'sem cliente: %', sqlerrm; end $$;
select s->'receipts' as recebido_antes, s->'expected'->'credito' as credito_antes from shop_cash_summary(:'caixa') s;
-- o caso real: 199,90 no crédito = 160 de dívida + 39,90 do grip
select shop_finalize_sale('[{"product_id":"aaaaaaaa-0000-0000-0000-000000000001","qty":1,"unit_price":39.9}]',
  '[{"method":"credito","amount":199.9}]',0,null,null,null,'cccccccc-0000-0000-0000-000000000080',160) as r \gset
select :'r'::jsonb->>'total' as total_venda, :'r'::jsonb->>'debt_paid' as divida_paga;
select method, amount from shop_sale_payments where sale_id = (:'r'::jsonb->>'id')::uuid;
select list_price is not null as tem_preco_tabela from shop_sale_items where sale_id = (:'r'::jsonb->>'id')::uuid;
select kind, amount, method, notes from shop_customer_entries where customer_id='cccccccc-0000-0000-0000-000000000080' order by created_at;
select balance as saldo_davi from shop_customer_balances where customer_id='cccccccc-0000-0000-0000-000000000080';
select s->'receipts' as recebido_depois, s->'expected'->'credito' as credito_depois from shop_cash_summary(:'caixa') s;
-- editar a venda (troca para PIX): a dívida paga continua paga, saldo segue 0
select shop_edit_sale((:'r'::jsonb->>'id')::uuid,'[{"product_id":"aaaaaaaa-0000-0000-0000-000000000001","qty":1,"unit_price":39.9}]',
  '[{"method":"pix","amount":39.9}]',0,'cccccccc-0000-0000-0000-000000000080',null,'trocou forma')->>'total' as editada;
select balance as saldo_apos_editar from shop_customer_balances where customer_id='cccccccc-0000-0000-0000-000000000080';
-- misto: deve 50, compra 39,90; 60 no PIX + 29,90 em dinheiro -> dívida sai do PIX
select set_config('test.uid','11111111-1111-1111-1111-111111111111',false);
select shop_customer_adjust('cccccccc-0000-0000-0000-000000000080','ajuste_debito',50,'nova') is not null;
select shop_finalize_sale('[{"product_id":"aaaaaaaa-0000-0000-0000-000000000001","qty":1,"unit_price":39.9}]',
  '[{"method":"pix","amount":60},{"method":"dinheiro","amount":29.9}]',0,null,null,null,'cccccccc-0000-0000-0000-000000000080',50)->>'id' as v2 \gset
select method, amount from shop_sale_payments where sale_id = :'v2' order by method;
select method, amount from shop_customer_entries where sale_id = :'v2' and kind = 'pagamento';
-- cancelar a venda: só a compra volta; a dívida paga continua paga
select shop_cancel_sale(:'v2','teste');
select balance as saldo_apos_cancelar from shop_customer_balances where customer_id='cccccccc-0000-0000-0000-000000000080';
