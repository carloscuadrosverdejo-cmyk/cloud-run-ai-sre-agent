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
  # checkov:skip=CKV_GCP_125:el check solo valida condiciones basadas en
  #   assertion.sub con formato por defecto (repo:org/repo:...), y su regex no
  #   parsea el sub PERSONALIZADO de esta cuenta (repo:owner@id/repo@id:...).
  #   Anclamos por claims individuales -> repository + repository_owner_id
  #   (inmutable) + ref==refs/heads/main: el enfoque que recomienda la doc de
  #   GCP para WIF con GitHub, igual de estricto o mas. Falso positivo.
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

  # Seguridad (CKV_GCP_125): restringimos a la rama main de ESTE repo + owner_id
  # INMUTABLE (evita reuso de nombre). NO usamos `sub`: este repo emite un subject
  # claim PERSONALIZADO (repo:OWNER@id/REPO@id:ref:...), distinto del formato por
  # defecto y fragil. Anclar por claims individuales (repository + owner_id + ref)
  # es mas robusto y no depende de la plantilla del sub.
  # Comillas simples a propósito (CEL las acepta): evitan el escape \" que el
  # parser de Checkov no sabe leer, y quedan comillas reales en el valor.
  attribute_condition = "assertion.repository == '${var.github_owner}/${var.github_repo}' && assertion.repository_owner_id == '${var.github_owner_id}' && assertion.ref == 'refs/heads/main'"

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
