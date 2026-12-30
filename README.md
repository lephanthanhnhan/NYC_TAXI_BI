# NYC Yellow Taxi BI – Nhóm 03 (CSC12107)

Kho dữ liệu cho NYC Yellow Taxi Trip Records 2023–2024 (24 tệp PARQUET, 79.479.946 dòng).

**Trạng thái:** đã nạp đủ 24 tháng (2023-01 → 2024-12). Cả 24 tháng đạt 22/22 phép đối soát và 27/27 dbt test.

- Báo cáo tổng hợp: `Report_03.pdf`
  - chương 1 – 4: khảo sát dữ liệu
  - chương 5 – 9: phân tích yêu cầu, KPI, thiết kế DDS, đối soát
  - chương 10: kiến trúc tổng thể, ETL và metadata
  - chương 11: Power BI

## Kiến trúc tổng thể

![Kiến trúc tổng thể](tai_lieu/Kien_truc_tong_the.png)

Kiến trúc Single DDS, nạp gia tăng theo từng tệp tháng:

```
data/raw/ ──Mage.ai──▶ Taxi_Stage ──dbt──▶ Taxi_DDS (Galaxy: FACT_TRIP + FACT_ZONE_HOURLY + 8 chiều) ──view bi──▶ Power BI
  package 1: source_to_stage     package 2: stage_to_dds
                      └────── metadata ETL, chất lượng dữ liệu, kiểm toán: Taxi_DDS.meta ──────┘
```

| Lớp | Nơi lưu | Vai trò |
|---|---|---|
| Nguồn | `data/raw/` | 24 tệp PARQUET, tệp CSV danh mục khu vực, tệp Shapefile ranh giới khu vực |
| Stage | `Taxi_Stage` | `stg_trip` chỉ giữ một tệp tháng; `stg_zone`, `stg_zone_boundary` nạp lại toàn bộ mỗi lần chạy |
| DDS | `Taxi_DDS.dbo` | Lược đồ chòm sao: 2 bảng Fact, 8 bảng chiều |
| Phân tích | `Taxi_DDS.bi` | View tổng hợp sẵn cho Power BI |
| Trình bày | `powerbi/` | Mô hình ngữ nghĩa (94 measure) và 8 trang báo cáo |
| Hỗ trợ | `Taxi_DDS.meta` | LSET/CET, 14 quy tắc chất lượng dữ liệu, nhật ký chạy, đối soát |

## Cấu trúc thư mục

| Đường dẫn | Nội dung |
|---|---|
| `sql/00_create_databases.sql` | Tạo `Taxi_Stage`, `Taxi_DDS` (recovery SIMPLE), quyền cho `etl_user` |
| `sql/01_create_stage_tables.sql` | `stg_trip` (19 cột nguồn và 4 cột kiểm toán), `stg_zone`, `stg_zone_boundary` |
| `sql/03_create_metadata_tables.sql` | Schema `meta`: `package`, `data_flow` (LSET/CET), `status`, `dq_rule` (R01 – R14), `etl_run_log`, `event_type`, `event_log` |
| `sql/04_kiem_tra_dds.sql` | Kiểm tra sau khi nạp: các tệp đã nạp, metadata, bảng chiều, KPI mẫu (B01, B02, B07, A01, A05b) |
| `sql/05_create_bi_views.sql` | Schema `bi`: view tổng hợp cho Power BI, chỉ gồm các tháng đã nạp tệp |
| `sql/09_xoa_kho_nap_lai.sql` | Xóa kho và nhật ký để nạp lại từ đầu (giữ danh mục metadata) |
| `mage_taxi/` | Project Mage.ai: pipeline `source_to_stage`, `stage_to_dds` |
| `dbt_taxi/` | Project dbt: data firewall, 8 bảng chiều, 2 bảng Fact, snapshot SCD2, test |
| `powerbi/` | Báo cáo Power BI `Taxi_Nhom03.pbix` (8 trang, đã kèm dữ liệu 24 tháng); `build_zone_map.py` tạo tệp bản đồ `taxi_zones_topo.json` |
| `Report_03.pdf` | Báo cáo tổng hợp toàn đồ án |
| `tai_lieu/` | Hình kiến trúc tổng thể |
| `data/raw/` | Thư mục trống: đặt các tệp dữ liệu tải về vào đây (xem `data/raw/DAT_DU_LIEU_O_DAY.txt`) |
| `Giai_doan_1/profile_yellow_taxi.py` | Script khảo sát dữ liệu Giai đoạn 1 → `ket_qua.json` |
| `Giai_doan_2/thong_ke_thiet_ke_dds.py` | Số liệu dùng trong thiết kế DDS → `ket_qua_gd2.json` |
| `Giai_doan_2/ket_qua_theo_tep.py` | Tính số liệu mong đợi của từng tệp bằng DuckDB (độc lập với SQL Server) → `ket_qua_theo_tep.json`, dùng để đối soát |
| `chay_cac_thang.ps1` | Nạp liên tiếp nhiều tháng |

## Cài đặt (một lần)

Cần cài sẵn SQL Server (bật TCP 1433, đăng nhập Mixed mode), Docker Desktop và ODBC Driver 17. Đặt 24 tệp `yellow_tripdata_YYYY-MM.parquet`, `taxi_zone_lookup.csv` và `taxi_zones.zip` vào thư mục `data/raw/`.
Dữ liệu công khai của NYC TLC (https://www.nyc.gov/site/tlc/about/tlc-trip-record-data.page), tải trực tiếp:

- `https://d37ci6vzurychx.cloudfront.net/trip-data/yellow_tripdata_2023-01.parquet` (đổi năm – tháng cho các tệp khác)
- `https://d37ci6vzurychx.cloudfront.net/misc/taxi_zone_lookup.csv`
- `https://d37ci6vzurychx.cloudfront.net/misc/taxi_zones.zip`

Muốn chạy thử nhanh thì chỉ cần tải hai tệp 2023-01, 2023-02 và hai tệp zone.

1. Chép `.env.example` thành `.env`, rồi điền `SQL_PASSWORD` của login `etl_user`. Nếu máy đã chạy mini project thì dùng lại login này.
2. Trong SSMS, chạy lần lượt các file sau:
   - `sql/00_create_databases.sql`
   - `sql/01_create_stage_tables.sql`
   - `sql/03_create_metadata_tables.sql`
3. Tạo container Mage.ai. Mở PowerShell tại thư mục project và chạy lệnh dưới đây. Container dùng cổng **6790** để không trùng với mini project.

```powershell
docker run -d --name mage_taxi -p 6790:6789 -v "${PWD}:/home/src" --env-file .env `
  mageai/mageai:latest /app/run_app.sh mage start mage_taxi
docker exec mage_taxi pip install -r /home/src/mage_taxi/requirements.txt
```

Từ lần sau chỉ cần chạy `docker start mage_taxi`. Giao diện web ở http://localhost:6790.

## Chạy

Mỗi lần nạp **một tệp tháng**. Pipeline `source_to_stage` tự chọn tháng kế tiếp dựa vào LSET của data flow `fact_trip`.

```powershell
docker exec mage_taxi bash -c "cd /home/src && mage run mage_taxi source_to_stage"   # khoảng 2 phút
docker exec mage_taxi bash -c "cd /home/src && mage run mage_taxi stage_to_dds"      # khoảng 18 phút (tháng đầu tiên khoảng 4 phút)

.\chay_cac_thang.ps1 -SoThang 3     # nạp 3 tháng tiếp theo
.\chay_cac_thang.ps1                # nạp tất cả các tháng còn lại (khoảng 8 giờ cho cả 24 tháng)
```

Muốn nạp lại một tháng cụ thể thì vào giao diện web, chọn source_to_stage, bấm Run@once và đặt biến `month`, ví dụ `2023-05`. Chạy lại `stage_to_dds` cho tháng đã có trong kho sẽ thêm **0 dòng**: dữ liệu cũ trong FACT_TRIP giữ nguyên.

Hiện kho đã đủ 24 tháng (LSET của `fact_trip` = 2025-01-01):

- Chạy `source_to_stage` mà không truyền `month` sẽ báo lỗi "ngoài phạm vi", vì không còn tháng kế tiếp. Muốn chạy thử thì truyền `month`.
- Nạp lại một tháng cũ làm LSET lùi về tháng ngay sau tháng đó. Để đưa LSET về 2025-01-01, chạy lại hai pipeline với `month` = `2024-12`.

Sau mỗi lần chạy, mở `sql/04_kiem_tra_dds.sql` trong SSMS và bấm F5 để kiểm tra.

### Pipeline `source_to_stage` (package 1)

| Block | Việc làm |
|---|---|
| `load_trip_month` | Chọn tháng = LSET (hoặc biến `month`), đọc PARQUET, áp dụng R03 (`Airport_fee` → `airport_fee`, các cột mã về số nguyên), gắn `source_file` và `source_row_no` |
| `export_to_stage` | DF01: TRUNCATE rồi nạp `stg_trip`. DF02: nạp lại Lookup (CSV, giữ chuỗi "N/A") và Boundary (đọc DBF trong `taxi_zones.zip`) |

### Pipeline `stage_to_dds` (package 2)

| Block | Việc làm | Metadata |
|---|---|---|
| `start_dds_run` | Mở lần chạy cho tệp đang nằm trong Stage | `etl_run_log`, RUN_START |
| `run_dbt_build` | `dbt build`: data firewall → bảng chiều → FACT_TRIP → FACT_ZONE_HOURLY → test | FLOW_START / FLOW_END (DF03 – DF13), DQ_TEST; LSET của `fact_trip` tăng thêm một tháng |
| `log_data_quality` | Đếm số dòng theo từng quy tắc R01 – R14 | DQ_REJECT, DQ_FIX |
| `reconcile_dds` | DF14: 22 phép đối soát với số DuckDB của tệp và các phép kiểm tra tích lũy | RECONCILE |
| `end_dds_run` | Đóng lần chạy | `etl_run_log`, RUN_END |

### Project dbt (`dbt_taxi/`)

| Thư mục | Nội dung | CSDL |
|---|---|---|
| `models/clean/` | `trip_flagged` (R01, R02), `trip_clean` (khóa, cờ K09 – K12, s, v, amount_gap), `stg_reject`, `stg_fix_log`, `location_current` (R12) | Taxi_Stage |
| `snapshots/` | `snap_location`: SCD2 cho borough và service_zone | Taxi_DDS.snap |
| `models/dds/` | `DIM_DATE`, `DIM_HOUR`, `DIM_LOCATION`, `DIM_VENDOR`, `DIM_RATE_CODE`, `DIM_PAYMENT_TYPE`, `DIM_PASSENGER`, `DIM_DISTANCE_BAND`, `FACT_TRIP` (columnstore), `FACT_ZONE_HOURLY` | Taxi_DDS.dbo |
| `seeds/` | Ngày lễ liên bang Mỹ, danh mục vendor, rate code, payment type (theo Data Dictionary) | Taxi_DDS.seed |
| `macros/` | Khóa đại diện ổn định, khóa chính / UNIQUE / 14 khóa ngoại của lược đồ | |

Nguyên tắc chính:

- Bảng chiều nạp bằng **MERGE**, không xóa dòng. Nhờ vậy khóa đại diện giữ nguyên và khóa ngoại tồn tại liên tục. Mỗi bảng chiều có thành viên Unknown với khóa −1.
- FACT_TRIP **chỉ thêm** những tệp tháng chưa có. Cặp (`source_file`, `source_row_no`) có ràng buộc UNIQUE để chặn nạp trùng.
- Bản ghi trùng được **giữ lại** (R02), vì K01 tính theo từng bản ghi. Chỉ loại bản ghi nằm ngoài cả phạm vi đón lẫn phạm vi trả (R01).
- FACT_ZONE_HOURLY tính lại các ngày có trong lô từ FACT_TRIP. Lý do: một ngày có thể có chuyến nằm ở tệp tháng khác.

## Power BI (`powerbi/`)

1. Trong SSMS, chạy `sql/05_create_bi_views.sql` **một lần**. File tạo schema `bi` trong Taxi_DDS. Các view luôn đọc dữ liệu hiện có, nên khi nạp thêm tháng thì không cần chạy lại.
2. Mở `powerbi/Taxi_Nhom03.pbix` bằng Power BI Desktop. Tệp đã lưu sẵn dữ liệu 24 tháng nên mở lên là thấy số liệu ngay, không cần kết nối kho. Khi muốn đọc lại từ kho thì bấm **Refresh** (nếu được hỏi đăng nhập SQL Server, chọn **Windows**); với 24 tháng, một lần Refresh mất khoảng 30 phút trên SQL Server Express (mô hình đặt `CommandTimeout` = 2 giờ nên không bị ngắt giữa chừng).
   Nếu SQL Server không phải instance mặc định, sửa tham số `SqlServer` trong Transform data.
3. Sau mỗi lần nạp thêm tháng, chỉ cần bấm **Refresh**. Tháng mới tự xuất hiện. MoM, YoY và các phép so sánh hai kỳ tự tính theo `month_index`.

Thiết kế:

- **Chỉ hiển thị tháng đã nạp tệp.** Một tệp tháng có thể chứa vài chuyến đón ở tháng khác. Ví dụ, tệp 2023-02 có 42 chuyến đón ngày 01/03/2023.
  Lớp `bi` chỉ giữ những tháng có tệp trong `FACT_TRIP` (`bi.loaded_month`), nên tháng 3 chưa nạp không hiện thành một tháng "42 chuyến".
  Khi tệp tháng 3 được nạp, 42 chuyến này được tính vào tháng 3.
- **Power BI không đọc 80 triệu dòng FACT_TRIP.** Model nạp ba bảng tổng hợp chỉ chứa tổng và số đếm:
  - `bi.fact_trip_month`: tháng đón × zone đón × vendor × rate code × thanh toán × số khách × quãng đường
  - `bi.fact_route_month`: tháng × zone đón × zone trả
  - `bi.fact_zone_hourly`: ngày × giờ × zone

  Mọi bình quân và tỷ lệ (K08 – K12, K21) đều được tính lại ở mức đang xem.
- **Mỗi trang chỉ dùng một nguồn số liệu**, để mọi bộ lọc trên trang đều tác động đúng.
  Trang 2 dùng `fact_zone_hourly`: lượt đón theo nơi và giờ đón, lượt trả theo nơi và giờ trả. Các trang 1, 3, 4, 5 dùng bảng theo tháng.
  Ngoại lệ: biểu đồ theo ngày ở trang 1 lấy từ `fact_zone_hourly`; trang 6 dùng cả ba bảng, lọc chung theo khu vực đón và tháng.
  Trang 7 và 8 cũng dùng `fact_zone_hourly`; trang 8 tính doanh thu theo giờ đón và nơi đón.
- **Bản đồ (A05a)** dùng Shape map với tệp `powerbi/taxi_zones_topo.json` (263 khu vực), do `powerbi/build_zone_map.py` tạo từ `data/raw/taxi_zones.zip`. Tệp đã nhúng sẵn trong báo cáo. Mã 264, 265 không có ranh giới nên được đếm riêng ở thẻ K17.
- Tám trang đáp ứng đủ 13 yêu cầu (B01 – B08, A01 – A04, A05a, A05b). Giới hạn: doanh thu theo giờ không tách được theo vendor, vì `fact_zone_hourly` không có chiều vendor.

| Trang | Yêu cầu | Nội dung |
|---|---|---|
| Tổng quan | B01, B02, B08, A04 | Thẻ K07, K01, K02, K04, K08, K22. Chuyến và khách theo ngày. Bảng MoM/YoY có trạng thái kỳ gốc. Doanh thu theo borough › zone và theo vendor |
| Khu vực & giờ | B04, B06, A05b | Lượt đón và trả bình quân/ngày theo giờ và theo thứ. K08 và K11 theo giờ đón. Bảng borough × tháng. Bảng hiệu quả Borough › Zone |
| Thanh toán & rate code | B03, B05, A01 | Số chuyến theo thanh toán × borough × tháng. Rate code × nhóm khách, lọc theo quãng đường. K12 và K11 theo rate code, kèm cỡ mẫu K13 |
| Top N tuyến | B07, K14 | Chọn N. Xếp hạng có đồng hạng, giữ cặp cùng zone, mã 264/265 |
| Biến động hai kỳ | A02, A03 | Chọn kỳ gốc và kỳ phân tích. K19, K20. Phân rã do số chuyến / do bình quân. Thành phần tiền K15, K16. Phân rã cơ cấu / trong nhóm theo 4 chiều |
| Chi tiết khu vực | Bổ trợ B02, B04, B06, B07 | Trang drill-through của một zone đón: thẻ K01, K07 – K10, K12, K22; doanh thu theo tháng, thanh toán, khu vực trả, lượt đón và trả theo giờ, nhóm quãng đường. Mở bằng chuột phải vào zone › Drill through, hoặc nút Xem chi tiết khu vực |
| Bản đồ lượt đón, lượt trả | A05a | Hai bản đồ theo ranh giới taxi zone: lượt đón theo nơi đón, lượt trả theo nơi trả. Thẻ K05, K06, K17, K18. Lọc theo tháng, borough, loại ngày, thứ |
| Doanh thu theo giờ | B02 | Tổng doanh thu theo 24 khung giờ (Hour of Day) và bảng doanh thu theo ngày × giờ (Date and Hour) |

Kết quả đối soát 24 tháng, so với số DuckDB tính trực tiếp trên tệp PARQUET:

| Chỉ số | Giá trị (khớp DuckDB) |
|---|---|
| Số dòng đọc / bị loại (R01) | 79.479.946 / 131 |
| Số dòng FACT_TRIP | 79.479.815 |
| K01 – số chuyến | 79.479.802 |
| K06 – lượt trả hợp lệ | 79.475.154 |
| K07 – tổng doanh thu | 2.236.246.228,48 USD |
| Tổng lượt đón / lượt trả của FACT_ZONE_HOURLY | bằng K01 / K06 |

K01, K06 và K07 trên Power BI (sau khi Refresh 24 tháng) cũng bằng các số trên.
