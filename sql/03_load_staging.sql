-- CSV dosyalarını staging tablolarına yükler.
-- Hangi gün: komutta -v day=day1 ya da -v day=day2

\set rentals_file     '/data/' :day '/rentals_export.csv'
\set fleet_file       '/data/' :day '/fleet_export.csv'
\set price_file       '/data/' :day '/price_list.csv'
\set payments_file    '/data/' :day '/payments.csv'
\set maintenance_file '/data/' :day '/maintenance.csv'

BEGIN;

-- Önce tabloları boşalt: aynı dosya iki kez yüklenirse satırlar çoğalmaz
TRUNCATE staging.rentals, staging.fleet, staging.price_list,
         staging.payments, staging.maintenance, staging.extras;

COPY staging.rentals     FROM :'rentals_file'     WITH (FORMAT csv, HEADER true);
COPY staging.fleet       FROM :'fleet_file'       WITH (FORMAT csv, HEADER true);
COPY staging.price_list  FROM :'price_file'       WITH (FORMAT csv, HEADER true);
COPY staging.payments    FROM :'payments_file'    WITH (FORMAT csv, HEADER true);
COPY staging.maintenance FROM :'maintenance_file' WITH (FORMAT csv, HEADER true);
COPY staging.extras      FROM '/data/extras.csv'  WITH (FORMAT csv, HEADER true);

COMMIT;

-- Kontrol: her tabloda kaç satır var?
SELECT 'rentals' AS tablo, count(*) AS satir FROM staging.rentals
UNION ALL SELECT 'fleet',       count(*) FROM staging.fleet
UNION ALL SELECT 'price_list',  count(*) FROM staging.price_list
UNION ALL SELECT 'payments',    count(*) FROM staging.payments
UNION ALL SELECT 'maintenance', count(*) FROM staging.maintenance
UNION ALL SELECT 'extras',      count(*) FROM staging.extras;
