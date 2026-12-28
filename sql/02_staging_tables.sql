-- Ham veri tabloları: CSV dosyalarıyla aynı sütunlar, hepsi TEXT

CREATE TABLE IF NOT EXISTS staging.rentals (
    rental_no            TEXT,
    booked_at            TEXT,
    status               TEXT,
    customer_name        TEXT,
    customer_email       TEXT,
    customer_phone       TEXT,
    driving_licence_no   TEXT,
    customer_city        TEXT,
    pickup_branch        TEXT,
    pickup_branch_city   TEXT,
    return_branch        TEXT,
    return_branch_city   TEXT,
    category             TEXT,
    daily_rate           TEXT,
    extras               TEXT,
    planned_pickup       TEXT,
    planned_return       TEXT,
    plate                TEXT,
    make                 TEXT,
    model                TEXT,
    actual_pickup        TEXT,
    actual_return        TEXT,
    km_out               TEXT,
    km_in                TEXT,
    total_amount         TEXT
);

CREATE TABLE IF NOT EXISTS staging.fleet (
    plate                TEXT,
    make                 TEXT,
    model                TEXT,
    model_year           TEXT,
    category             TEXT,
    home_branch          TEXT,
    home_branch_city     TEXT,
    home_branch_since    TEXT,
    in_fleet_since       TEXT
);

CREATE TABLE IF NOT EXISTS staging.price_list (
    category             TEXT,
    daily_rate           TEXT,
    valid_from           TEXT
);

CREATE TABLE IF NOT EXISTS staging.payments (
    payment_ref          TEXT,
    rental_no            TEXT,
    paid_at              TEXT,
    method               TEXT,
    amount               TEXT,
    status               TEXT
);

CREATE TABLE IF NOT EXISTS staging.maintenance (
    plate                TEXT,
    start_date           TEXT,
    end_date             TEXT,
    kind                 TEXT,
    cost                 TEXT
);

CREATE TABLE IF NOT EXISTS staging.extras (
    extra                TEXT,
    price_per_day        TEXT
);
