-- Raporlar. Revenue = dönmüş kiralamaların total_amount toplamı

\echo '1. Ay ve alis subesine gore gelir'
SELECT d.year_month, b.branch_name, count(*) AS rentals, sum(f.total_amount) AS revenue
FROM rental_dwh.fact_rental f
JOIN rental_dwh.dim_date   d ON d.date_key  = f.pickup_date_key
JOIN rental_dwh.dim_branch b ON b.branch_sk = f.pickup_branch_sk
WHERE f.status = 'Returned'
GROUP BY d.year_month, b.branch_name ORDER BY 1, 2;

\echo '2. Ay ve kategoriye gore doluluk'
SELECT d.year_month, v.category_name, count(*) AS vehicle_days,
       count(*) FILTER (WHERE f.status = 'Rented') AS rented_days,
       round(100.0 * count(*) FILTER (WHERE f.status = 'Rented') / count(*), 1) AS rented_pct
FROM rental_dwh.fact_vehicle_day f
JOIN rental_dwh.dim_date    d ON d.date_key   = f.date_key
JOIN rental_dwh.dim_vehicle v ON v.vehicle_sk = f.vehicle_sk
GROUP BY d.year_month, v.category_name ORDER BY 1, 2;

\echo '3. Ev subesine gore doluluk, Ekim 2026'
SELECT v.home_branch_name, count(DISTINCT f.vehicle_nk) AS vehicles, count(*) AS vehicle_days,
       count(*) FILTER (WHERE f.status = 'Rented') AS rented_days,
       round(100.0 * count(*) FILTER (WHERE f.status = 'Rented') / count(*), 1) AS rented_pct
FROM rental_dwh.fact_vehicle_day f
JOIN rental_dwh.dim_date    d ON d.date_key   = f.date_key
JOIN rental_dwh.dim_vehicle v ON v.vehicle_sk = f.vehicle_sk
WHERE d.year_month = '2026-10'
GROUP BY v.home_branch_name ORDER BY 1;

\echo '4. Tek yon ve gec donusler'
SELECT b.branch_name, count(*) AS returned,
       count(*) FILTER (WHERE f.is_one_way) AS one_way,
       count(*) FILTER (WHERE f.is_late) AS late
FROM rental_dwh.fact_rental f
JOIN rental_dwh.dim_branch b ON b.branch_sk = f.pickup_branch_sk
WHERE f.status = 'Returned'
GROUP BY b.branch_name ORDER BY 1;

\echo '5. Ekstralar'
SELECT e.extra_name, count(*) AS rentals, sum(f.days) AS days, sum(f.amount) AS revenue
FROM rental_dwh.fact_rental_extra f
JOIN rental_dwh.dim_extra e ON e.extra_sk = f.extra_sk
GROUP BY e.extra_name ORDER BY revenue DESC;

\echo '6. En cok gelir getiren 5 musteri'
SELECT c.driving_licence_no, c.full_name, c.city, count(*) AS rentals, sum(f.total_amount) AS revenue
FROM rental_dwh.fact_rental f
JOIN rental_dwh.dim_customer c ON c.customer_sk = f.customer_sk
WHERE f.status = 'Returned'
GROUP BY c.driving_licence_no, c.full_name, c.city ORDER BY revenue DESC LIMIT 5;

\echo '7. Karsilastirma: operasyonel model ve veri ambari, fark 0 olmali'
SELECT metric, rental_value, dwh_value, rental_value - dwh_value AS diff
FROM (VALUES
 ('rentals',      (SELECT count(*) FROM rental.rental)::numeric,
                  (SELECT count(*) FROM rental_dwh.fact_rental)::numeric),
 ('returned',     (SELECT count(*) FROM rental.rental WHERE status = 'Returned'),
                  (SELECT count(*) FROM rental_dwh.fact_rental WHERE status = 'Returned')),
 ('revenue',      (SELECT sum(total_amount) FROM rental.rental),
                  (SELECT sum(rental_amount + extras_amount) FROM rental_dwh.fact_rental)),
 ('paid',         (SELECT sum(amount) FROM rental.payment WHERE status = 'Paid'),
                  (SELECT sum(total_amount) FROM rental_dwh.fact_rental)),
 ('extras',       (SELECT sum(r.total_amount - r.daily_rate * f.billed_days)
                     FROM rental.rental r JOIN rental_dwh.fact_rental f USING (rental_no)),
                  (SELECT sum(amount) FROM rental_dwh.fact_rental_extra)),
 ('kilometres',   (SELECT sum(km_in - km_out) FROM rental.rental),
                  (SELECT sum(km_driven) FROM rental_dwh.fact_rental)),
 ('customers',    (SELECT count(*) FROM rental.customer),
                  (SELECT count(*) FROM rental_dwh.dim_customer))
) AS t(metric, rental_value, dwh_value);
