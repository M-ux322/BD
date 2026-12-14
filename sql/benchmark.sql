\set ON_ERROR_STOP on
\pset pager off
SELECT version(), current_setting('shared_buffers') AS shared_buffers;
BEGIN;
DROP INDEX IF EXISTS watch_user_time_idx;
DROP INDEX IF EXISTS watch_movie_time_idx;
DROP INDEX IF EXISTS watch_time_idx;
\ir benchmark_data.sql
SELECT count(*) AS benchmark_rows FROM watch_history;

CREATE TEMP TABLE bench_queries (id int PRIMARY KEY, label text, sql text) ON COMMIT DROP;
INSERT INTO bench_queries VALUES
(1,'History by user','SELECT * FROM watch_history WHERE user_id=1 ORDER BY watched_at DESC LIMIT 20'),
(2,'Movie views for period','SELECT count(*) FROM watch_history WHERE movie_id=5 AND watched_at>=now()-interval ''100 days'''),
(3,'Recent activity','SELECT movie_id,sum(minutes) FROM watch_history WHERE watched_at>=now()-interval ''1 day'' GROUP BY movie_id');
CREATE TEMP TABLE bench_results (phase text, query_id int, plan jsonb) ON COMMIT DROP;

CREATE FUNCTION pg_temp.measure(p_phase text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE q record; result jsonb;
BEGIN
 FOR q IN SELECT * FROM bench_queries ORDER BY id LOOP
  EXECUTE 'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) '||q.sql INTO result;
  EXECUTE 'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON) '||q.sql INTO result;
  INSERT INTO bench_results VALUES(p_phase,q.id,result);
 END LOOP;
END $$;
SELECT pg_temp.measure('before');
\ir 07_indexes.sql
ANALYZE watch_history;
SELECT pg_temp.measure('after');

WITH metrics AS (
 SELECT phase,query_id,(plan->0->>'Execution Time')::numeric AS ms,
        plan->0->'Plan'->>'Shared Hit Blocks' AS hits,
        plan->0->'Plan'->>'Shared Read Blocks' AS reads
 FROM bench_results
)
SELECT q.label,b.ms AS before_ms,a.ms AS after_ms,
       round(b.ms/nullif(a.ms,0),2) AS speedup,
       b.hits AS before_hits,a.hits AS after_hits,
       b.reads AS before_reads,a.reads AS after_reads
FROM bench_queries q
JOIN metrics b ON b.query_id=q.id AND b.phase='before'
JOIN metrics a ON a.query_id=q.id AND a.phase='after'
ORDER BY q.id;
SELECT q.label,r.phase,jsonb_pretty(r.plan) AS execution_plan
FROM bench_results r JOIN bench_queries q ON q.id=r.query_id
ORDER BY q.id, CASE WHEN r.phase='before' THEN 0 ELSE 1 END;
ROLLBACK;
