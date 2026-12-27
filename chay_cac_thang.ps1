# Nạp liên tiếp N tệp tháng: mỗi tháng chạy source_to_stage (tự lấy tháng kế tiếp theo LSET) rồi stage_to_dds.
# Dùng:   .\chay_cac_thang.ps1            -> nạp tất cả các tháng còn lại
#         .\chay_cac_thang.ps1 -SoThang 3 -> nạp 3 tháng tiếp theo
# Mỗi tháng mất khoảng 6 – 7 phút (máy dùng SQL Server Express). Dừng ngay khi một pipeline lỗi.
param([int]$SoThang = 24)

$ErrorActionPreference = 'Stop'
for ($i = 1; $i -le $SoThang; $i++) {
    $lset = sqlcmd -S localhost -E -d Taxi_DDS -h -1 -W -Q "SET NOCOUNT ON; SELECT ISNULL(CONVERT(char(7), LSET, 126), '2023-01') FROM meta.data_flow WHERE data_flow_id = 12"
    $thang = ($lset | Select-Object -First 1).Trim()
    if ($thang -gt '2024-12') { Write-Host 'Đã nạp đủ 24 tháng.'; break }
    Write-Host "===== [$i/$SoThang] Nạp tháng $thang  ($(Get-Date -Format HH:mm:ss)) ====="
    docker exec mage_taxi bash -c "cd /home/src && mage run mage_taxi source_to_stage"
    if ($LASTEXITCODE -ne 0) { throw "source_to_stage lỗi ở tháng $thang" }
    docker exec mage_taxi bash -c "cd /home/src && mage run mage_taxi stage_to_dds"
    if ($LASTEXITCODE -ne 0) { throw "stage_to_dds lỗi ở tháng $thang" }
}
sqlcmd -S localhost -E -d Taxi_DDS -W -Q "SET NOCOUNT ON; SELECT TOP 3 run_id, source_file, rows_loaded, message FROM meta.etl_run_log WHERE package_id = 2 ORDER BY run_id DESC"
