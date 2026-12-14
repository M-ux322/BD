CREATE TABLE IF NOT EXISTS demo_wallet (id int PRIMARY KEY,balance int NOT NULL CHECK(balance>=0));
INSERT INTO demo_wallet VALUES(1,400) ON CONFLICT(id) DO UPDATE SET balance=400;

