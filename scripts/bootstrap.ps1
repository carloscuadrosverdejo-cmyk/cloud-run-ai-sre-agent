<#
  bootstrap.ps1 — Prepara lo mínimo para que Terraform pueda arrancar:
    1) habilita las APIs base
    2) crea el bucket de state de Terraform (con versioning)

  Idempotente: se puede ejecutar varias veces sin romper nada.
  Uso:  .\scripts\bootstrap.ps1
#>

$ErrorActionPreference = 'Stop'

$ProjectId  = 'rutaclara-514519'
$Region     = 'us-central1'
$StateBucket = "$ProjectId-tfstate"

Write-Host "==> Proyecto: $ProjectId  |  Región: $Region" -ForegroundColor Cyan

# --- 1) APIs base necesarias para el propio bootstrap ---
$baseApis = @(
  'cloudresourcemanager.googleapis.com',
  'serviceusage.googleapis.com',
  'storage.googleapis.com',
  'iam.googleapis.com'
)
Write-Host "==> Habilitando APIs base..." -ForegroundColor Cyan
gcloud services enable $baseApis --project $ProjectId

# --- 2) Bucket de state de Terraform ---
gcloud storage buckets describe "gs://$StateBucket" --project $ProjectId *> $null
$exists = ($LASTEXITCODE -eq 0)

if ($exists) {
  Write-Host "==> Bucket gs://$StateBucket ya existe." -ForegroundColor Yellow
} else {
  Write-Host "==> Creando bucket gs://$StateBucket ..." -ForegroundColor Cyan
  gcloud storage buckets create "gs://$StateBucket" `
    --project $ProjectId `
    --location $Region `
    --uniform-bucket-level-access `
    --public-access-prevention
}

Write-Host "==> Activando versioning del bucket de state..." -ForegroundColor Cyan
gcloud storage buckets update "gs://$StateBucket" --versioning

Write-Host "==> Bootstrap completado. Ahora: cd infra; terraform init" -ForegroundColor Green
