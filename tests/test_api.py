from uuid import uuid4
from fastapi.testclient import TestClient
from app.main import app
from app.db import query, connect

client = TestClient(app)


def user():
    r=client.post('/users',json={'name':'Test','email':f'{uuid4()}@example.test'})
    assert r.status_code==201,r.text
    return r.json()['id']


def test_movie_crud():
    data={'title':'Test movie '+str(uuid4()),'release_year':2020,'duration_min':90,'age_limit':12}
    r=client.post('/movies',json=data)
    assert r.status_code==201,r.text
    mid=r.json()['id']
    assert client.get(f'/movies/{mid}').json()['title']==data['title']
    assert client.get(f'/movies/{mid}').json()['age_limit']==12
    data['title']='Edited movie '+str(uuid4())
    data['age_limit']=16
    assert client.put(f'/movies/{mid}',json=data).status_code==200
    assert client.get(f'/movies/{mid}').json()['age_limit']==16
    assert client.post('/movies',json={**data,'age_limit':7}).status_code==422
    assert client.delete(f'/movies/{mid}').status_code==200
    assert not client.get(f'/movies/{mid}').json()['available']
    assert client.post('/movies',json={**data,'duration_min':-1}).status_code==422


def test_purchase_watch_review():
    uid=user()
    assert client.post(f'/users/{uid}/watch',json={'movie_id':1,'minutes':20}).status_code==400
    assert client.put(f'/users/{uid}/reviews/1',json={'rating':5}).status_code==400
    assert client.post(f'/users/{uid}/deposit',json={'amount':500}).status_code==200
    assert client.post(f'/users/{uid}/subscriptions',json={'plan_id':1}).status_code==200
    assert client.post(f'/users/{uid}/subscriptions',json={'plan_id':1}).status_code==409
    assert client.post(f'/users/{uid}/watch',json={'movie_id':1,'minutes':999}).status_code==400
    assert client.post(f'/users/{uid}/watch',json={'movie_id':1,'minutes':20}).status_code==200
    assert client.put(f'/users/{uid}/reviews/1',json={'rating':5}).status_code==200
    assert float(client.get(f'/users/{uid}').json()['balance'])==201


def test_rollback():
    uid=user()
    client.post(f'/users/{uid}/deposit',json={'amount':100})
    r=client.post(f'/users/{uid}/subscriptions',json={'plan_id':1})
    assert r.status_code==400,r.text
    assert client.get(f'/users/{uid}/subscriptions').json()==[]
    assert float(client.get(f'/users/{uid}').json()['balance'])==100
    assert query('SELECT count(*) AS n FROM wallet_transactions WHERE user_id=%s',(uid,),True)['n']==1


def test_reports():
    uid=user()
    client.post(f'/users/{uid}/deposit',json={'amount':500})
    assert client.post(f'/users/{uid}/subscriptions',json={'plan_id':1}).status_code==200
    m=client.post('/movies',json={'title':'Control '+str(uuid4()),'release_year':2020,'duration_min':90}).json()['id']
    assert client.post(f'/users/{uid}/watch',json={'movie_id':m,'minutes':20}).status_code==200
    assert client.put(f'/users/{uid}/reviews/{m}',json={'rating':4}).status_code==200
    r=query('SELECT * FROM catalog WHERE id=%s',(m,),True)
    assert r['avg_rating']==4
    a=query('SELECT * FROM user_activity WHERE id=%s',(uid,),True)
    assert (a['views'],a['minutes'],a['movies'],a['spent'])==(1,20,1,299)
    assert not query('SELECT * FROM users_without_subscription WHERE id=%s',(uid,))
    assert not query('SELECT * FROM movie_popularity WHERE id=%s',(m,))
    assert client.post('/reports/popularity/refresh').status_code==200
    p=query('SELECT * FROM movie_popularity WHERE id=%s',(m,),True)
    assert (p['views'],p['total_minutes'])==(1,20)


def test_concurrent_purchase():
    from concurrent.futures import ThreadPoolExecutor
    from threading import Barrier
    import psycopg
    uid=user()
    client.post(f'/users/{uid}/deposit',json={'amount':400})
    barrier=Barrier(2)
    def buy():
        try:
            with connect() as conn:
                barrier.wait(timeout=10)
                conn.execute('SELECT buy_subscription(%s,1)',(uid,))
            return 'ok'
        except psycopg.Error as e:
            return e.sqlstate
    with ThreadPoolExecutor(max_workers=2) as pool:
        results=list(pool.map(lambda _:buy(),range(2)))
    assert sorted(results)==['23P01','ok']
    assert float(client.get(f'/users/{uid}').json()['balance'])==101
    assert len(client.get(f'/users/{uid}/subscriptions').json())==1


def test_migration_and_batch():
    assert query('SELECT title,available,age_limit FROM movies WHERE id=1001',one=True)=={'title':'Архивный фильм','available':True,'age_limit':0}
    title='Batch '+str(uuid4())
    valid={'title':title,'release_year':2020,'duration_min':90}
    assert client.post('/movies/import',json=[valid,{**valid,'duration_min':0}]).status_code==422
    assert query('SELECT count(*) AS n FROM movies WHERE title=%s',(title,),True)['n']==0
    assert client.post('/movies/import',json=[valid,valid]).status_code==409
    assert query('SELECT count(*) AS n FROM movies WHERE title=%s',(title,),True)['n']==0
    assert client.post('/movies/import',json=[valid,{**valid,'release_year':2021}]).status_code==200
    assert query('SELECT count(*) AS n FROM movies WHERE title=%s',(title,),True)['n']==2


def test_wallet_reconciliation():
    rows=query('SELECT w.user_id FROM wallets w LEFT JOIN wallet_transactions t ON t.user_id=w.user_id GROUP BY w.user_id HAVING w.balance<>coalesce(sum(t.amount),0)')
    assert rows==[]


def test_user_crud_and_archive():
    uid=user()
    email=f'{uuid4()}@example.test'
    assert client.put(f'/users/{uid}',json={'name':'Renamed','email':email}).status_code==200
    assert client.get('/users',params={'search':email}).json()[0]['id']==uid
    assert client.delete(f'/users/{uid}').json()['active'] is False
    assert client.post(f'/users/{uid}/deposit',json={'amount':10}).status_code==400
    assert client.get(f'/users/{uid}').json()['active'] is False


def test_genre_crud_and_link_rollback():
    g=client.post('/genres',json={'name':'Genre '+str(uuid4())}).json()['id']
    name='Edited '+str(uuid4())
    assert client.put(f'/genres/{g}',json={'name':name}).status_code==200
    assert client.get(f'/genres/{g}').json()['name']==name
    m=client.post('/movies',json={'title':'Genre test '+str(uuid4()),'release_year':2020,'duration_min':90}).json()['id']
    assert client.put(f'/movies/{m}/genres',json={'genre_ids':[g]}).json()['genres']==name
    assert client.put(f'/movies/{m}/genres',json={'genre_ids':[9223372036854775807]}).status_code==409
    assert client.get(f'/movies/{m}').json()['genres']==name
    assert client.delete(f'/genres/{g}').status_code==409
    assert client.put(f'/movies/{m}/genres',json={'genre_ids':[]}).status_code==200
    assert client.delete(f'/genres/{g}').status_code==200


def test_plan_crud_price_history_and_archive():
    from datetime import datetime, timedelta, timezone
    name='Plan '+str(uuid4())
    r=client.post('/plans',json={'name':name,'duration_days':30,'price':100})
    assert r.status_code==201,r.text
    pid=r.json()['id']
    assert float(r.json()['price'])==100
    assert client.put(f'/plans/{pid}',json={'name':name+' updated','duration_days':45}).status_code==200
    t=datetime.now(timezone.utc)+timedelta(days=1)
    assert client.post(f'/plans/{pid}/price',json={'price':120,'valid_from':t.isoformat()}).status_code==200
    assert float(client.get(f'/plans/{pid}').json()['price'])==100
    rows=query('SELECT * FROM plan_prices WHERE plan_id=%s ORDER BY valid_from',(pid,))
    assert len(rows)==2 and rows[0]['valid_to']==rows[1]['valid_from']
    assert client.delete(f'/plans/{pid}').json()['active'] is False
    uid=user()
    assert client.post(f'/users/{uid}/deposit',json={'amount':500}).status_code==200
    assert client.post(f'/users/{uid}/subscriptions',json={'plan_id':pid}).status_code==400
    assert float(client.get(f'/users/{uid}').json()['balance'])==500


def test_review_read_update_delete_and_favorites():
    uid=user()
    assert client.post(f'/users/{uid}/deposit',json={'amount':500}).status_code==200
    assert client.post(f'/users/{uid}/subscriptions',json={'plan_id':1}).status_code==200
    assert client.post(f'/users/{uid}/watch',json={'movie_id':1,'minutes':10}).status_code==200
    for rating in (3,5):
        assert client.put(f'/users/{uid}/reviews/1',json={'rating':rating}).status_code==200
        assert client.get(f'/users/{uid}/reviews/1').json()['rating']==rating
    assert client.delete(f'/users/{uid}/reviews/1').status_code==200
    assert client.get(f'/users/{uid}/reviews/1').status_code==404
    assert client.put(f'/users/{uid}/favorites/1').status_code==200
    assert client.put(f'/users/{uid}/favorites/1').status_code==200
    assert [m['id'] for m in client.get(f'/users/{uid}/favorites').json()]==[1]
    assert client.delete(f'/users/{uid}/favorites/1').status_code==200
    assert client.get(f'/users/{uid}/favorites').json()==[]


def test_least_privileges():
    import psycopg
    for sql in ('UPDATE wallets SET balance=0','DELETE FROM wallet_transactions','SELECT * FROM audit_log','INSERT INTO subscriptions(user_id,plan_id,paid_price,starts_at,ends_at) VALUES(1,1,1,now(),now())'):
        try:
            query(sql)
        except psycopg.Error as exc:
            assert exc.sqlstate=='42501'
        else:
            raise AssertionError('Unexpected permission: '+sql)
