\if :{?events_per_subscription}
\else
\set events_per_subscription 600
\endif
DO $$ BEGIN
 IF (SELECT count(*) FROM subscriptions WHERE ends_at<now())<100 OR
    (SELECT count(*) FROM subscriptions WHERE starts_at<=now()-interval '10 days' AND ends_at>now())<100 THEN
  RAISE EXCEPTION 'Need at least 100 historical and 100 current subscriptions; reset fresh demo database';
 END IF;
END $$;
WITH chosen AS (
 (SELECT * FROM subscriptions WHERE ends_at<now() ORDER BY id LIMIT 100)
 UNION ALL
 (SELECT * FROM subscriptions WHERE starts_at<=now()-interval '10 days' AND ends_at>now() ORDER BY id LIMIT 100)
)
INSERT INTO watch_history(user_id,movie_id,watched_at,minutes)
SELECT s.user_id,1+(i*17+s.user_id)%100,
       s.starts_at+(least(s.ends_at,now())-s.starts_at)*((i-0.5)/(:events_per_subscription)::numeric),20+i%60
FROM chosen s CROSS JOIN generate_series(1,:events_per_subscription) i;
DO $$ BEGIN
 IF (SELECT count(*) FROM watch_history)<100000 THEN
  RAISE EXCEPTION 'Need fresh seed with 200 historical/current subscriptions';
 END IF;
END $$;
ANALYZE watch_history;
