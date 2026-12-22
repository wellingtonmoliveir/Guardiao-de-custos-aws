variable "aws_region" {
  description = "Região da AWS. Use us-east-1: Budgets e Cost Explorer operam a partir dela."
  type        = string
  default     = "us-east-1"
}

variable "alert_email" {
  description = "E-mail que recebe os alertas do Guardião de Custos."
  type        = string
}

variable "monthly_limit_usd" {
  description = "Limite mensal de custo em dólares. Alertas em 50%, 80% e 100%."
  type        = number
  default     = 20
}
