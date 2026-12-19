-- Студент №10 (Кобзар Назар Броніславович, група ІПЗ-4.03)
-- Варіант N = 10: R = 400 м, категорія = 'аптека', seed = 10 / 100.0

-- Завдання 1. Огляд даних
SELECT category, count(*) AS cnt
FROM places
GROUP BY category
ORDER BY cnt DESC, category;

SELECT kind, count(*) AS cnt
FROM areas
GROUP BY kind
ORDER BY cnt DESC, kind;

-- Завдання 2. Площа трьома способами
SELECT name,
       ST_Area(geom) AS area_deg2,
       round(ST_Area(geom::geography)::numeric, 2) AS area_geog_m2,
       round(ST_Area(ST_Transform(geom, 32636))::numeric, 2) AS area_utm_m2,
       round((ST_Area(ST_Transform(geom, 32636)) / ST_Area(geom::geography))::numeric, 6) AS utm_to_geog_ratio
FROM areas
WHERE kind = 'університет'
ORDER BY ST_Area(geom::geography) DESC;

-- Завдання 3. Об'єкти в радіусі (N = 10, R = 400 м)
SELECT category, count(*) AS cnt
FROM places
WHERE ST_DWithin(geom, ST_GeogFromText('POINT(30.47708 50.42891)'), 400)
GROUP BY category
ORDER BY cnt DESC, category;

-- Завдання 4. Входження в полігон
SELECT a.name, a.kind, count(p.id) AS inside
FROM areas a
LEFT JOIN places p ON ST_Contains(a.geom, p.geom::geometry)
GROUP BY a.id, a.name, a.kind
ORDER BY inside DESC, a.name
LIMIT 5;

SELECT count(*) AS empty_areas
FROM (
    SELECT a.id
    FROM areas a
    LEFT JOIN places p ON ST_Contains(a.geom, p.geom::geometry)
    GROUP BY a.id
    HAVING count(p.id) = 0
) AS sub;

SELECT p.name, p.category
FROM areas a
JOIN places p ON ST_Contains(a.geom, p.geom::geometry)
WHERE a.name = 'Державний університет телекомунікацій'
ORDER BY p.category, p.name;

-- Завдання 5. Найближчі об'єкти (N = 10, категорія = 'аптека')
SELECT name,
       category,
       round(ST_Distance(geom, ST_GeogFromText('POINT(30.47708 50.42891)'))::numeric, 1) AS dist_m
FROM places
WHERE category = 'аптека'
ORDER BY geom <-> ST_GeogFromText('POINT(30.47708 50.42891)')
LIMIT 5;

-- Завдання 6. Просторовий індекс (N = 10, seed = 10 / 100.0)
DROP TABLE IF EXISTS pings;
SELECT setseed(10 / 100.0);
CREATE TABLE pings AS
SELECT i AS id,
       ST_SetSRID(ST_MakePoint(30.455 + random() * 0.045, 50.415 + random() * 0.030), 4326)::geography AS geom
FROM generate_series(1, 200000) AS i;
ANALYZE pings;

SET jit = off;
SET max_parallel_workers_per_gather = 0;

\timing on
EXPLAIN ANALYZE SELECT count(*) FROM pings
WHERE ST_DWithin(geom, ST_GeogFromText('POINT(30.47708 50.42891)'), 300);

CREATE INDEX pings_geom_idx ON pings USING gist (geom);

EXPLAIN ANALYZE SELECT count(*) FROM pings
WHERE ST_DWithin(geom, ST_GeogFromText('POINT(30.47708 50.42891)'), 300);
\timing off

-- Завдання 7. Кластеризація DBSCAN
-- eps = 50 м
WITH c AS (
  SELECT ST_ClusterDBSCAN(ST_Transform(geom::geometry, 32636), eps := 50, minpoints := 5) OVER () AS cluster
  FROM places
  WHERE category IN ('кафе', 'ресторан', 'фастфуд', 'магазин')
)
SELECT 50 AS eps_m,
       count(DISTINCT cluster) AS clusters,
       count(*) FILTER (WHERE cluster IS NULL) AS noise,
       (SELECT max(n) FROM (SELECT count(*) AS n FROM c WHERE cluster IS NOT NULL GROUP BY cluster) AS s) AS biggest
FROM c;

-- eps = 75 м (власний вибір для виділення окремих «торгових вулиць»)
WITH c AS (
  SELECT ST_ClusterDBSCAN(ST_Transform(geom::geometry, 32636), eps := 75, minpoints := 5) OVER () AS cluster
  FROM places
  WHERE category IN ('кафе', 'ресторан', 'фастфуд', 'магазин')
)
SELECT 75 AS eps_m,
       count(DISTINCT cluster) AS clusters,
       count(*) FILTER (WHERE cluster IS NULL) AS noise,
       (SELECT max(n) FROM (SELECT count(*) AS n FROM c WHERE cluster IS NOT NULL GROUP BY cluster) AS s) AS biggest
FROM c;

-- eps = 100 м
WITH c AS (
  SELECT ST_ClusterDBSCAN(ST_Transform(geom::geometry, 32636), eps := 100, minpoints := 5) OVER () AS cluster
  FROM places
  WHERE category IN ('кафе', 'ресторан', 'фастфуд', 'магазин')
)
SELECT 100 AS eps_m,
       count(DISTINCT cluster) AS clusters,
       count(*) FILTER (WHERE cluster IS NULL) AS noise,
       (SELECT max(n) FROM (SELECT count(*) AS n FROM c WHERE cluster IS NOT NULL GROUP BY cluster) AS s) AS biggest
FROM c;

-- eps = 200 м
WITH c AS (
  SELECT ST_ClusterDBSCAN(ST_Transform(geom::geometry, 32636), eps := 200, minpoints := 5) OVER () AS cluster
  FROM places
  WHERE category IN ('кафе', 'ресторан', 'фастфуд', 'магазин')
)
SELECT 200 AS eps_m,
       count(DISTINCT cluster) AS clusters,
       count(*) FILTER (WHERE cluster IS NULL) AS noise,
       (SELECT max(n) FROM (SELECT count(*) AS n FROM c WHERE cluster IS NOT NULL GROUP BY cluster) AS s) AS biggest
FROM c;

-- Завдання 8 (бонус). Площа методом Монте-Карло («Парк Супутник»)
-- n = 1000 (три запуски)
WITH park AS (SELECT geom FROM areas WHERE name = 'Парк Супутник'),
     box  AS (SELECT ST_Envelope(geom) AS env FROM park),
     pts  AS (SELECT ST_SetSRID(ST_MakePoint(
                       ST_XMin(env) + random() * (ST_XMax(env) - ST_XMin(env)),
                       ST_YMin(env) + random() * (ST_YMax(env) - ST_YMin(env))), 4326) AS p
              FROM box, generate_series(1, 1000))
SELECT 1000 AS n, 1 AS run_no,
       round((SELECT count(*) FROM pts, park WHERE ST_Contains(park.geom, pts.p))::numeric
             / (SELECT count(*) FROM pts)
             * (SELECT ST_Area(env::geography) FROM box)) AS area_monte_carlo_m2,
       (SELECT round(ST_Area(geom::geography)) FROM park) AS area_exact_m2;

WITH park AS (SELECT geom FROM areas WHERE name = 'Парк Супутник'),
     box  AS (SELECT ST_Envelope(geom) AS env FROM park),
     pts  AS (SELECT ST_SetSRID(ST_MakePoint(
                       ST_XMin(env) + random() * (ST_XMax(env) - ST_XMin(env)),
                       ST_YMin(env) + random() * (ST_YMax(env) - ST_YMin(env))), 4326) AS p
              FROM box, generate_series(1, 1000))
SELECT 1000 AS n, 2 AS run_no,
       round((SELECT count(*) FROM pts, park WHERE ST_Contains(park.geom, pts.p))::numeric
             / (SELECT count(*) FROM pts)
             * (SELECT ST_Area(env::geography) FROM box)) AS area_monte_carlo_m2,
       (SELECT round(ST_Area(geom::geography)) FROM park) AS area_exact_m2;

WITH park AS (SELECT geom FROM areas WHERE name = 'Парк Супутник'),
     box  AS (SELECT ST_Envelope(geom) AS env FROM park),
     pts  AS (SELECT ST_SetSRID(ST_MakePoint(
                       ST_XMin(env) + random() * (ST_XMax(env) - ST_XMin(env)),
                       ST_YMin(env) + random() * (ST_YMax(env) - ST_YMin(env))), 4326) AS p
              FROM box, generate_series(1, 1000))
SELECT 1000 AS n, 3 AS run_no,
       round((SELECT count(*) FROM pts, park WHERE ST_Contains(park.geom, pts.p))::numeric
             / (SELECT count(*) FROM pts)
             * (SELECT ST_Area(env::geography) FROM box)) AS area_monte_carlo_m2,
       (SELECT round(ST_Area(geom::geography)) FROM park) AS area_exact_m2;

-- n = 10000 (три запуски)
WITH park AS (SELECT geom FROM areas WHERE name = 'Парк Супутник'),
     box  AS (SELECT ST_Envelope(geom) AS env FROM park),
     pts  AS (SELECT ST_SetSRID(ST_MakePoint(
                       ST_XMin(env) + random() * (ST_XMax(env) - ST_XMin(env)),
                       ST_YMin(env) + random() * (ST_YMax(env) - ST_YMin(env))), 4326) AS p
              FROM box, generate_series(1, 10000))
SELECT 10000 AS n, 1 AS run_no,
       round((SELECT count(*) FROM pts, park WHERE ST_Contains(park.geom, pts.p))::numeric
             / (SELECT count(*) FROM pts)
             * (SELECT ST_Area(env::geography) FROM box)) AS area_monte_carlo_m2,
       (SELECT round(ST_Area(geom::geography)) FROM park) AS area_exact_m2;

WITH park AS (SELECT geom FROM areas WHERE name = 'Парк Супутник'),
     box  AS (SELECT ST_Envelope(geom) AS env FROM park),
     pts  AS (SELECT ST_SetSRID(ST_MakePoint(
                       ST_XMin(env) + random() * (ST_XMax(env) - ST_XMin(env)),
                       ST_YMin(env) + random() * (ST_YMax(env) - ST_YMin(env))), 4326) AS p
              FROM box, generate_series(1, 10000))
SELECT 10000 AS n, 2 AS run_no,
       round((SELECT count(*) FROM pts, park WHERE ST_Contains(park.geom, pts.p))::numeric
             / (SELECT count(*) FROM pts)
             * (SELECT ST_Area(env::geography) FROM box)) AS area_monte_carlo_m2,
       (SELECT round(ST_Area(geom::geography)) FROM park) AS area_exact_m2;

WITH park AS (SELECT geom FROM areas WHERE name = 'Парк Супутник'),
     box  AS (SELECT ST_Envelope(geom) AS env FROM park),
     pts  AS (SELECT ST_SetSRID(ST_MakePoint(
                       ST_XMin(env) + random() * (ST_XMax(env) - ST_XMin(env)),
                       ST_YMin(env) + random() * (ST_YMax(env) - ST_YMin(env))), 4326) AS p
              FROM box, generate_series(1, 10000))
SELECT 10000 AS n, 3 AS run_no,
       round((SELECT count(*) FROM pts, park WHERE ST_Contains(park.geom, pts.p))::numeric
             / (SELECT count(*) FROM pts)
             * (SELECT ST_Area(env::geography) FROM box)) AS area_monte_carlo_m2,
       (SELECT round(ST_Area(geom::geography)) FROM park) AS area_exact_m2;

-- n = 100000 (три запуски)
WITH park AS (SELECT geom FROM areas WHERE name = 'Парк Супутник'),
     box  AS (SELECT ST_Envelope(geom) AS env FROM park),
     pts  AS (SELECT ST_SetSRID(ST_MakePoint(
                       ST_XMin(env) + random() * (ST_XMax(env) - ST_XMin(env)),
                       ST_YMin(env) + random() * (ST_YMax(env) - ST_YMin(env))), 4326) AS p
              FROM box, generate_series(1, 100000))
SELECT 100000 AS n, 1 AS run_no,
       round((SELECT count(*) FROM pts, park WHERE ST_Contains(park.geom, pts.p))::numeric
             / (SELECT count(*) FROM pts)
             * (SELECT ST_Area(env::geography) FROM box)) AS area_monte_carlo_m2,
       (SELECT round(ST_Area(geom::geography)) FROM park) AS area_exact_m2;

WITH park AS (SELECT geom FROM areas WHERE name = 'Парк Супутник'),
     box  AS (SELECT ST_Envelope(geom) AS env FROM park),
     pts  AS (SELECT ST_SetSRID(ST_MakePoint(
                       ST_XMin(env) + random() * (ST_XMax(env) - ST_XMin(env)),
                       ST_YMin(env) + random() * (ST_YMax(env) - ST_YMin(env))), 4326) AS p
              FROM box, generate_series(1, 100000))
SELECT 100000 AS n, 2 AS run_no,
       round((SELECT count(*) FROM pts, park WHERE ST_Contains(park.geom, pts.p))::numeric
             / (SELECT count(*) FROM pts)
             * (SELECT ST_Area(env::geography) FROM box)) AS area_monte_carlo_m2,
       (SELECT round(ST_Area(geom::geography)) FROM park) AS area_exact_m2;

WITH park AS (SELECT geom FROM areas WHERE name = 'Парк Супутник'),
     box  AS (SELECT ST_Envelope(geom) AS env FROM park),
     pts  AS (SELECT ST_SetSRID(ST_MakePoint(
                       ST_XMin(env) + random() * (ST_XMax(env) - ST_XMin(env)),
                       ST_YMin(env) + random() * (ST_YMax(env) - ST_YMin(env))), 4326) AS p
              FROM box, generate_series(1, 100000))
SELECT 100000 AS n, 3 AS run_no,
       round((SELECT count(*) FROM pts, park WHERE ST_Contains(park.geom, pts.p))::numeric
             / (SELECT count(*) FROM pts)
             * (SELECT ST_Area(env::geography) FROM box)) AS area_monte_carlo_m2,
       (SELECT round(ST_Area(geom::geography)) FROM park) AS area_exact_m2;
