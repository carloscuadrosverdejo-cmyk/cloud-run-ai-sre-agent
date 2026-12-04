# ─────────────────────────────────────────────────────────────────────────
# Workload Identity Federation para GitHub Actions (sin claves de SA).
# GitHub emite un token OIDC por run -> GCP lo valida -> el CI impersona
# la service account 'ci_deployer' y recibe un token de corta vida.
# ─────────────────────────────────────────────────────────────────────────

# 3) Service account que el CI impersona para desplegar.
resource "google_service_account" "ci_deployer" {
  account_id   = "aisre-ci-deployer"
  display_name = "AI-SRE CI deployer (GitHub Actions via WIF)"
  description  = "Identidad que GitHub Actions impersona. Permisos mínimos, se amplían por fase."
}

# 1) Pool de identidades externas (contenedor).
resource "google_iam_workload_identity_pool" "github" {
  # Prefijo 'aisre-' para namespacing en proyecto compartido.
  # (Ya existía un 'github-pool' soft-deleted de un intento previo -> 409.)
  workload_identity_pool_id = "aisre-github-pool"
  display_name              = "AI-SRE GitHub Actions"
  description               = "Federación de identidad para GitHub Actions (pilar AI-SRE)"
}

# 2) Provider OIDC: GCP confía en el emisor de GitHub Actions.
resource "google_iam_workload_identity_pool_provider" "github" {
  workload_identity_pool_id          = google_iam_workload_identity_pool.github.workload_identity_pool_id
  workload_identity_pool_provider_id = "github-provider"
  display_name                       = "GitHub OIDC"

  # Qué claims del token OIDC mapeamos a atributos de GCP.
  attribute_mapping = {
    "google.subject"                = "assertion.sub"
    "attribute.repository"          = "assertion.repository"
    "attribute.repository_owner_id" = "assertion.repository_owner_id"
    "attribute.ref"                 = "assertion.ref"
  }

  # Seguridad (CKV_GCP_125): anclamos el claim `sub` del token a la rama main
  # de ESTE repo, y además al owner_id INMUTABLE (evita reuso de nombre).
  # El `sub` de GitHub Actions tiene forma: repo:OWNER/REPO:ref:refs/heads/<rama>.
  # Comillas simples a propósito (CEL las acepta): evitan el escape \" que el
  # parser de Checkov no sabe leer, y quedan comillas reales en el valor.
  attribute_condition = "assertion.sub == 'repo:${var.github_owner}/${var.github_repo}:ref:refs/heads/main' && assertion.repository_owner_id == '${var.github_owner_id}'"

  oidc {
    issuer_uri = "https://token.actions.githubusercontent.com"
  }
}

# 4) Permite que el repo (vía el pool) impersone la SA del CI.
resource "google_service_account_iam_member" "ci_wif_binding" {
  service_account_id = google_service_account.ci_deployer.name
  role               = "roles/iam.workloadIdentityUser"
  member             = "principalSet://iam.googleapis.com/${google_iam_workload_identity_pool.github.name}/attribute.repository/${var.github_owner}/${var.github_repo}"
}
