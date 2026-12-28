-- Operasyonel model: rental şeması, 3. normal form (3NF)
CREATE EXTENSION IF NOT EXISTS btree_gist;   -- "aynı araç aynı anda iki kiralamada olamaz" kuralı için

-- Hangi günün dosyasını yükledik?
CREATE TABLE IF NOT EXISTS rental.load_log (
    export_at        TIMESTAMP PRIMARY KEY,
    last_booking_at  TIMESTAMP NOT NULL,
    -- yanlış tarih yazılırsa yükleme durur
    CONSTRAINT load_log_date_chk CHECK (last_booking_at <  export_at
                                    AND last_booking_at >= export_at - INTERVAL '1 month')
);

CREATE TABLE IF NOT EXISTS rental.branch (
    branch_id  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name       VARCHAR(100) NOT NULL UNIQUE,
    city       VARCHAR(100) NOT NULL
);

CREATE TABLE IF NOT EXISTS rental.category (
    category_id  INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name         VARCHAR(50) NOT NULL UNIQUE
);

-- Fiyat geçmişi: her fiyat değişikliği yeni bir satır
CREATE TABLE IF NOT EXISTS rental.category_price (
    category_id  INT  NOT NULL REFERENCES rental.category(category_id),
    valid_from   DATE NOT NULL,
    daily_rate   NUMERIC(10,2) NOT NULL CHECK (daily_rate > 0),
    PRIMARY KEY (category_id, valid_from)
);

-- Marka ve kategori araca değil modele bağlı: Egea her zaman Fiat ve Economy
CREATE TABLE IF NOT EXISTS rental.vehicle_model (
    model_id     INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    make         VARCHAR(50) NOT NULL,
    name         VARCHAR(50) NOT NULL UNIQUE,
    category_id  INT NOT NULL REFERENCES rental.category(category_id)
);

CREATE TABLE IF NOT EXISTS rental.vehicle (
    vehicle_id      INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    plate           VARCHAR(15) NOT NULL UNIQUE,
    model_id        INT  NOT NULL REFERENCES rental.vehicle_model(model_id),
    model_year      INT  NOT NULL CHECK (model_year BETWEEN 1990 AND 2100),
    in_fleet_since  DATE NOT NULL
);

-- Aracın ev şubesi geçmişi: araç taşınınca yeni bir satır
CREATE TABLE IF NOT EXISTS rental.vehicle_home (
    vehicle_id  INT  NOT NULL REFERENCES rental.vehicle(vehicle_id),
    valid_from  DATE NOT NULL,
    branch_id   INT  NOT NULL REFERENCES rental.branch(branch_id),
    PRIMARY KEY (vehicle_id, valid_from)
);

CREATE TABLE IF NOT EXISTS rental.customer (
    customer_id         INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    driving_licence_no  VARCHAR(20)  NOT NULL UNIQUE,
    full_name           VARCHAR(150) NOT NULL,
    email               VARCHAR(255) NOT NULL CHECK (email = lower(email)),
    phone               VARCHAR(13)  NOT NULL CHECK (phone ~ '^\+90[0-9]{10}$'),
    city                VARCHAR(100) NOT NULL,
    info_from           TIMESTAMP    NOT NULL   -- bilgilerin geldiği rezervasyonun zamanı
);

CREATE TABLE IF NOT EXISTS rental.extra (
    extra_id       INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name           VARCHAR(50) NOT NULL UNIQUE,
    price_per_day  NUMERIC(10,2) NOT NULL CHECK (price_per_day > 0)
);

CREATE TABLE IF NOT EXISTS rental.rental (
    rental_no         VARCHAR(10) PRIMARY KEY,
    customer_id       INT NOT NULL REFERENCES rental.customer(customer_id),
    category_id       INT NOT NULL REFERENCES rental.category(category_id),
    pickup_branch_id  INT NOT NULL REFERENCES rental.branch(branch_id),
    return_branch_id  INT NOT NULL REFERENCES rental.branch(branch_id),
    vehicle_id        INT REFERENCES rental.vehicle(vehicle_id),
    status            VARCHAR(10) NOT NULL
        CHECK (status IN ('Booked','Cancelled','No Show','Active','Returned')),
    booked_at         TIMESTAMP NOT NULL,
    daily_rate        NUMERIC(10,2) NOT NULL CHECK (daily_rate > 0),  -- rezervasyon anındaki fiyat
    planned_pickup    TIMESTAMP NOT NULL,
    planned_return    TIMESTAMP NOT NULL,
    actual_pickup     TIMESTAMP,
    actual_return     TIMESTAMP,
    km_out            INT CHECK (km_out >= 0),
    km_in             INT,
    total_amount      NUMERIC(12,2) CHECK (total_amount > 0),
    export_at         TIMESTAMP NOT NULL REFERENCES rental.load_log(export_at),

    CONSTRAINT rental_planned_chk CHECK (planned_return > planned_pickup),
    CONSTRAINT rental_actual_chk  CHECK (actual_return  > actual_pickup),
    CONSTRAINT rental_km_chk      CHECK (km_in >= km_out),

    -- hangi durumda hangi sütunlar dolu?
    CONSTRAINT rental_status_chk CHECK (
        (status IN ('Booked','Cancelled','No Show')
            AND num_nonnulls(vehicle_id, actual_pickup, km_out, actual_return, km_in, total_amount) = 0)
     OR (status = 'Active'
            AND num_nonnulls(vehicle_id, actual_pickup, km_out) = 3
            AND num_nonnulls(actual_return, km_in, total_amount) = 0)
     OR (status = 'Returned'
            AND num_nonnulls(vehicle_id, actual_pickup, km_out, actual_return, km_in, total_amount) = 6)),

    -- bir araç aynı anda tek kiralamada olabilir (dönüş yoksa süre sonsuz sayılır)
    CONSTRAINT rental_vehicle_no_overlap EXCLUDE USING gist (
        vehicle_id WITH =,
        tsrange(actual_pickup, actual_return) WITH &&)
        WHERE (vehicle_id IS NOT NULL)
        DEFERRABLE INITIALLY DEFERRED
);

-- Kiralama ile ekstra arasındaki çoktan çoğa ilişki (junction table)
CREATE TABLE IF NOT EXISTS rental.rental_extra (
    rental_no      VARCHAR(10) NOT NULL REFERENCES rental.rental(rental_no),
    extra_id       INT NOT NULL REFERENCES rental.extra(extra_id),
    price_per_day  NUMERIC(10,2) NOT NULL CHECK (price_per_day > 0),
    PRIMARY KEY (rental_no, extra_id)
);

CREATE TABLE IF NOT EXISTS rental.payment (
    payment_ref  VARCHAR(10) PRIMARY KEY,
    rental_no    VARCHAR(10) NOT NULL REFERENCES rental.rental(rental_no),
    paid_at      TIMESTAMP NOT NULL,
    method       VARCHAR(30) NOT NULL,
    amount       NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    status       VARCHAR(10) NOT NULL CHECK (status IN ('Paid','Failed'))
);
-- bir kiralamanın en fazla bir başarılı ödemesi olur
CREATE UNIQUE INDEX IF NOT EXISTS payment_one_paid_uq
    ON rental.payment (rental_no) WHERE status = 'Paid';

CREATE TABLE IF NOT EXISTS rental.maintenance (
    vehicle_id  INT  NOT NULL REFERENCES rental.vehicle(vehicle_id),
    start_date  DATE NOT NULL,
    end_date    DATE NOT NULL,
    kind        VARCHAR(50) NOT NULL,
    cost        NUMERIC(10,2) NOT NULL CHECK (cost >= 0),
    PRIMARY KEY (vehicle_id, start_date),
    CHECK (end_date >= start_date)
);

-- Kurala uymayan satırlar: sebebi ve satırın tamamı
CREATE TABLE IF NOT EXISTS rental.rejected_rental (
    rental_no  VARCHAR(10) NOT NULL,
    export_at  TIMESTAMP   NOT NULL REFERENCES rental.load_log(export_at),
    reason     VARCHAR(100) NOT NULL,
    raw_row    JSONB NOT NULL,
    PRIMARY KEY (rental_no, export_at)
);
