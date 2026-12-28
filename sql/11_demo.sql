-- Demo: bir kiralama ve taşınan araçlar

\echo 'R-000515, operasyonel model'
SELECT r.rental_no, r.status, v.plate, r.actual_pickup, r.actual_return, r.total_amount
FROM rental.rental r LEFT JOIN rental.vehicle v ON v.vehicle_id = r.vehicle_id
WHERE r.rental_no = 'R-000515';

\echo 'R-000515, veri ambari'
SELECT f.rental_no, f.status, v.plate, f.pickup_date_key, f.return_date_key, f.billed_days, f.total_amount
FROM rental_dwh.fact_rental f JOIN rental_dwh.dim_vehicle v ON v.vehicle_sk = f.vehicle_sk
WHERE f.rental_no = 'R-000515';

\echo 'Tasinan araclar, operasyonel model'
SELECT v.plate, b.name AS home_branch, h.valid_from
FROM rental.vehicle_home h
JOIN rental.vehicle v ON v.vehicle_id = h.vehicle_id
JOIN rental.branch  b ON b.branch_id  = h.branch_id
WHERE (SELECT count(*) FROM rental.vehicle_home x WHERE x.vehicle_id = h.vehicle_id) > 1
ORDER BY 1, 3;

\echo 'Tasinan araclar, veri ambari'
SELECT v.plate, v.home_branch_name, v.valid_from, v.valid_to,
       (SELECT count(*) FROM rental_dwh.fact_vehicle_day d WHERE d.vehicle_sk = v.vehicle_sk) AS vehicle_days,
       (SELECT count(*) FROM rental_dwh.fact_rental f WHERE f.vehicle_sk = v.vehicle_sk) AS rentals,
       (SELECT sum(total_amount) FROM rental_dwh.fact_rental f WHERE f.vehicle_sk = v.vehicle_sk) AS revenue
FROM rental_dwh.dim_vehicle v
WHERE (SELECT count(*) FROM rental_dwh.dim_vehicle x WHERE x.vehicle_nk = v.vehicle_nk) > 1
ORDER BY 1, 3;
