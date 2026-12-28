-- ETL: rental şemasından rental_dwh şemasına. Her yüklemeden sonra çalışır, tekrar çalıştırmak güvenli.
-- Sıra önemli: önce dimension'lar, sonra fact'ler.
BEGIN;

-- 1. Takvim
INSERT INTO rental_dwh.dim_date
SELECT to_char(d, 'YYYYMMDD')::int, d::date, extract(isodow FROM d)::int, to_char(d, 'FMDay'),
       extract(month FROM d)::int, to_char(d, 'FMMonth'), to_char(d, 'YYYY-MM'),
       extract(quarter FROM d)::int, extract(year FROM d)::int, extract(isodow FROM d) IN (6, 7)
FROM generate_series('2026-01-01'::timestamp, '2027-12-31'::timestamp, INTERVAL '1 day') AS g(d)
ON CONFLICT (date_key) DO NOTHING;

-- 2. Type 1 dimension'lar
INSERT INTO rental_dwh.dim_branch (branch_nk, branch_name, city)
SELECT branch_id, name, city FROM rental.branch
ON CONFLICT (branch_nk) DO NOTHING;

INSERT INTO rental_dwh.dim_category (category_nk, category_name)
SELECT category_id, name FROM rental.category
ON CONFLICT (category_nk) DO NOTHING;

INSERT INTO rental_dwh.dim_extra (extra_nk, extra_name)
SELECT extra_id, name FROM rental.extra
ON CONFLICT (extra_nk) DO NOTHING;

INSERT INTO rental_dwh.dim_customer AS d (customer_nk, driving_licence_no, full_name, email, phone, city)
SELECT customer_id, driving_licence_no, full_name, email, phone, city FROM rental.customer
ON CONFLICT (customer_nk) DO UPDATE
   SET full_name = EXCLUDED.full_name, email = EXCLUDED.email,
       phone = EXCLUDED.phone, city = EXCLUDED.city
 WHERE (d.full_name, d.email, d.phone, d.city)
       IS DISTINCT FROM (EXCLUDED.full_name, EXCLUDED.email, EXCLUDED.phone, EXCLUDED.city);

-- 3. Araç dimension'ı, SCD Type 2
-- 3a. Kaynaktaki versiyonlar: bir versiyon, sonraki taşınma gününe kadar geçerli
CREATE TEMP TABLE src_vehicle ON COMMIT DROP AS
SELECT v.vehicle_id, v.plate, m.make, m.name AS model, v.model_year, c.name AS category_name,
       b.name AS home_branch_name, b.city AS home_branch_city, h.valid_from,
       coalesce(lead(h.valid_from) OVER (PARTITION BY v.vehicle_id ORDER BY h.valid_from),
                'infinity') AS valid_to
FROM rental.vehicle v
JOIN rental.vehicle_model m ON m.model_id = v.model_id
JOIN rental.category c      ON c.category_id = m.category_id
JOIN rental.vehicle_home h  ON h.vehicle_id = v.vehicle_id
JOIN rental.branch b        ON b.branch_id = h.branch_id;

-- 3b. Araç taşındıysa eski versiyonu kapat
UPDATE rental_dwh.dim_vehicle d
   SET valid_to = s.valid_to, is_current = FALSE
  FROM src_vehicle s
 WHERE d.vehicle_nk = s.vehicle_id AND d.valid_from = s.valid_from
   AND d.is_current AND s.valid_to <> 'infinity';

-- 3c. Yeni versiyonları ekle
INSERT INTO rental_dwh.dim_vehicle (vehicle_nk, plate, make, model, model_year, category_name,
       home_branch_name, home_branch_city, valid_from, valid_to, is_current)
SELECT vehicle_id, plate, make, model, model_year, category_name,
       home_branch_name, home_branch_city, valid_from, valid_to, valid_to = 'infinity'
FROM src_vehicle
ON CONFLICT (vehicle_nk, valid_from) DO NOTHING;

-- 4. FACT 1: kiralamalar. Yeni kiralama eklenir, değişen kiralamanın satırı güncellenir
INSERT INTO rental_dwh.fact_rental AS f
SELECT r.rental_no, dc.customer_sk, dg.category_sk,
       coalesce(dv.vehicle_sk, -1),
       pb.branch_sk, rb.branch_sk,
       to_char(r.booked_at,      'YYYYMMDD')::int,
       to_char(r.planned_pickup, 'YYYYMMDD')::int,
       to_char(r.planned_return, 'YYYYMMDD')::int,
       to_char(r.actual_pickup,  'YYYYMMDD')::int,
       to_char(r.actual_return,  'YYYYMMDD')::int,
       r.status,
       r.pickup_branch_id <> r.return_branch_id,
       r.actual_return > r.planned_return + INTERVAL '1 hour',
       r.daily_rate,
       b.days,
       b.days * r.daily_rate,
       b.days * e.extras_per_day,
       r.total_amount,
       r.km_in - r.km_out
FROM rental.rental r
JOIN rental_dwh.dim_customer dc ON dc.customer_nk = r.customer_id
JOIN rental_dwh.dim_category dg ON dg.category_nk = r.category_id
JOIN rental_dwh.dim_branch   pb ON pb.branch_nk   = r.pickup_branch_id
JOIN rental_dwh.dim_branch   rb ON rb.branch_nk   = r.return_branch_id
-- aracın, alındığı gün geçerli olan versiyonu
LEFT JOIN rental_dwh.dim_vehicle dv ON dv.vehicle_nk = r.vehicle_id
      AND r.actual_pickup::date >= dv.valid_from AND r.actual_pickup::date < dv.valid_to
-- başlayan gün tam gün sayılır, en az 1 gün; dönmediyse NULL
CROSS JOIN LATERAL (SELECT CASE WHEN r.status = 'Returned'
       THEN greatest(1, ceil(extract(epoch FROM r.actual_return - r.actual_pickup) / 86400))::int END AS days) b
CROSS JOIN LATERAL (SELECT coalesce(sum(x.price_per_day), 0) AS extras_per_day
       FROM rental.rental_extra x WHERE x.rental_no = r.rental_no) e
ON CONFLICT (rental_no) DO UPDATE
   SET vehicle_sk = EXCLUDED.vehicle_sk, return_branch_sk = EXCLUDED.return_branch_sk,
       planned_pickup_date_key = EXCLUDED.planned_pickup_date_key,
       planned_return_date_key = EXCLUDED.planned_return_date_key,
       pickup_date_key = EXCLUDED.pickup_date_key, return_date_key = EXCLUDED.return_date_key,
       status = EXCLUDED.status, is_one_way = EXCLUDED.is_one_way, is_late = EXCLUDED.is_late,
       billed_days = EXCLUDED.billed_days, rental_amount = EXCLUDED.rental_amount,
       extras_amount = EXCLUDED.extras_amount, total_amount = EXCLUDED.total_amount,
       km_driven = EXCLUDED.km_driven
 WHERE f IS DISTINCT FROM EXCLUDED;                  -- değişmeyen satıra dokunma

-- 5. FACT 2: dönmüş kiralamaların ekstraları
INSERT INTO rental_dwh.fact_rental_extra
SELECT f.rental_no, de.extra_sk, f.customer_sk, f.vehicle_sk, f.pickup_branch_sk,
       f.pickup_date_key, f.return_date_key,
       x.price_per_day, f.billed_days, f.billed_days * x.price_per_day
FROM rental_dwh.fact_rental f
JOIN rental.rental_extra x  ON x.rental_no = f.rental_no
JOIN rental_dwh.dim_extra de ON de.extra_nk = x.extra_id
WHERE f.status = 'Returned'
ON CONFLICT (rental_no, extra_sk) DO NOTHING;

-- 6. FACT 3: araç günleri. 1 Temmuz 2026'dan (ya da filoya girişten) dosya tarihinden önceki güne kadar
INSERT INTO rental_dwh.fact_vehicle_day (vehicle_nk, date_key, vehicle_sk, status)
SELECT v.vehicle_id, dd.date_key, dv.vehicle_sk,
       CASE
         WHEN EXISTS (SELECT 1 FROM rental.rental r
                      WHERE r.vehicle_id = v.vehicle_id
                        AND r.actual_pickup::date <= dd.full_date
                        AND coalesce(r.actual_return::date, 'infinity') >= dd.full_date) THEN 'Rented'
         WHEN EXISTS (SELECT 1 FROM rental.maintenance m
                      WHERE m.vehicle_id = v.vehicle_id
                        AND dd.full_date BETWEEN m.start_date AND m.end_date) THEN 'Maintenance'
         ELSE 'Idle'
       END
FROM rental.vehicle v
JOIN rental_dwh.dim_date dd
  ON dd.full_date >= greatest(v.in_fleet_since, DATE '2026-07-01')
 AND dd.full_date <  (SELECT max(export_at)::date FROM rental.load_log)
JOIN rental_dwh.dim_vehicle dv ON dv.vehicle_nk = v.vehicle_id
 AND dd.full_date >= dv.valid_from AND dd.full_date < dv.valid_to
ON CONFLICT (vehicle_nk, date_key) DO NOTHING;       -- eski günler değişmez

COMMIT;
