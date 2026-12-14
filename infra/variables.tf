variable "aws_region" {
  description = "Regiao AWS onde os recursos serao provisionados."
  type        = string
  default     = "us-east-1"
}

variable "project_name" {
  description = "Nome base do projeto para nomeacao de recursos e tags."
  type        = string
  default     = "lacrei-saude-api"
}

variable "instance_type" {
  description = "Tipo da instancia EC2 (Free Tier por padrao)."
  type        = string
  default     = "t3.micro"
}

variable "alert_email" {
  description = "E-mail para recebimento de alertas do CloudWatch via SNS."
  type        = string
  default     = "devops-alertas@exemplo.org"
}
