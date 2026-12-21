CREATE INDEX watch_user_time_idx ON watch_history(user_id,watched_at DESC);
CREATE INDEX watch_movie_time_idx ON watch_history(movie_id,watched_at);
CREATE INDEX watch_time_idx ON watch_history(watched_at);
