#!/bin/bash
set -e
export PGUSER="$POSTGRES_USER" PGDATABASE="$POSTGRES_DB"
psql -v ON_ERROR_STOP=1 -f /project/sql/01_schema.sql
psql -v ON_ERROR_STOP=1 -c "INSERT INTO movies(id,title,release_year,duration_min) VALUES (1001,'Архивный фильм',2000,100)"
psql -v ON_ERROR_STOP=1 -f /project/sql/02_migration.sql
psql -v ON_ERROR_STOP=1 -f /project/sql/03_logic.sql
psql -v ON_ERROR_STOP=1 -f /project/sql/04_seed.sql
psql -v ON_ERROR_STOP=1 -f /project/sql/05_reports.sql
psql -v ON_ERROR_STOP=1 -v app_password="$APP_DB_PASSWORD" <<'SQL'
CREATE ROLE cinema_app LOGIN PASSWORD :'app_password';
SQL
psql -v ON_ERROR_STOP=1 -f /project/sql/06_roles.sql

psql -v ON_ERROR_STOP=1 -f /project/sql/07_indexes.sql
