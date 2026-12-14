import os
import psycopg
from psycopg.rows import dict_row


def connect():
    return psycopg.connect(host=os.getenv('DB_HOST','localhost'), port=os.getenv('DB_PORT','5432'), connect_timeout=5, dbname=os.getenv('DB_NAME','cinema'), user=os.getenv('DB_USER','cinema_app'), password=os.environ['DB_PASSWORD'], row_factory=dict_row)


def query(sql, params=(), one=False):
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(sql, params)
            if cur.description:
                return cur.fetchone() if one else cur.fetchall()
            return {'affected': cur.rowcount}
