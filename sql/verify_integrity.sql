\set ON_ERROR_STOP on
BEGIN;
DO $$
DECLARE uid bigint; mid bigint; sid bigint; before_count bigint; price_id bigint; plan_id_new bigint;
BEGIN
 INSERT INTO users(email,name) VALUES('sql-check-'||txid_current()||'@example.test','SQL check') RETURNING id INTO uid;
 INSERT INTO movies(title,release_year,duration_min) VALUES('SQL check '||txid_current(),2020,90) RETURNING id INTO mid;
 UPDATE movies SET description='changed' WHERE id=mid;
 IF NOT EXISTS(SELECT 1 FROM audit_log WHERE table_name='movies' AND operation='UPDATE' AND (new_data->>'id')::bigint=mid AND old_data->>'description'='' AND new_data->>'description'='changed') THEN RAISE EXCEPTION 'Movie audit failed'; END IF;
 PERFORM deposit(uid,100);
 SELECT count(*) INTO before_count FROM audit_log WHERE table_name='subscriptions';
 BEGIN
  PERFORM buy_subscription(uid,1);
  RAISE EXCEPTION 'Expected insufficient funds';
 EXCEPTION WHEN check_violation THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM subscriptions WHERE user_id=uid) OR (SELECT balance FROM wallets WHERE user_id=uid)<>100 OR (SELECT count(*) FROM wallet_transactions WHERE user_id=uid)<>1 OR (SELECT count(*) FROM audit_log WHERE table_name='subscriptions')<>before_count THEN RAISE EXCEPTION 'Purchase rollback failed'; END IF;
 PERFORM deposit(uid,400);
 sid:=buy_subscription(uid,1);
 IF NOT EXISTS(SELECT 1 FROM audit_log WHERE table_name='subscriptions' AND operation='INSERT' AND (new_data->>'id')::bigint=sid) THEN RAISE EXCEPTION 'Subscription audit failed'; END IF;
 IF (SELECT balance FROM wallets WHERE user_id=uid)<>201 THEN RAISE EXCEPTION 'Unexpected balance'; END IF;
 plan_id_new:=create_plan('SQL plan '||txid_current(),30,100);
 SELECT id INTO price_id FROM plan_prices WHERE plan_id=plan_id_new;
 BEGIN
  PERFORM change_plan_price(plan_id_new,10000000000,clock_timestamp()+interval '1 day');
  RAISE EXCEPTION 'Expected numeric overflow';
 EXCEPTION WHEN numeric_value_out_of_range THEN NULL;
 END;
 IF (SELECT valid_to FROM plan_prices WHERE id=price_id) IS NOT NULL OR (SELECT count(*) FROM plan_prices WHERE plan_id=plan_id_new)<>1 THEN RAISE EXCEPTION 'Price change rollback failed'; END IF;
 RAISE NOTICE 'Audit, successful purchase and both rollbacks: OK';
END $$;
ROLLBACK;
