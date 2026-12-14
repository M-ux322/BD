BEGIN;
INSERT INTO genres(name) VALUES ('Драма'),('Комедия'),('Фантастика'),('Детектив'),('Приключения');
INSERT INTO subscription_plans(name,duration_days) VALUES ('Месяц',30),('Квартал',90);
INSERT INTO plan_prices(plan_id,price,valid_from,valid_to) VALUES (1,199,now()-interval '2 years',now()-interval '1 year'),(2,499,now()-interval '2 years',now()-interval '1 year');
INSERT INTO plan_prices(plan_id,price,valid_from) VALUES (1,299,now()-interval '1 year'),(2,699,now()-interval '1 year');
INSERT INTO users(email,name,created_at) SELECT 'user'||i||'@example.test','Пользователь '||i,now()-interval '120 days' FROM generate_series(1,250) i;
INSERT INTO movies(title,release_year,duration_min,description,age_limit) VALUES ('Интерстеллар',2014,169,'Научная фантастика',12),('Начало',2010,148,'Мир сновидений',12),('Достать ножи',2019,130,'Детектив',16),('Один дома',1990,103,'Семейная комедия',6),('Марсианин',2015,144,'Приключения на Марсе',12);
INSERT INTO movies(title,release_year,duration_min,description) SELECT 'Учебный фильм '||i,1990+i%35,90+i%60,'Синтетическая запись каталога' FROM generate_series(1,95) i;
INSERT INTO movie_genres SELECT id,1+(id%5) FROM movies;
INSERT INTO movie_genres SELECT id,1+((id+1)%5) FROM movies WHERE id%3=0;
SELECT deposit(id,CASE WHEN id%10=0 THEN 100 ELSE 1000 END) FROM users;
UPDATE wallet_transactions SET created_at=now()-interval '100 days' WHERE kind='deposit';
INSERT INTO subscriptions(user_id,plan_id,paid_price,starts_at,ends_at)
 SELECT id,1,299,now()-interval '90 days',now()-interval '60 days' FROM users WHERE id%10<>0;
INSERT INTO wallet_transactions(user_id,amount,kind,subscription_id,created_at)
 SELECT user_id,-paid_price,'purchase',id,starts_at FROM subscriptions;
INSERT INTO subscriptions(user_id,plan_id,paid_price,starts_at,ends_at)
 SELECT id,1,299,now()-interval '15 days',now()+interval '15 days' FROM users WHERE id%10<>0 AND id%7<>0;
INSERT INTO wallet_transactions(user_id,amount,kind,subscription_id,created_at)
 SELECT s.user_id,-s.paid_price,'purchase',s.id,s.starts_at FROM subscriptions s
 WHERE NOT EXISTS (SELECT 1 FROM wallet_transactions t WHERE t.subscription_id=s.id);
INSERT INTO watch_history(user_id,movie_id,watched_at,minutes) SELECT s.user_id,1+(s.user_id+i)%100,s.starts_at+interval '1 day',30 FROM subscriptions s CROSS JOIN generate_series(1,5) i WHERE s.ends_at<now();
INSERT INTO watch_history(user_id,movie_id,minutes) SELECT user_id,1+user_id%100,40 FROM current_subscriptions;
INSERT INTO reviews(user_id,movie_id,rating,body) SELECT user_id,movie_id,1+(user_id+movie_id)%5,'Учебный отзыв' FROM watch_history WHERE id%3=0 ON CONFLICT DO NOTHING;
INSERT INTO favorites(user_id,movie_id) SELECT id,1+id%100 FROM users;
SELECT setval(pg_get_serial_sequence('movies','id'),(SELECT max(id) FROM movies),true);
REFRESH MATERIALIZED VIEW movie_popularity;
COMMIT;
