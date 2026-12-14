CREATE FUNCTION require_active_user(p_user bigint) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
BEGIN
 PERFORM 1 FROM users WHERE id=p_user AND active FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Active user required' USING ERRCODE='23514'; END IF;
END $$;

CREATE FUNCTION create_wallet() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN INSERT INTO wallets(user_id) VALUES(NEW.id); RETURN NEW; END $$;
CREATE TRIGGER user_wallet AFTER INSERT ON users FOR EACH ROW EXECUTE FUNCTION create_wallet();

CREATE FUNCTION apply_wallet_entry() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.kind='purchase' AND NOT EXISTS(SELECT 1 FROM subscriptions WHERE id=NEW.subscription_id AND user_id=NEW.user_id AND paid_price=-NEW.amount) THEN
  RAISE EXCEPTION 'Payment does not match subscription' USING ERRCODE='23514';
 END IF;
 UPDATE wallets SET balance=balance+NEW.amount WHERE user_id=NEW.user_id AND balance+NEW.amount>=0;
 IF NOT FOUND THEN RAISE EXCEPTION 'Insufficient funds or missing wallet' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER wallet_entry BEFORE INSERT ON wallet_transactions FOR EACH ROW EXECUTE FUNCTION apply_wallet_entry();

CREATE FUNCTION validate_watch() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 PERFORM require_active_user(NEW.user_id);
 PERFORM 1 FROM movies WHERE id=NEW.movie_id AND available AND duration_min>=NEW.minutes FOR SHARE;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'Movie unavailable or invalid duration' USING ERRCODE='23514';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM subscriptions WHERE user_id=NEW.user_id AND starts_at<=NEW.watched_at AND ends_at>NEW.watched_at) THEN
  RAISE EXCEPTION 'Active subscription required' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER check_watch BEFORE INSERT OR UPDATE ON watch_history FOR EACH ROW EXECUTE FUNCTION validate_watch();
CREATE FUNCTION validate_review() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 PERFORM require_active_user(NEW.user_id);
 IF NOT EXISTS(SELECT 1 FROM watch_history WHERE user_id=NEW.user_id AND movie_id=NEW.movie_id) THEN
  RAISE EXCEPTION 'Watch movie before reviewing' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER check_review BEFORE INSERT OR UPDATE ON reviews FOR EACH ROW EXECUTE FUNCTION validate_review();

CREATE FUNCTION audit_changes() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 INSERT INTO audit_log(table_name,operation,old_data,new_data) VALUES(TG_TABLE_NAME,TG_OP, CASE WHEN TG_OP<>'INSERT' THEN to_jsonb(OLD) END, CASE WHEN TG_OP<>'DELETE' THEN to_jsonb(NEW) END);
 IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW;
END $$;
CREATE TRIGGER audit_movies AFTER INSERT OR UPDATE OR DELETE ON movies FOR EACH ROW EXECUTE FUNCTION audit_changes();
CREATE TRIGGER audit_subscriptions AFTER INSERT OR UPDATE OR DELETE ON subscriptions FOR EACH ROW EXECUTE FUNCTION audit_changes();

CREATE FUNCTION deposit(p_user bigint,p_amount numeric) RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE result numeric;
BEGIN
 PERFORM require_active_user(p_user);
 IF p_amount IS NULL OR p_amount='NaN'::numeric OR p_amount<=0 OR p_amount<>round(p_amount,2) THEN RAISE EXCEPTION 'Invalid amount' USING ERRCODE='23514'; END IF;
 INSERT INTO wallet_transactions(user_id,amount,kind) VALUES(p_user,p_amount,'deposit');
 SELECT balance INTO result FROM wallets WHERE user_id=p_user; RETURN result;
END $$;
CREATE FUNCTION buy_subscription(p_user bigint,p_plan bigint) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE cost numeric; days int; start_time timestamptz; result bigint;
BEGIN
 PERFORM require_active_user(p_user);
 PERFORM 1 FROM wallets WHERE user_id=p_user FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Wallet not found' USING ERRCODE='23503'; END IF;
 PERFORM 1 FROM subscription_plans WHERE id=p_plan AND active FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Active plan required' USING ERRCODE='23514'; END IF;
 start_time:=clock_timestamp();
 SELECT p.price,s.duration_days INTO cost,days FROM plan_prices p JOIN subscription_plans s ON s.id=p.plan_id WHERE p.plan_id=p_plan AND tstzrange(p.valid_from,p.valid_to,'[)') @> start_time;
 IF NOT FOUND THEN RAISE EXCEPTION 'No current plan price' USING ERRCODE='23514'; END IF;
 INSERT INTO subscriptions(user_id,plan_id,paid_price,starts_at,ends_at) VALUES(p_user,p_plan,cost,start_time,start_time+make_interval(days=>days)) RETURNING id INTO result;
 INSERT INTO wallet_transactions(user_id,amount,kind,subscription_id) VALUES(p_user,-cost,'purchase',result);
 RETURN result;
END $$;
CREATE FUNCTION change_plan_price(p_plan bigint,p_price numeric,p_from timestamptz) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE result bigint;
BEGIN
 PERFORM 1 FROM subscription_plans WHERE id=p_plan AND active FOR UPDATE;
 IF NOT FOUND OR p_from IS NULL OR p_price IS NULL OR p_price='NaN'::numeric OR p_from<clock_timestamp() OR p_price<=0 OR p_price<>round(p_price,2) THEN RAISE EXCEPTION 'Invalid price change' USING ERRCODE='23514'; END IF;
 UPDATE plan_prices SET valid_to=p_from WHERE plan_id=p_plan AND valid_to IS NULL AND valid_from<p_from;
 IF NOT FOUND THEN RAISE EXCEPTION 'No open price period' USING ERRCODE='23514'; END IF;
 INSERT INTO plan_prices(plan_id,price,valid_from) VALUES(p_plan,p_price,p_from) RETURNING id INTO result; RETURN result;
END $$;
CREATE FUNCTION record_watch(p_user bigint,p_movie bigint,p_minutes int) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE result bigint;
BEGIN INSERT INTO watch_history(user_id,movie_id,minutes,watched_at) VALUES(p_user,p_movie,p_minutes,clock_timestamp()) RETURNING id INTO result; RETURN result; END $$;
CREATE FUNCTION create_plan(p_name text,p_days integer,p_price numeric) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE result bigint;
BEGIN
 IF p_price IS NULL OR p_price='NaN'::numeric OR p_price<=0 OR p_price<>round(p_price,2) THEN RAISE EXCEPTION 'Invalid price' USING ERRCODE='23514'; END IF;
 INSERT INTO subscription_plans(name,duration_days) VALUES(p_name,p_days) RETURNING id INTO result;
 INSERT INTO plan_prices(plan_id,price,valid_from) VALUES(result,p_price,clock_timestamp());
 RETURN result;
END $$;
CREATE FUNCTION validate_favorite() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN PERFORM require_active_user(NEW.user_id); RETURN NEW; END $$;
CREATE TRIGGER check_favorite BEFORE INSERT OR UPDATE ON favorites FOR EACH ROW EXECUTE FUNCTION validate_favorite();
CREATE VIEW current_subscriptions AS SELECT s.*,p.name AS plan_name FROM subscriptions s JOIN subscription_plans p ON p.id=s.plan_id WHERE tstzrange(s.starts_at,s.ends_at,'[)') @> now();
CREATE VIEW movie_ratings AS SELECT m.id,m.title,count(r.rating) AS review_count,round(avg(r.rating),2) AS avg_rating FROM movies m LEFT JOIN reviews r ON m.id=r.movie_id GROUP BY m.id;
CREATE MATERIALIZED VIEW movie_popularity AS SELECT m.id,m.title,count(w.id) AS views,coalesce(sum(w.minutes),0) AS total_minutes FROM movies m LEFT JOIN watch_history w ON w.movie_id=m.id GROUP BY m.id;
CREATE FUNCTION refresh_popularity() RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$ BEGIN REFRESH MATERIALIZED VIEW movie_popularity; END $$;
