from datetime import datetime
from decimal import Decimal
from typing import Literal
import psycopg
from fastapi import FastAPI, HTTPException, Query, Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field, field_validator
from app.db import query, connect

app = FastAPI(title='Онлайн-кинотеатр')

@app.exception_handler(psycopg.Error)
async def db_error(request: Request, exc: psycopg.Error):
    if exc.sqlstate in ('23505','23P01','40001','40P01','23503'):
        status = 409
    elif exc.sqlstate and exc.sqlstate.startswith(('22','23')):
        status = 400
    else:
        return JSONResponse(status_code=500, content={'detail':'Database error'})
    return JSONResponse(status_code=status, content={'detail':exc.diag.message_primary})

class NonBlank(BaseModel):
    @field_validator('name', 'title', check_fields=False)
    @classmethod
    def not_blank(cls, value):
        if not value.strip():
            raise ValueError('Must not be blank')
        return value.strip()

class User(NonBlank):
    email: str = Field(pattern=r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
    name: str = Field(min_length=1,max_length=100)

class Movie(NonBlank):
    title: str = Field(min_length=1,max_length=200)
    release_year: int = Field(ge=1888,le=2100)
    duration_min: int = Field(gt=0)
    description: str = ''
    available: bool = True
    age_limit: Literal[0,6,12,16,18] = 0

class Deposit(BaseModel):
    amount: Decimal = Field(gt=0,max_digits=12,decimal_places=2)

class Purchase(BaseModel):
    plan_id: int = Field(gt=0)

class Watch(BaseModel):
    movie_id: int = Field(gt=0)
    minutes: int = Field(gt=0)

class Review(BaseModel):
    rating: int = Field(ge=1,le=5)
    body: str = Field(default='',max_length=3000)

class Price(BaseModel):
    price: Decimal = Field(gt=0,max_digits=12,decimal_places=2)
    valid_from: datetime

@app.get('/')
def home():
    return {'project':'Онлайн-кинотеатр','swagger':'/docs'}

@app.get('/health')
def health():
    query('SELECT 1')
    return {'status':'ok'}

@app.post('/users',status_code=201)
def create_user(data: User):
    return query('INSERT INTO users(email,name) VALUES(%s,%s) RETURNING *',(data.email,data.name),True)

@app.get('/users')
def users(search: str='', active: bool=True, page: int=Query(1,ge=1), size: int=Query(20,ge=1,le=100)):
    return query('SELECT id,email,name,created_at,active FROM users WHERE active=%s AND (name ILIKE %s OR email ILIKE %s) ORDER BY id LIMIT %s OFFSET %s',(active,'%'+search+'%','%'+search+'%',size,(page-1)*size))

@app.delete('/users/{uid}')
def delete_user(uid: int):
    result=query('UPDATE users SET active=false WHERE id=%s RETURNING id,active',(uid,),True)
    if not result: raise HTTPException(404,'User not found')
    return result

@app.get('/users/{uid}')
def get_user(uid: int):
    result=query('SELECT u.*,w.balance FROM users u JOIN wallets w ON w.user_id=u.id WHERE u.id=%s',(uid,),True)
    if not result: raise HTTPException(404,'User not found')
    return result

@app.put('/users/{uid}')
def update_user(uid: int,data: User):
    result=query('UPDATE users SET email=%s,name=%s WHERE id=%s RETURNING *',(data.email,data.name,uid),True)
    if not result: raise HTTPException(404,'User not found')
    return result

@app.get('/movies')
def movies(search: str='', genre: str='', sort: Literal['title','release_year','avg_rating']='title', page: int=Query(1,ge=1), size: int=Query(20,ge=1,le=100)):
    return query(f'SELECT * FROM catalog WHERE available AND title ILIKE %s AND genres ILIKE %s ORDER BY {sort} NULLS LAST,id LIMIT %s OFFSET %s',('%'+search+'%','%'+genre+'%',size,(page-1)*size))

@app.get('/movies/{mid}')
def get_movie(mid: int):
    result=query('SELECT * FROM catalog WHERE id=%s',(mid,),True)
    if not result: raise HTTPException(404,'Movie not found')
    return result

@app.post('/movies',status_code=201)
def create_movie(data: Movie):
    return query('INSERT INTO movies(title,release_year,duration_min,description,available,age_limit) VALUES(%s,%s,%s,%s,%s,%s) RETURNING *',tuple(data.model_dump().values()),True)

@app.put('/movies/{mid}')
def update_movie(mid: int,data: Movie):
    result=query('UPDATE movies SET title=%s,release_year=%s,duration_min=%s,description=%s,available=%s,age_limit=%s WHERE id=%s RETURNING *',(*data.model_dump().values(),mid),True)
    if not result: raise HTTPException(404,'Movie not found')
    return result

@app.delete('/movies/{mid}')
def delete_movie(mid: int):
    result=query('UPDATE movies SET available=false WHERE id=%s RETURNING id',(mid,),True)
    if not result: raise HTTPException(404,'Movie not found')
    return result

@app.get('/plans')
def plans(active: bool=True, page: int=Query(1,ge=1), size: int=Query(20,ge=1,le=100)):
    return query("SELECT s.*,p.price FROM subscription_plans s LEFT JOIN plan_prices p ON p.plan_id=s.id AND tstzrange(p.valid_from,p.valid_to,'[)') @> now() WHERE s.active=%s ORDER BY s.id LIMIT %s OFFSET %s",(active,size,(page-1)*size))

class Genre(NonBlank):
    name: str = Field(min_length=1,max_length=100)

class GenreLinks(BaseModel):
    genre_ids: list[int] = Field(max_length=100)

    @field_validator('genre_ids')
    @classmethod
    def unique_positive(cls, ids):
        if any(i<=0 for i in ids) or len(set(ids))!=len(ids):
            raise ValueError('Genre IDs must be positive and unique')
        return ids

class Plan(NonBlank):
    name: str = Field(min_length=1,max_length=100)
    duration_days: int = Field(gt=0,le=3650)

class NewPlan(Plan):
    price: Decimal = Field(gt=0,max_digits=12,decimal_places=2)

@app.get('/genres')
def genres(search: str='', page: int=Query(1,ge=1), size: int=Query(20,ge=1,le=100)):
    return query('SELECT * FROM genres WHERE name ILIKE %s ORDER BY name,id LIMIT %s OFFSET %s',('%'+search+'%',size,(page-1)*size))

@app.get('/genres/{gid}')
def get_genre(gid: int):
    result=query('SELECT * FROM genres WHERE id=%s',(gid,),True)
    if not result: raise HTTPException(404,'Genre not found')
    return result

@app.post('/genres',status_code=201)
def create_genre(data: Genre):
    return query('INSERT INTO genres(name) VALUES(%s) RETURNING *',(data.name,),True)

@app.put('/genres/{gid}')
def update_genre(gid: int,data: Genre):
    result=query('UPDATE genres SET name=%s WHERE id=%s RETURNING *',(data.name,gid),True)
    if not result: raise HTTPException(404,'Genre not found')
    return result

@app.delete('/genres/{gid}')
def delete_genre(gid: int):
    result=query('DELETE FROM genres WHERE id=%s RETURNING id',(gid,),True)
    if not result: raise HTTPException(404,'Genre not found')
    return result

@app.put('/movies/{mid}/genres')
def set_movie_genres(mid: int,data: GenreLinks):
    with connect() as conn:
        if not conn.execute('SELECT id FROM movies WHERE id=%s FOR UPDATE',(mid,)).fetchone():
            raise HTTPException(404,'Movie not found')
        conn.execute('DELETE FROM movie_genres WHERE movie_id=%s',(mid,))
        with conn.cursor() as cur:
            cur.executemany('INSERT INTO movie_genres(movie_id,genre_id) VALUES(%s,%s)',[(mid,gid) for gid in data.genre_ids])
    return query('SELECT * FROM catalog WHERE id=%s',(mid,),True)

@app.get('/plans/{pid}')
def get_plan(pid: int):
    result=query("SELECT s.*,p.price FROM subscription_plans s LEFT JOIN plan_prices p ON p.plan_id=s.id AND tstzrange(p.valid_from,p.valid_to,'[)') @> now() WHERE s.id=%s",(pid,),True)
    if not result: raise HTTPException(404,'Plan not found')
    return result

@app.post('/plans',status_code=201)
def create_plan(data: NewPlan):
    result=query('SELECT create_plan(%s,%s,%s) AS id',(data.name,data.duration_days,data.price),True)
    return get_plan(result['id'])

@app.put('/plans/{pid}')
def update_plan(pid: int,data: Plan):
    result=query('UPDATE subscription_plans SET name=%s,duration_days=%s WHERE id=%s RETURNING *',(data.name,data.duration_days,pid),True)
    if not result: raise HTTPException(404,'Plan not found')
    return result

@app.delete('/plans/{pid}')
def delete_plan(pid: int):
    result=query('UPDATE subscription_plans SET active=false WHERE id=%s RETURNING id,active',(pid,),True)
    if not result: raise HTTPException(404,'Plan not found')
    return result

@app.post('/users/{uid}/deposit')
def deposit(uid: int,data: Deposit):
    return query('SELECT deposit(%s,%s) AS balance',(uid,data.amount),True)

@app.get('/users/{uid}/transactions')
def transactions(uid: int,page: int=Query(1,ge=1),size: int=Query(20,ge=1,le=100)):
    return query('SELECT * FROM wallet_transactions WHERE user_id=%s ORDER BY created_at DESC,id DESC LIMIT %s OFFSET %s',(uid,size,(page-1)*size))

@app.post('/users/{uid}/subscriptions')
def purchase(uid: int,data: Purchase):
    return query('SELECT buy_subscription(%s,%s) AS subscription_id',(uid,data.plan_id),True)

@app.get('/users/{uid}/subscriptions')
def subscriptions(uid: int):
    return query('SELECT * FROM subscriptions WHERE user_id=%s ORDER BY starts_at DESC',(uid,))

@app.post('/users/{uid}/watch')
def watch(uid: int,data: Watch):
    return query('SELECT record_watch(%s,%s,%s) AS watch_id',(uid,data.movie_id,data.minutes),True)

@app.get('/users/{uid}/history')
def history(uid: int,page: int=Query(1,ge=1)):
    return query('SELECT w.*,m.title FROM watch_history w JOIN movies m ON m.id=w.movie_id WHERE w.user_id=%s ORDER BY watched_at DESC,w.id DESC LIMIT 20 OFFSET %s',(uid,(page-1)*20))

@app.put('/users/{uid}/reviews/{mid}')
def review(uid: int,mid: int,data: Review):
    return query('INSERT INTO reviews(user_id,movie_id,rating,body) VALUES(%s,%s,%s,%s) ON CONFLICT(user_id,movie_id) DO UPDATE SET rating=excluded.rating,body=excluded.body RETURNING *',(uid,mid,data.rating,data.body),True)

@app.get('/users/{uid}/reviews/{mid}')
def get_review(uid: int,mid: int):
    result=query('SELECT * FROM reviews WHERE user_id=%s AND movie_id=%s',(uid,mid),True)
    if not result: raise HTTPException(404,'Review not found')
    return result

@app.get('/movies/{mid}/reviews')
def movie_reviews(mid: int,page: int=Query(1,ge=1),size: int=Query(20,ge=1,le=100)):
    return query('SELECT * FROM reviews WHERE movie_id=%s ORDER BY created_at DESC,user_id LIMIT %s OFFSET %s',(mid,size,(page-1)*size))

@app.delete('/users/{uid}/reviews/{mid}')
def delete_review(uid: int,mid: int):
    return query('DELETE FROM reviews WHERE user_id=%s AND movie_id=%s',(uid,mid))

@app.put('/users/{uid}/favorites/{mid}')
def favorite(uid: int,mid: int):
    return query('INSERT INTO favorites(user_id,movie_id) VALUES(%s,%s) ON CONFLICT DO NOTHING',(uid,mid))

@app.delete('/users/{uid}/favorites/{mid}')
def unfavorite(uid: int,mid: int):
    return query('DELETE FROM favorites WHERE user_id=%s AND movie_id=%s',(uid,mid))

@app.get('/users/{uid}/favorites')
def favorites(uid: int,page: int=Query(1,ge=1),size: int=Query(20,ge=1,le=100)):
    return query('SELECT m.* FROM favorites f JOIN movies m ON m.id=f.movie_id WHERE f.user_id=%s ORDER BY f.added_at DESC,m.id LIMIT %s OFFSET %s',(uid,size,(page-1)*size))

@app.post('/plans/{pid}/price')
def price(pid: int,data: Price):
    if data.valid_from.tzinfo is None: raise HTTPException(422,'Timezone required')
    return query('SELECT change_plan_price(%s,%s,%s) AS price_id',(pid,data.price,data.valid_from),True)

REPORTS={'catalog':'catalog','inactive':'users_without_subscription','genres':'popular_genres','ranking':'genre_ranking','revenue':'monthly_revenue','activity':'user_activity','repeat':'repeat_viewers','balance':'high_balance','popularity':'movie_popularity'}

@app.get('/reports/{name}')
def report(name: str):
    if name not in REPORTS: raise HTTPException(404,'Report not found')
    return query('SELECT * FROM '+REPORTS[name])

@app.post('/reports/popularity/refresh')
def refresh():
    query('SELECT refresh_popularity()')
    return {'status':'updated'}

@app.post('/movies/import')
def import_movies(items: list[Movie]):
    if not 1<=len(items)<=1000: raise HTTPException(422,'Batch size: 1–1000')
    with connect() as conn:
        with conn.cursor() as cur:
            cur.executemany('INSERT INTO movies(title,release_year,duration_min,description,available,age_limit) VALUES(%s,%s,%s,%s,%s,%s)',[tuple(item.model_dump().values()) for item in items])
    return {'imported':len(items)}
