-- Proje metnindeki 5. bölümle karşılaştırılacak sayılar
SELECT * FROM (VALUES
 ( 1, 'Branches',                 (SELECT count(*) FROM rental.branch)),
 ( 2, 'Categories',               (SELECT count(*) FROM rental.category)),
 ( 3, 'Category prices',          (SELECT count(*) FROM rental.category_price)),
 ( 4, 'Vehicles',                 (SELECT count(*) FROM rental.vehicle)),
 ( 5, 'Customers',                (SELECT count(*) FROM rental.customer)),
 ( 6, 'Rentals',                  (SELECT count(*) FROM rental.rental)),
 ( 7, 'Rejected rows',            (SELECT count(*) FROM rental.rejected_rental)),
 ( 8, 'Rental and extra pairs',   (SELECT count(*) FROM rental.rental_extra)),
 ( 9, 'Payments',                 (SELECT count(*) FROM rental.payment)),
 (10, 'Maintenance stops',        (SELECT count(*) FROM rental.maintenance)),
 (11, 'Vehicle versions',         (SELECT count(*) FROM rental_dwh.dim_vehicle WHERE vehicle_sk <> -1)),
 (12, 'Rows of the extras fact',  (SELECT count(*) FROM rental_dwh.fact_rental_extra)),
 (13, 'Vehicle days',             (SELECT count(*) FROM rental_dwh.fact_vehicle_day))
) AS t(no, name, value) ORDER BY no;

SELECT reason, count(*) FROM rental.rejected_rental GROUP BY reason ORDER BY reason;

SELECT status, count(*) AS rentals FROM rental_dwh.fact_rental GROUP BY status ORDER BY status;

SELECT sum(total_amount) AS revenue, sum(rental_amount) AS daily_prices, sum(extras_amount) AS extras,
       sum(billed_days) AS billed_days, sum(km_driven) AS kilometres
FROM rental_dwh.fact_rental WHERE status = 'Returned';

SELECT status, count(*) AS vehicle_days FROM rental_dwh.fact_vehicle_day GROUP BY status ORDER BY status DESC;
