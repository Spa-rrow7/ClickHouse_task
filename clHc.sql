-- 1. Создание таблицы сырых логов (TTL 30 дней)
DROP TABLE IF EXISTS user_events;

CREATE TABLE user_events (
    user_id UInt32,
    event_type String,
    points_spent UInt32,
    event_time DateTime
) ENGINE = MergeTree
ORDER BY (event_time, user_id)
TTL event_time + INTERVAL 30 DAY;

-- 2. Создание агрегированной таблицы (TTL 180 дней)
DROP TABLE IF EXISTS user_events_agg;

CREATE TABLE user_events_agg (
    event_date Date,
    event_type String,
    unique_users AggregateFunction(uniq, UInt32),
    total_points_spent AggregateFunction(sum, UInt32),
    total_actions AggregateFunction(count, UInt32)
) ENGINE = AggregatingMergeTree
PARTITION BY toYYYYMM(event_date)
ORDER BY (event_date, event_type)
TTL event_date + INTERVAL 180 DAY;

-- 3. Создание Materialized View (автоматическая агрегация)
DROP TABLE IF EXISTS user_events_agg_mv;

CREATE MATERIALIZED VIEW user_events_agg_mv
TO user_events_agg
AS SELECT
    toDate(event_time) AS event_date,
    event_type,
    uniqState(user_id) AS unique_users,
    sumState(points_spent) AS total_points_spent,
    countState() AS total_actions
FROM user_events
GROUP BY event_date, event_type;

-- 4. Вставка тестовых данных
INSERT INTO user_events VALUES
-- 10 дней назад
(1, 'login', 0, now() - INTERVAL 10 DAY),
(2, 'signup', 0, now() - INTERVAL 10 DAY),
(3, 'login', 0, now() - INTERVAL 10 DAY),
-- 7 дней назад
(1, 'login', 0, now() - INTERVAL 7 DAY),
(2, 'login', 0, now() - INTERVAL 7 DAY),
(3, 'purchase', 30, now() - INTERVAL 7 DAY),
-- 5 дней назад
(1, 'purchase', 50, now() - INTERVAL 5 DAY),
(2, 'logout', 0, now() - INTERVAL 5 DAY),
(4, 'login', 0, now() - INTERVAL 5 DAY),
-- 3 дня назад
(1, 'login', 0, now() - INTERVAL 3 DAY),
(3, 'purchase', 70, now() - INTERVAL 3 DAY),
(5, 'signup', 0, now() - INTERVAL 3 DAY),
-- 1 день назад
(2, 'purchase', 20, now() - INTERVAL 1 DAY),
(4, 'logout', 0, now() - INTERVAL 1 DAY),
(5, 'login', 0, now() - INTERVAL 1 DAY),
-- сегодня
(1, 'purchase', 25, now()),
(2, 'login', 0, now()),
(3, 'logout', 0, now()),
(6, 'signup', 0, now()),
(6, 'purchase', 100, now());


SELECT * FROM user_events ORDER BY event_time DESC;

SELECT
    event_date,
    event_type,
    uniqMerge(unique_users) AS unique_users,
    sumMerge(total_points_spent) AS total_points_spent,
    countMerge(total_actions) AS total_actions
FROM user_events_agg
GROUP BY event_date, event_type
ORDER BY event_date DESC, event_type;


-- 7. Расчет Retention 7-дней


SELECT 
    first_date,
    count() AS new_users,
    countIf(returned_7d) AS returned_users,
    round(countIf(returned_7d) * 100.0 / count(), 2) AS retention_7d_percent
FROM (
    SELECT 
        user_id,
        min(toDate(event_time)) AS first_date,
        min(toDate(event_time)) + INTERVAL 7 DAY >= max(toDate(event_time)) 
        AND max(toDate(event_time)) > min(toDate(event_time)) AS returned_7d
    FROM user_events
    GROUP BY user_id
)
GROUP BY first_date
ORDER BY first_date DESC;


-- 8. Быстрая аналитика по дням 

SELECT 
    toDate(event_time) AS date,
    count() AS total_events,
    count(DISTINCT user_id) AS unique_users,
    sum(points_spent) AS total_points,
    round(avg(points_spent), 2) AS avg_points_per_event,
    round(total_points / unique_users, 2) AS points_per_user
FROM user_events
GROUP BY date
ORDER BY date DESC;

