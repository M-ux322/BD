# Онлайн-кинотеатр — курсовой проект по базам данных

Учебная информационная система: каталог, жанры, виртуальный кошелёк, подписки, просмотры, отзывы, избранное и аналитические отчёты. PostgreSQL 16 + Python/FastAPI + psycopg. Видео не транслируется, оплата виртуальная. API предназначено для локальной демонстрации, без авторизации конечных пользователей. Не публиковать в Интернет.

## Быстрый запуск (Windows / Docker Desktop)

1. Установить и запустить Docker Desktop. Распаковать архив и открыть папку `cinema` в VS Code.
2. В PowerShell выполнить `Copy-Item .env.example .env`, открыть `.env` и заполнить обе переменные разными непустыми паролями. Не добавлять `.env` в Git.
3. Выполнить `docker compose up --build -d --wait`.
4. Открыть <http://localhost:8000/docs> (Swagger). Проверка подключения: <http://localhost:8000/health>.

Linux/macOS: вместо Copy-Item использовать `cp .env.example .env`. Для psql: `docker compose exec db psql -U cinema_owner -d cinema`, выйти `\q`. При первом старте автоматически создаётся отдельная БД. **Не применять скрипты к базе предыдущих лабораторных.** Для полного сброса только учебного проекта: `docker compose down -v` (безвозвратно удаляет данные контейнера!), затем `docker compose up --build -d --wait`. Обычный `docker compose down` данные сохраняет. Изменения init-скриптов применяются только на пустом томе.

## Демонстрация основных сценариев в Swagger

1. POST `/users` с `{"email":"demo@example.test","name":"Demo"}`. Запомнить id. GET `/users/{uid}` показывает нулевой баланс. PUT позволяет изменить имя/email, DELETE — отключить аккаунт, сохраняя историю. Использовать уникальный email при повторе.
2. POST `/users/{uid}/deposit` с `{"amount":500}`; GET `/plans`; POST `/users/{uid}/subscriptions` с `{"plan_id":1}`. Баланс 201, одна подписка и одно списание. Повторная покупка возвращает HTTP 409. GET `/users/{uid}/transactions` показывает журнал.
3. POST `/users/{uid}/watch` с `{"movie_id":1,"minutes":30}`; PUT `/users/{uid}/reviews/1` с `{"rating":5,"body":"Хороший фильм"}`. GET того же URL — отзыв. Пользователь без подписки не может смотреть; без просмотра не может написать отзыв. PUT `/users/{uid}/favorites/1` добавляет фильм в избранное, GET `/users/{uid}/favorites` показывает список, DELETE `/users/{uid}/favorites/1` удаляет его из списка.
4. POST `/genres` создаёт жанр; POST `/movies` создаёт фильм, PUT `/movies/{mid}/genres` с `{"genre_ids":[1,2]}` заменяет его жанры атомарно. Каталог: GET `/movies?genre=Драма&sort=title&page=1&size=10`. DELETE фильма скрывает его; DELETE жанра разрешён, если на него нет ссылок. В фильме указывается `age_limit` (0, 6, 12, 16 или 18); это маркировка каталога, а не проверка возраста зрителя.
5. POST `/plans` создаёт тариф и первую цену; PUT `/plans/{pid}` меняет название и длительность будущих покупок; POST `/plans/{pid}/price` с `{"price":350,"valid_from":"2030-01-01T00:00:00Z"}` (выбрать будущую дату) закрывает старый ценовой период и создаёт новый. DELETE архивирует тариф; уже купленные подписки сохраняются.
6. GET `/reports/activity`, `/reports/revenue`, `/reports/ranking` и остальные отчёты из OpenAPI. GET `/reports/popularity` — сохранённая статистика, POST `/reports/popularity/refresh` — её обновление. Политика: ежедневно в 03:00, допустимое отставание 24 часа; ручное обновление перед отчётом. Расписание не автоматизировано.
7. POST `/movies/import` принимает массив из 1–1000 фильмов. Если в пакете два фильма с одинаковыми названием и годом, БД выдаёт 409 и ни один из них не сохраняется. Неверные типы и диапазоны отклоняет Pydantic (422).

## Ручной запуск тестов и исследование производительности

Команды выполняются из папки `cinema` после запуска Docker Compose. Сначала проверять на свежем наполнении (до демонстрационного изменения тарифа №1 и до истечения действующих тестовых подписок).

```powershell
# Интеграционные тесты API (12 тестов)
docker compose exec -T api python -m pytest -q
# SQL-проверки целостности, аудита и отката
docker compose exec -T db psql -U cinema_owner -d cinema -v ON_ERROR_STOP=1 -f /project/sql/verify_integrity.sql
# Оптимизация: три запроса до и после индексов
docker compose exec -T db psql -U cinema_owner -d cinema -v ON_ERROR_STOP=1 -f /project/sql/benchmark.sql
```

Для сохранения результатов в PowerShell можно добавить в конец каждой команды соответственно `| Tee-Object tests.txt`, `| Tee-Object integrity.txt` или `| Tee-Object benchmark.txt`. Проверять код завершения Docker (`$LASTEXITCODE`) и содержимое результатов. Тесты API создают тестовые записи, SQL-проверки выполняют ROLLBACK. Эксперимент производительности создаёт 120 000 дополнительных просмотров (200 подписок × 600), затем откатывает их и восстанавливает исходные индексы. Значение можно увеличить параметром `-v events_per_subscription=1000` перед `-f`. Идентификаторы могут иметь пропуски из-за последовательностей. Не запускать API параллельно с экспериментом.

Скрипт выводит фактическую сравнительную таблицу времени и буферов и полные планы EXPLAIN. Каждый запрос измеряется один раз после прогрева; для устойчивости результатов эксперимент можно повторить. Сравнить типы сканирования, сортировку, число обработанных строк и блоков. Если ускорения нет, объяснить селективность запроса, кэш и расходы на индекс. Результаты измерений и выводы зависят от реального запуска; заполнить по ним итоговую таблицу и краткие выводы. Для опыта нужна свежая база (100 исторических и 100 действующих подписок).

## Конкурентный доступ

Открыть два отдельных терминала и выполнить в каждом:

```powershell
docker compose exec db psql -U cinema_owner -d cinema
```

В сессии A выполнить `\i /project/sql/concurrency_demo.sql`. Скрипт создаёт демонстрационную таблицу и устанавливает баланс 400. Далее выполнять команды по очереди в указанных сессиях.

### Потерянное обновление

| Сессия | Команда |
|---|---|
| A | `BEGIN; SELECT balance FROM demo_wallet WHERE id=1;` |
| B | `BEGIN; SELECT balance FROM demo_wallet WHERE id=1;` |
| A | `UPDATE demo_wallet SET balance=101 WHERE id=1; COMMIT;` |
| B | `UPDATE demo_wallet SET balance=101 WHERE id=1; COMMIT;` |

Обе сессии прочитали 400. Две условные покупки прошли, но баланс 101: одно списание потерялось.

### Защищённый UPDATE

В сессии A вне транзакции восстановить баланс: `UPDATE demo_wallet SET balance=400 WHERE id=1;`.

| Сессия | Команда |
|---|---|
| A | `BEGIN; UPDATE demo_wallet SET balance=balance-299 WHERE id=1 AND balance>=299 RETURNING *;` |
| B | `BEGIN; UPDATE demo_wallet SET balance=balance-299 WHERE id=1 AND balance>=299 RETURNING *;` |
| A | `COMMIT;` |
| B | `ROLLBACK;` |

Сессия B ожидает A и после её фиксации получает 0 строк. Баланс остаётся 101.

### Конкурентная покупка в реальной системе

В сессии A вне транзакции создать отдельного пользователя и пополнить кошелёк (при повторе заменить email во всех командах):

```sql
INSERT INTO users(email,name) VALUES('concurrency_demo@example.test','Concurrency demo') RETURNING id;
SELECT deposit(id,400) FROM users WHERE email='concurrency_demo@example.test';
```

В обеих сессиях установить переменную psql:

```sql
SELECT id AS uid FROM users WHERE email='concurrency_demo@example.test' \gset
```

| Сессия | Команда |
|---|---|
| A | `BEGIN; SELECT buy_subscription(:uid,1);` |
| B | `BEGIN; SELECT buy_subscription(:uid,1);` |
| A | `COMMIT;` |
| B | `\errverbose`, затем `ROLLBACK;` |

B ожидает блокировку кошелька, после COMMIT сессии A получает ошибку `exclusion_violation` (SQLSTATE 23P01). Проверка в любой сессии:

```sql
SELECT * FROM wallets WHERE user_id=:uid;
SELECT * FROM subscriptions WHERE user_id=:uid;
SELECT * FROM wallet_transactions WHERE user_id=:uid ORDER BY id;
```

При цене 299 (свежее начальное наполнение) ожидаются баланс 101, одна подписка, одно списание и одно пополнение. После демонстрации можно удалить учебную таблицу `DROP TABLE demo_wallet;`. Автоматический тест `test_concurrent_purchase` также использует два независимых подключения.

## Файлы

| Путь | Назначение |
|---|---|
| sql/01_schema.sql | Таблицы, ключи, CHECK, UNIQUE, EXCLUDE |
| sql/02_migration.sql | Миграция: возрастная маркировка, активность, уникальность фильма; старая запись сохраняется |
| sql/03_logic.sql | Функции, триггеры, аудит, представления |
| sql/04_seed.sql | Тестовые записи и история цен/подписок |
| sql/05_reports.sql | Восемь операционных и аналитических запросов |
| sql/06_roles.sql | Разрешения роли приложения |
| sql/07_indexes.sql | Рабочие индексы |
| sql/verify_integrity.sql | SQL-проверки аудита и отката |
| sql/benchmark*.sql | Набор нагрузки и измерения |
| sql/concurrency_demo.sql | Две сессии и конфликт |
| app/main.py, app/db.py | REST API и транзакционное подключение |
| tests/test_api.py | Автоматические интеграционные тесты |
| MODEL.md, docs/ER.png | Нормализация, зависимости, ER-диаграмма |
| docs/CONTRIBUTION.md | Шаблон фактического индивидуального вклада |

## Репозиторий и сдача

В архиве есть локальный Git bundle `cinema.git.bundle` со снимком исходников. Для восстановления репозитория из папки, куда распакован архив: `git clone cinema.git.bundle cinema_repo`. Альтернативно из папки `cinema`: `git init`, `git add .`, `git commit -m "Online cinema course project"`. Затем при необходимости создать репозиторий в своей учётной записи и отправить изменения. Пароли и файлы результатов исключены из Git; результаты можно приложить к сдаче отдельно. Указать реальный вклад участников и приложить фактические результаты тестов и замеров. В этой среде Docker и PostgreSQL отсутствуют, поэтому фактические интеграционные результаты не получены; не выдавать ожидаемые результаты за измеренные. 
