output "cloudwatch_log_group_name" {
  description = "Nome do CloudWatch Log Group da aplicacao Django."
  value       = aws_cloudwatch_log_group.api_logs.name
}

output "sns_alerts_topic_arn" {
  description = "ARN do topico SNS para alertas."
  value       = aws_sns_topic.alerts.arn
}

output "security_group_id" {
  description = "ID do Security Group da API."
  value       = aws_security_group.api_sg.id
}
