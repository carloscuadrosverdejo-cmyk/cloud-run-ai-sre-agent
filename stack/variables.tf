variable "project_id" {
  type        = string
  description = "ID del proyecto GCP."
}

variable "region" {
  type        = string
  description = "Región por defecto."
  default     = "us-central1"
}

variable "target_image_tag" {
  type        = string
  description = "Tag de la imagen del target a desplegar (ej. v1, v2)."
  default     = "v1"
}

variable "agent_image_tag" {
  type        = string
  description = "Tag de la imagen del agente a desplegar."
  default     = "v1"
}

variable "gemini_model" {
  type        = string
  description = "Modelo Gemini (Vertex, ubicación global) para el diagnóstico del agente."
  default     = "gemini-3.7-flash"
}

variable "alert_email" {
  type        = string
  description = "Email del humano al que avisar cuando un incidente cae en la DLQ (O4). Vacío = sin canal de email (la alerta igual abre incidentes en la consola de Monitoring)."
  default     = ""
}
