-- staging şemasından rental şemasına yükleme. Tekrar çalıştırmak güvenli.
-- Komutta dosyanın tarihi verilir: -v export_date=2026-10-01
BEGIN;

INSERT INTO rental.load_log (export_at, last_booking_at)
SELECT :'export_date'::timestamp, max(booked_at::timestamp) FROM staging.rentals
ON CONFLICT (export_at) DO UPDATE SET last_booking_at = EXCLUDED.last_booking_at
WHERE load_log.last_booking_at <> EXCLUDED.last_booking_at;

-- 1. Her satırı kontrol et: sorun varsa sebebini yaz
CREATE TEMP TABLE checked ON COMMIT DROP AS
SELECT s.*,
       CASE
         WHEN s.plate IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM staging.fleet f WHERE f.plate = s.plate)
           THEN 'plate is not in the fleet file'
         WHEN s.actual_return::timestamp <= s.actual_pickup::timestamp
           THEN 'return is not after pickup'
         WHEN EXISTS (SELECT 1 FROM unnest(string_to_array(s.extras, '; ')) AS x(name)
                      WHERE x.name NOT IN (SELECT extra FROM staging.extras))
           THEN 'unknown extra'
       END AS reason
FROM staging.rentals s;

INSERT INTO rental.rejected_rental (rental_no, export_at, reason, raw_row)
SELECT c.rental_no, :'export_date'::timestamp, c.reason, to_jsonb(c) - 'reason'
FROM checked c WHERE c.reason IS NOT NULL
ON CONFLICT (rental_no, export_at) DO NOTHING;

CREATE TEMP TABLE good ON COMMIT DROP AS
SELECT * FROM checked WHERE reason IS NULL;

-- 2. Şubeler, kategoriler, fiyatlar, ekstralar
INSERT INTO rental.branch (name, city)
SELECT home_branch, home_branch_city FROM staging.fleet
UNION SELECT pickup_branch, pickup_branch_city FROM good
UNION SELECT return_branch, return_branch_city FROM good
ON CONFLICT (name) DO NOTHING;

INSERT INTO rental.category (name)
SELECT DISTINCT category FROM staging.price_list
ON CONFLICT (name) DO NOTHING;

INSERT INTO rental.category_price (category_id, valid_from, daily_rate)
SELECT c.category_id, p.valid_from::date, p.daily_rate::numeric
FROM staging.price_list p JOIN rental.category c ON c.name = p.category
ON CONFLICT (category_id, valid_from) DO NOTHING;

INSERT INTO rental.extra (name, price_per_day)
SELECT extra, price_per_day::numeric FROM staging.extras
ON CONFLICT (name) DO NOTHING;

-- 3. Araçlar ve ev şubeleri
INSERT INTO rental.vehicle_model (make, name, category_id)
SELECT DISTINCT f.make, f.model, c.category_id
FROM staging.fleet f JOIN rental.category c ON c.name = f.category
ON CONFLICT (name) DO NOTHING;

INSERT INTO rental.vehicle (plate, model_id, model_year, in_fleet_since)
SELECT f.plate, m.model_id, f.model_year::int, f.in_fleet_since::date
FROM staging.fleet f JOIN rental.vehicle_model m ON m.name = f.model
ON CONFLICT (plate) DO NOTHING;

-- araç taşındıysa home_branch_since yeni olur ve yeni bir satır eklenir
INSERT INTO rental.vehicle_home (vehicle_id, valid_from, branch_id)
SELECT v.vehicle_id, f.home_branch_since::date, b.branch_id
FROM staging.fleet f
JOIN rental.vehicle v ON v.plate = f.plate
JOIN rental.branch  b ON b.name  = f.home_branch
ON CONFLICT (vehicle_id, valid_from) DO NOTHING;

INSERT INTO rental.maintenance (vehicle_id, start_date, end_date, kind, cost)
SELECT v.vehicle_id, m.start_date::date, m.end_date::date, m.kind, m.cost::numeric
FROM staging.maintenance m JOIN rental.vehicle v ON v.plate = m.plate
ON CONFLICT (vehicle_id, start_date) DO NOTHING;

-- 4. Müşteriler: temizle, her ehliyet için en yeni rezervasyonu al
INSERT INTO rental.customer (driving_licence_no, full_name, email, phone, city, info_from)
SELECT driving_licence_no,
       initcap(regexp_replace(trim(customer_name), '\s+', ' ', 'g')),
       lower(trim(customer_email)),
       '+90' || right(regexp_replace(customer_phone, '\D', '', 'g'), 10),
       trim(customer_city),
       booked_at::timestamp
FROM (SELECT g.*, row_number() OVER (PARTITION BY driving_licence_no
                                     ORDER BY booked_at::timestamp DESC) AS rn
      FROM good g) t
WHERE rn = 1
ON CONFLICT (driving_licence_no) DO UPDATE
   SET full_name = EXCLUDED.full_name, email = EXCLUDED.email, phone = EXCLUDED.phone,
       city = EXCLUDED.city, info_from = EXCLUDED.info_from
 WHERE EXCLUDED.info_from > customer.info_from;      -- eski bilgi yeniyi ezmez

-- 5. Kiralamalar: yeni ise ekle, değiştiyse güncelle
INSERT INTO rental.rental AS r (
       rental_no, customer_id, category_id, pickup_branch_id, return_branch_id, vehicle_id,
       status, booked_at, daily_rate, planned_pickup, planned_return,
       actual_pickup, actual_return, km_out, km_in, total_amount, export_at)
SELECT g.rental_no, cu.customer_id, ca.category_id, pb.branch_id, rb.branch_id, v.vehicle_id,
       g.status, g.booked_at::timestamp, g.daily_rate::numeric,
       g.planned_pickup::timestamp, g.planned_return::timestamp,
       g.actual_pickup::timestamp, g.actual_return::timestamp,
       g.km_out::int, g.km_in::int, g.total_amount::numeric, :'export_date'::timestamp
FROM good g
JOIN rental.customer cu ON cu.driving_licence_no = g.driving_licence_no
JOIN rental.category ca ON ca.name = g.category
JOIN rental.branch   pb ON pb.name = g.pickup_branch
JOIN rental.branch   rb ON rb.name = g.return_branch
LEFT JOIN rental.vehicle v ON v.plate = g.plate      -- henüz araç yoksa NULL kalır
ON CONFLICT (rental_no) DO UPDATE
   SET return_branch_id = EXCLUDED.return_branch_id, vehicle_id = EXCLUDED.vehicle_id,
       status = EXCLUDED.status,
       planned_pickup = EXCLUDED.planned_pickup, planned_return = EXCLUDED.planned_return,
       actual_pickup = EXCLUDED.actual_pickup, actual_return = EXCLUDED.actual_return,
       km_out = EXCLUDED.km_out, km_in = EXCLUDED.km_in,
       total_amount = EXCLUDED.total_amount, export_at = EXCLUDED.export_at
 WHERE EXCLUDED.export_at > r.export_at;             -- eski dosya yeni durumu ezmez

INSERT INTO rental.rental_extra (rental_no, extra_id, price_per_day)
SELECT g.rental_no, e.extra_id, e.price_per_day
FROM good g
CROSS JOIN LATERAL unnest(string_to_array(g.extras, '; ')) AS x(name)
JOIN rental.extra e ON e.name = x.name
ON CONFLICT (rental_no, extra_id) DO NOTHING;

-- 6. Ödemeler
INSERT INTO rental.payment (payment_ref, rental_no, paid_at, method, amount, status)
SELECT payment_ref, rental_no, paid_at::timestamp, method, amount::numeric, status
FROM staging.payments
ON CONFLICT (payment_ref) DO NOTHING;

COMMIT;
