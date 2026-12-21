\getenv app_password APP_DB_PASSWORD

CREATE ROLE cinema_app LOGIN PASSWORD :'app_password';

REVOKE CREATE ON SCHEMA public FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION deposit(bigint,numeric),buy_subscription(bigint,bigint),record_watch(bigint,bigint,integer),change_plan_price(bigint,numeric,timestamptz),refresh_popularity(),create_plan(text,integer,numeric),require_active_user(bigint),create_wallet(),apply_wallet_entry(),validate_watch(),validate_review(),validate_favorite(),audit_changes() FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO cinema_app;
GRANT SELECT ON users,wallets,movies,genres,movie_genres,subscription_plans,plan_prices,subscriptions,wallet_transactions,watch_history,reviews,favorites TO cinema_app;
GRANT SELECT ON current_subscriptions,movie_ratings,movie_popularity,catalog,users_without_subscription,popular_genres,genre_ranking,monthly_revenue,user_activity,repeat_viewers,high_balance TO cinema_app;
GRANT INSERT(email,name), UPDATE(name,email,active) ON users TO cinema_app;
GRANT INSERT(title,release_year,duration_min,description,available,age_limit), UPDATE(title,release_year,duration_min,description,available,age_limit) ON movies TO cinema_app;
GRANT INSERT(name),UPDATE(name),DELETE ON genres TO cinema_app;
GRANT INSERT,DELETE ON movie_genres TO cinema_app;
GRANT UPDATE(name,duration_days,active) ON subscription_plans TO cinema_app;
GRANT INSERT(user_id,movie_id,rating,body), UPDATE(rating,body),DELETE ON reviews TO cinema_app;
GRANT INSERT(user_id,movie_id),DELETE ON favorites TO cinema_app;
GRANT USAGE ON SEQUENCE users_id_seq,movies_id_seq,genres_id_seq TO cinema_app;
GRANT EXECUTE ON FUNCTION deposit(bigint,numeric),buy_subscription(bigint,bigint),record_watch(bigint,bigint,integer),change_plan_price(bigint,numeric,timestamptz),refresh_popularity(),create_plan(text,integer,numeric),require_active_user(bigint) TO cinema_app;
ALTER FUNCTION create_wallet() SECURITY DEFINER;
ALTER FUNCTION create_wallet() SET search_path=public,pg_temp;
ALTER FUNCTION audit_changes() SECURITY DEFINER;
ALTER FUNCTION audit_changes() SET search_path=public,pg_temp;
