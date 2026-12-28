-- Kontroller: problem_rows sütununda her satır 0 olmalı
SELECT '01 satir ya rental ya rejected tablosunda' AS kontrol, count(*) AS problem_rows
FROM staging.rentals s
WHERE EXISTS (SELECT 1 FROM rental.rental r WHERE r.rental_no = s.rental_no)
    = EXISTS (SELECT 1 FROM rental.rejected_rental j WHERE j.rental_no = s.rental_no)
UNION ALL
SELECT '02 toplam = gun x (gunluk fiyat + ekstralar)', count(*)
FROM rental.rental r
WHERE r.status = 'Returned'
  AND r.total_amount <> greatest(1, ceil(extract(epoch FROM r.actual_return - r.actual_pickup) / 86400))
      * (r.daily_rate + (SELECT coalesce(sum(x.price_per_day), 0)
                         FROM rental.rental_extra x WHERE x.rental_no = r.rental_no))
UNION ALL
SELECT '03 fiyat = rezervasyon anindaki fiyat', count(*)
FROM rental.rental r
WHERE r.daily_rate IS DISTINCT FROM (
        SELECT p.daily_rate FROM rental.category_price p
        WHERE p.category_id = r.category_id AND p.valid_from <= r.booked_at
        ORDER BY p.valid_from DESC LIMIT 1)
UNION ALL
SELECT '04 donen kiralamanin tek ve dogru odemesi var', count(*)
FROM rental.rental r
WHERE r.status = 'Returned'
  AND 1 <> (SELECT count(*) FROM rental.payment p
            WHERE p.rental_no = r.rental_no AND p.status = 'Paid' AND p.amount = r.total_amount)
UNION ALL
SELECT '05 aracin kilometresi devam ediyor', count(*)
FROM (SELECT km_out, lag(km_in) OVER (PARTITION BY vehicle_id ORDER BY actual_pickup) AS previous_km_in
      FROM rental.rental WHERE vehicle_id IS NOT NULL) t
WHERE km_out <> previous_km_in
UNION ALL
SELECT '06 arac kendi ev subesinden alindi', count(*)
FROM rental.rental r
WHERE r.vehicle_id IS NOT NULL
  AND r.pickup_branch_id IS DISTINCT FROM (
        SELECT h.branch_id FROM rental.vehicle_home h
        WHERE h.vehicle_id = r.vehicle_id AND h.valid_from <= r.actual_pickup
        ORDER BY h.valid_from DESC LIMIT 1)
UNION ALL
SELECT '07 arac rezerve edilen kategoriden', count(*)
FROM rental.rental r
JOIN rental.vehicle v       ON v.vehicle_id = r.vehicle_id
JOIN rental.vehicle_model m ON m.model_id = v.model_id
WHERE m.category_id <> r.category_id
UNION ALL
SELECT '08 bakimdaki arac kirada degil', count(*)
FROM rental.maintenance m
JOIN rental.rental r ON r.vehicle_id = m.vehicle_id
 AND r.actual_pickup::date <= m.end_date
 AND coalesce(r.actual_return::date, 'infinity') >= m.start_date
ORDER BY 1;
