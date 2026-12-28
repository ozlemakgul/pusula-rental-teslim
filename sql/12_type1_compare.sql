-- Rapor 3, iki türlü: Type 2 (bizim model) ve Type 1 (geçmiş tutulmasaydı), Ekim 2026
SELECT t2.branch, t2.vehicle_days AS type2_days, t1.vehicle_days AS type1_days,
       t2.rented_days AS type2_rented, t1.rented_days AS type1_rented
FROM (SELECT v.home_branch_name AS branch, count(*) AS vehicle_days,
             count(*) FILTER (WHERE f.status = 'Rented') AS rented_days
      FROM rental_dwh.fact_vehicle_day f
      JOIN rental_dwh.dim_date    d ON d.date_key = f.date_key AND d.year_month = '2026-10'
      JOIN rental_dwh.dim_vehicle v ON v.vehicle_sk = f.vehicle_sk          -- o gün geçerli olan versiyon
      GROUP BY 1) t2
JOIN (SELECT v.home_branch_name AS branch, count(*) AS vehicle_days,
             count(*) FILTER (WHERE f.status = 'Rented') AS rented_days
      FROM rental_dwh.fact_vehicle_day f
      JOIN rental_dwh.dim_date    d ON d.date_key = f.date_key AND d.year_month = '2026-10'
      JOIN rental_dwh.dim_vehicle v ON v.vehicle_nk = f.vehicle_nk AND v.is_current   -- hep son şube
      GROUP BY 1) t1 USING (branch)
ORDER BY 1;
