-- Bir günün bütün işini sırayla yapar: yükle, temizle, kontrol et, veri ambarını güncelle, sonuçları göster
-- 1. gün: -v day=day1 -v export_date=2026-10-01
-- 2. gün: -v day=day2 -v export_date=2026-11-01
\echo '=== 1. CSV dosyalari -> staging'
\ir 03_load_staging.sql
\echo '=== 2. staging -> rental'
\ir 05_load_rental.sql
\echo '=== 3. Kontroller (hepsi 0 olmali)'
\ir 06_checks.sql
\echo '=== 4. rental -> rental_dwh (ETL)'
\ir 08_etl.sql
\echo '=== 5. Sonuclar'
\ir 09_results.sql
