# Pusula Araç Kiralama: Veri Modelleme

VBO Data Engineering Bootcamp, Final Projesi 6.

Pusula Araç Kiralama'nın eski programı sadece geniş CSV dosyaları verebiliyor. Bu projede o dosyalardan önce temiz bir **operasyonel veritabanı** (3NF), sonra onun üstüne bir **veri ambarı** (yıldız şeması) kurdum. İki günün verisi aynı SQL dosyalarıyla yükleniyor ve bütün sonuçlar proje metnindeki sayılarla aynı.

```
 CSV dosyaları  -->  staging      -->  rental             -->  rental_dwh          -->  raporlar
 1. ve 2. gün        olduğu gibi       temiz, 3NF              yıldız şeması
```

## İçindekiler

1. [Nasıl çalıştırılır](#1-nasıl-çalıştırılır)
2. [Dosyalar](#2-dosyalar)
3. [Kavramsal model ve normal formlar](#3-kavramsal-model-ve-normal-formlar-task-1)
4. [Operasyonel model](#4-operasyonel-model-task-2-ve-3)
5. [Veri ambarı](#5-veri-ambarı-task-4)
6. [ETL ve 2. gün](#6-etl-ve-2-gün-task-5-ve-6)
7. [Sonuçlar](#7-sonuçlar-bölüm-5)
8. [Task 8 cevapları](#8-task-8-cevapları)

---

## 1. Nasıl çalıştırılır

Gereken tek şey **Docker Desktop**. Komutlar proje klasöründe, terminalde çalıştırılır.

```powershell
# 1. PostgreSQL 16'yı başlat ve hazır olmasını bekle
docker compose up -d --wait

# 2. Bütün şemaları ve tabloları kur
docker exec pusula_postgres psql -U pusula -d pusuladb -f /sql/00_setup.sql

# 3. 1. günü yükle (kontroller, ETL ve sonuçlar dahil)
docker exec pusula_postgres psql -U pusula -d pusuladb -v day=day1 -v export_date=2026-10-01 -f /sql/run_day.sql

# 4. Tekrar deneyi: 3. komutu bir daha çalıştır, hiçbir şey değişmez

# 5. 2. günü yükle (aynı dosya, başka parametre)
docker exec pusula_postgres psql -U pusula -d pusuladb -v day=day2 -v export_date=2026-11-01 -f /sql/run_day.sql

# 6. Raporlar, demo örnekleri, Type 1 karşılaştırması
docker exec pusula_postgres psql -U pusula -d pusuladb -f /sql/10_reports.sql
docker exec pusula_postgres psql -U pusula -d pusuladb -f /sql/11_demo.sql
docker exec pusula_postgres psql -U pusula -d pusuladb -f /sql/12_type1_compare.sql
```

Sıfırdan başlamak için `docker compose down -v` (veritabanını siler), sonra 1. komut.

Bağlantı bilgileri: `localhost:5434`, veritabanı `pusuladb`, kullanıcı `pusula`, şifre `pusula123` (sadece yerel deneme için).

## 2. Dosyalar

| Dosya | Ne yapar |
|:---|:---|
| `docker-compose.yaml` | PostgreSQL 16 konteyneri |
| `data/` | Şirketin verdiği CSV dosyaları |
| `sql/00_setup.sql` | 01, 02, 04 ve 07'yi sırayla çalıştırır |
| `sql/run_day.sql` | 03, 05, 06, 08 ve 09'u sırayla çalıştırır |
| `sql/01_schemas.sql` | 3 şema: `staging`, `rental`, `rental_dwh` |
| `sql/02_staging_tables.sql` | Ham veri tabloları, bütün sütunlar `TEXT` |
| `sql/03_load_staging.sql` | CSV dosyalarını `staging`'e yükler |
| `sql/04_rental_tables.sql` | Operasyonel model: 14 tablo ve kurallar |
| `sql/05_load_rental.sql` | Temizler, bozuk satırları ayırır, `rental`'a yükler |
| `sql/06_checks.sql` | 8 kontrol, hepsi 0 olmalı |
| `sql/07_dwh_tables.sql` | Yıldız şeması: 6 dimension, 3 fact |
| `sql/08_etl.sql` | `rental`'dan `rental_dwh`'a artımlı ETL |
| `sql/09_results.sql` | Bölüm 5 ile karşılaştırılan sayılar |
| `sql/10_reports.sql` | 7 rapor |
| `sql/11_demo.sql` | `R-000515` ve taşınan araçlar |
| `sql/12_type1_compare.sql` | Rapor 3: Type 2 ile Type 1 farkı |
| `docs/` | Çizimler ve ekran görüntüleri |

---

## 3. Kavramsal model ve normal formlar (Task 1)

![Kavramsal model](docs/01_kavramsal_model.png)

`rentals_export.csv` dosyasında normal formlara uymayan noktalar:

| # | Sorun | Normal form | Ne ters gidebilir? |
|:--|:---|:---|:---|
| 1 | `extras` hücresinde birden çok değer var: `Winter Tyres; Full Insurance` | **1NF**: bir hücrede tek değer olmalı | "GPS kaç kez satıldı?" sorusu metin aramasına döner. Yazım hatası olan bir ekstra fark edilmez. |
| 2 | Müşterinin adı, e-postası, telefonu ve şehri kiralamaya değil ehliyet numarasına bağlı: `rental_no → driving_licence_no → customer_name` | **3NF**: dolaylı bağımlılık | Güncelleme sorunu: telefon değişince eski satırlar eski kalır. Aynı kişi `Ali Tekin` ve `ALI TEKIN` diye iki kişi gibi görünür. |
| 3 | Şubenin şehri şubeye bağlı: `rental_no → pickup_branch → pickup_branch_city` | **3NF** | Bir satırda yanlış şehir yazılırsa aynı şube iki şehirde görünür. |
| 4 | Marka ve model araca bağlı: `rental_no → plate → model → make` | **3NF** | Hiç kiralanmamış araç bu dosyada yer alamaz (ekleme sorunu). Aynı plaka iki farklı modelle yazılabilir. |

Dosyanın anahtarı tek sütun (`rental_no`) olduğu için 2NF'ye aykırı bir durum yok: anahtarın bir parçasına bağlı olmak mümkün değil.

`daily_rate` ise sorun değil. O fiyat, kategorinin bugünkü fiyatı değil, **rezervasyon anındaki** fiyat. Bu yüzden gerçekten kiralamaya ait.

---

## 4. Operasyonel model (Task 2 ve 3)

![Operasyonel model](docs/02_operasyonel_model.png)

### Tasarım kararları

- **Fiyat geçmişi** `category_price` tablosunda. Her fiyat değişikliği yeni bir satır. Kiralama kendi fiyatını `rental.daily_rate` içinde saklar, böylece sonraki zam eski kiralamayı değiştirmez.
- **Ev şubesi geçmişi** `vehicle_home` tablosunda. Araç taşınınca yeni satır eklenir.
- **Marka ve kategori** `vehicle_model` tablosunda, çünkü araca değil modele bağlılar (Egea her zaman Fiat ve Economy).
- **Kiralama ve ekstra** arasındaki çoktan çoğa ilişki `rental_extra` ara tablosuyla çözüldü.
- **`total_amount` bilerek saklanıyor.** Hesaplanabilir, ama kesilmiş bir fatura sonradan değişmemeli. Doğruluğunu kontrol 02 sınıyor.
- **Bozuk satırlar** silinmiyor. Sebebi ve satırın tamamı `rejected_rental` tablosunda.

### Kuralları veritabanı koruyor

| Kural | Nasıl |
|:---|:---|
| Durum değerleri ve hangi durumda hangi sütunların dolu olduğu | `CHECK` (`rental_status_chk`) |
| Dönüş alıştan sonra, `km_in` en az `km_out` kadar | `CHECK` |
| Temiz telefon, küçük harfli e-posta | `CHECK` |
| Bir araç aynı anda tek kiralamada | `EXCLUDE USING gist` (zaman aralıkları çakışamaz) |
| En fazla bir başarılı ödeme | `status = 'Paid'` için kısmi `UNIQUE` indeks |

### Yükleme

1. CSV dosyaları hiç değişmeden `staging`'e girer.
2. Her satır 3 kurala göre sınanır, uymayanlar sebebiyle ayrılır.
3. Müşteri bilgisi temizlenir. Her ehliyet için `row_number()` ile en yeni `booked_at` satırı alınır.
4. Kayıtlar `ON CONFLICT` ile eklenir ya da güncellenir. Aynı dosya ikinci kez yüklenince bütün satırlar `INSERT 0 0` olur.

Kontrollerin 8'i de iki günde 0 sorunlu satır veriyor.

---

## 5. Veri ambarı (Task 4)

![Yıldız şeması](docs/03_yildiz_semasi.png)

| Fact | Tür | Grain (bir satır ne demek?) |
|:---|:---|:---|
| `fact_rental` | Accumulating snapshot | Bir kiralama. Kiralama ilerledikçe satır güncellenir. |
| `fact_rental_extra` | Transaction | Dönmüş bir kiralamadaki bir ekstra |
| `fact_vehicle_day` | Periodic snapshot | Bir aracın bir günü |

- **SCD Type 2:** `dim_vehicle` ev şubesi için geçmiş tutar (`valid_from`, `valid_to`, `is_current`). Kiralama, aracın **alındığı gün** geçerli olan versiyona bağlanır; araç günü ise **o gün** geçerli olana.
- **Role-playing dimension:** `fact_rental` içinde `dim_date` 5 rolde (rezervasyon, planlanan alış, planlanan dönüş, alış, dönüş), `dim_branch` 2 rolde (alış, dönüş) kullanılır.
- **Degenerate dimension:** `rental_no` fact tablosunun içinde durur, ayrı tablosu yok.
- **NULL araç anahtarı yok:** aracı olmayan kiralama `-1` numaralı `No Vehicle` satırına bağlanır.
- **Conformed dimension:** `dim_date`, `dim_vehicle`, `dim_branch` ve `dim_customer` birden çok fact tarafından ortak kullanılır.

### Hangi sayı toplanabilir?

| Fact | Sayı | Toplanır mı? |
|:---|:---|:---|
| `fact_rental` | `billed_days`, `rental_amount`, `extras_amount`, `total_amount`, `km_driven` | Evet, her yönde |
| `fact_rental` | `daily_rate` | Hayır. Birim fiyat, toplamının anlamı yok. |
| `fact_rental_extra` | `amount` | Evet, her yönde |
| `fact_rental_extra` | `days` | Kısmen. Tek bir ekstra için evet. Ekstralar arasında hayır, aynı kiralama günü her ekstra için tekrar sayılır. |
| `fact_rental_extra` | `price_per_day` | Hayır, birim fiyat |
| `fact_vehicle_day` | Satır sayısı (araç günü, kirada gün) | Evet, her yönde |
| `fact_vehicle_day` | Farklı araç sayısı, doluluk yüzdesi | Hayır. Taşınan araç iki şubede sayılır (64, 60 değil). Yüzde her seviyede yeniden hesaplanır. |

---

## 6. ETL ve 2. gün (Task 5 ve 6)

- `dim_vehicle` hiç boşaltılmaz. Taşınan aracın eski versiyonu kapatılır (`UPDATE`), yenisi eklenir (`INSERT`).
- `fact_rental` satırı sadece gerçekten değiştiyse güncellenir.
- `fact_vehicle_day` içindeki eski günlere dokunulmaz, sadece yeni günler eklenir.

`R-000515` kiralamasının `fact_rental` satırı nasıl değişti?

| | 1. günden sonra | 2. günden sonra |
|:---|:---|:---|
| `status` | Active | Returned |
| `pickup_date_key` | 20260917 | 20260917 |
| `return_date_key` | NULL | 20261001 |
| `billed_days` | NULL | 15 |
| `total_amount` | NULL | 32.250 |

Satır sayısı artmadı, aynı satır güncellendi. Kendi bilgisayarımdaki çıktı:

![R-000515, 2. günden sonra](docs/ekran/03_R-000515.png)

Taşınan 4 aracın eski ve yeni versiyonları `dim_vehicle` tablosunda:

![Taşınan araçlar](docs/ekran/04_tasinan_araclar.png)

---

## 7. Sonuçlar (Bölüm 5)

Hepsi proje metnindeki beklenen sayılarla aynı.

| | 1. gün | 2. gün |
|:---|---:|---:|
| Şubeler / kategoriler | 5 / 5 | 5 / 5 |
| Kategori fiyatları | 6 | 7 |
| Araçlar | 57 | 60 |
| Müşteriler | 362 | 392 |
| Kiralamalar | 878 | 1.150 |
| Reddedilen satırlar | 12 (her sebepten 4) | 18 (her sebepten 6) |
| Kiralama ve ekstra çiftleri | 908 | 1.179 |
| Ödemeler | 716 | 970 |
| Bakımlar | 32 | 43 |
| Araç versiyonları | 57 | 64 |
| Ekstra fact satırları | 682 | 952 |
| Araç günleri | 5.150 | 6.977 |
| Returned / Active / Booked | 676 / 43 / 74 | 915 / 41 / 80 |
| Cancelled / No Show | 65 / 20 | 84 / 30 |
| Gelir (TRY) | 9.281.680 | 12.974.370 |
| Günlük fiyatlardan | 8.479.600 | 11.779.800 |
| Ekstralardan | 802.080 | 1.194.570 |
| Faturalanan gün | 3.870 | 5.350 |
| Kilometre | 752.113 | 1.029.789 |
| Rented / Maintenance / Idle | 4.520 / 64 / 566 | 6.147 / 90 / 740 |

2\. günden sonra kendi bilgisayarımdaki çıktı (`09_results.sql`):

![Tablo sayıları](docs/ekran/01_sonuclar_sayilar.png)

![Durumlar, gelir ve araç günleri](docs/ekran/02_sonuclar_gelir.png)

**Rapor 3, ev şubesine göre doluluk, Ekim 2026**

| Ev şubesi | Araç | Araç günü | Kirada | % |
|:---|---:|---:|---:|---:|
| Ankara Center | 9 | 279 | 237 | 84,9 |
| Antalya Airport | 14 | 393 | 354 | 90,1 |
| Istanbul Airport | 22 | 631 | 557 | 88,3 |
| Istanbul Kadikoy | 11 | 276 | 250 | 90,6 |
| Izmir Airport | 8 | 248 | 229 | 92,3 |

Rapor 7'de (operasyonel model ile veri ambarı karşılaştırması) bütün farklar 0.

---

## 8. Task 8 cevapları

**1. Rapor 3, Type 1 araç dimension'ı ile nasıl olurdu?**

Type 1 sadece son şubeyi bilir. Ekimde taşınan 4 aracın bütün günleri yeni şubeye yazılırdı.

| Ev şubesi | Araç günü, Type 2 (doğru) | Araç günü, Type 1 (yanlış) | Kirada, Type 2 | Kirada, Type 1 |
|:---|---:|---:|---:|---:|
| Antalya Airport | 393 | 403 | 354 | 364 |
| Istanbul Airport | 631 | 598 | 557 | 526 |
| Istanbul Kadikoy | 276 | 299 | 250 | 271 |

![Type 2 ve Type 1 karşılaştırması](docs/ekran/05_type1_karsilastirma.png)

Ankara ve İzmir değişmez, çünkü oradan ya da oraya araç taşınmadı. Toplam da aynı kalır, sadece şubelere dağılım bozulur. Bu yüzden hata kolay fark edilmez.

**2. Kiralama fact'i neden accumulating snapshot, transaction değil? Bedeli ne?**

Kiralamanın belli aşamaları var: rezervasyon, alış, dönüş. Hepsi tek satırda olunca süreler ve geç dönüşler join olmadan bulunur, her kiralama bir kez sayılır. Bedeli: satır güncellenir, yani eski hali kaybolur. "1 Ekim'de kaç kiralama Active idi?" sorusunu bu tablodan cevaplayamam. ETL de sadece ekleme değil, güncelleme yapmak zorunda.

**3. Araç günleri neden sadece kiralama fact'inden hesaplanamaz?**

Kiralama fact'inde sadece olan şeyler var. Boş duran bir aracın o günü için orada satır yok. Bakım günleri ve aracın filoya giriş tarihi de orada yok. Doluluk yüzdesinin paydası için bu günler gerekir.

**4. Ekstraların tutarı iki fact'te var. Hangisi ne zaman? İkisini join edersem ne olur?**

Toplam gelir ya da kiralama başına tutar için `fact_rental.extras_amount`. Hangi ekstranın ne kazandırdığı için `fact_rental_extra.amount`. İkisi doğrudan join edilirse 3 ekstrası olan kiralama 3 satıra çıkar ve `total_amount` 3 kez toplanır. Ekstrası olmayan kiralamalar da kaybolur. Doğrusu, önce her fact'i ayrı ayrı toplamak, sonra sonuçları birleştirmek (drill-across).

**5. Biri 2. günden sonra 1. günü tekrar yüklerse ne olur?**

Hiçbir şey değişmez, bunu denedim. Üç koruma var:

- Her kiralama hangi dosyadan geldiğini `export_at` sütununda tutar. Eski dosya yeni durumu ezemez, yani `R-000515` tekrar `Active` olmaz.
- Müşteri sadece daha yeni bir rezervasyon gelirse güncellenir (`info_from`).
- Fiyat, ev şubesi, ödeme, bakım ve araç günlerinde var olan satıra dokunulmaz.

Sadece `staging` 1. günün dosyalarına döner, o zaten her yüklemede yenilenir.
