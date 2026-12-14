data "aws_ami" "ubuntu_24_04" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# -----------------------------------------------------------------------------
# Rede e Seguranca
# -----------------------------------------------------------------------------
resource "aws_security_group" "api_sg" {
  name        = "${var.project_name}-sg"
  description = "Security Group restritivo para a API Django da Lacrei Saude (sem SSH aberto)."

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "API Django (porta 8000)"
    from_port   = 8000
    to_port     = 8000
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Saida HTTPS para AWS APIs (Secrets Manager, CloudWatch Logs, ECR/Docker)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "${var.project_name}-sg"
    Project = var.project_name
  }
}

# -----------------------------------------------------------------------------
# Segredos (AWS Secrets Manager)
# -----------------------------------------------------------------------------
resource "aws_secretsmanager_secret" "django_secret_key" {
  name                    = "${var.project_name}/django-secret-key"
  description             = "Armazena a DJANGO_SECRET_KEY sem hardcode no codigo ou Terraform."
  recovery_window_in_days = 7

  tags = {
    Name    = "${var.project_name}-django-secret-key"
    Project = var.project_name
  }
}

# -----------------------------------------------------------------------------
# Monitoramento Basico (CloudWatch Logs + Metric Filter)
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "api_logs" {
  name              = "/lacrei-saude/api-django"
  retention_in_days = 7

  tags = {
    Name    = "${var.project_name}-logs"
    Project = var.project_name
  }
}

resource "aws_cloudwatch_log_metric_filter" "api_errors" {
  name           = "${var.project_name}-error-500-filter"
  pattern        = "?\"ERROR\" ?\"500\""
  log_group_name = aws_cloudwatch_log_group.api_logs.name

  metric_transformation {
    name      = "ApiError500Count"
    namespace = "LacreiSaude/API"
    value     = "1"
  }
}

# -----------------------------------------------------------------------------
# Menor Privilegio (IAM Role + Instance Profile)
# -----------------------------------------------------------------------------
resource "aws_iam_role" "ec2_role" {
  name = "${var.project_name}-ec2-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Name    = "${var.project_name}-ec2-role"
    Project = var.project_name
  }
}

resource "aws_iam_role_policy" "ec2_least_privilege" {
  name = "${var.project_name}-least-privilege-policy"
  role = aws_iam_role.ec2_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowCloudWatchLogsWrite"
        Effect = "Allow"
        Action = [
          "logs:CreateLogStream",
          "logs:PutLogEvents",
          "logs:DescribeLogStreams"
        ]
        Resource = "${aws_cloudwatch_log_group.api_logs.arn}:*"
      },
      {
        Sid    = "AllowReadDjangoSecretKey"
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue"
        ]
        Resource = aws_secretsmanager_secret.django_secret_key.arn
      }
    ]
  })
}

resource "aws_iam_instance_profile" "ec2_profile" {
  name = "${var.project_name}-instance-profile"
  role = aws_iam_role.ec2_role.name
}

# -----------------------------------------------------------------------------
# Computacao (EC2 t3.micro + Docker com awslogs)
# -----------------------------------------------------------------------------
resource "aws_instance" "api_server" {
  ami                    = data.aws_ami.ubuntu_24_04.id
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.api_sg.id]
  iam_instance_profile   = aws_iam_instance_profile.ec2_profile.name

  metadata_options {
    http_tokens = "required" # IMDSv2 obrigatorio
  }

  user_data = <<-EOF
              #!/bin/bash
              set -euo pipefail
              apt-get update -y
              apt-get install -y docker.io awscli jq
              systemctl enable --now docker

              SECRET_KEY=$(aws secretsmanager get-secret-value \
                --region ${var.aws_region} \
                --secret-id ${aws_secretsmanager_secret.django_secret_key.arn} \
                --query SecretString --output text)

              docker run -d \
                --name ${var.project_name} \
                --restart unless-stopped \
                -p 8000:8000 \
                -e DJANGO_SECRET_KEY="$SECRET_KEY" \
                -e DJANGO_DEBUG=False \
                --log-driver=awslogs \
                --log-opt awslogs-region=${var.aws_region} \
                --log-opt awslogs-group=${aws_cloudwatch_log_group.api_logs.name} \
                --log-opt awslogs-stream=api-django \
                ${var.project_name}:latest
              EOF

  tags = {
    Name    = "${var.project_name}-ec2"
    Project = var.project_name
  }
}

# -----------------------------------------------------------------------------
# Alertas (SNS + Integracao Slack/E-mail + CloudWatch Alarms)
# -----------------------------------------------------------------------------
resource "aws_sns_topic" "alerts" {
  name = "lacrei-saude-alerts"

  tags = {
    Name    = "lacrei-saude-alerts"
    Project = var.project_name
  }
}

# Para integracao com Slack, associe este topico SNS ao AWS Chatbot
# ou configure uma subscription HTTPS apontando para o Webhook/Lambda do Slack.
resource "aws_sns_topic_subscription" "email_alerts" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_metric_alarm" "api_error_alarm" {
  alarm_name          = "${var.project_name}-high-error-rate"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = aws_cloudwatch_log_metric_filter.api_errors.metric_transformation[0].name
  namespace           = aws_cloudwatch_log_metric_filter.api_errors.metric_transformation[0].namespace
  period              = 300
  statistic           = "Sum"
  threshold           = 3
  alarm_description   = "Dispara quando ocorrerem 3 ou mais erros ERROR/500 em 5 minutos."
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_metric_alarm" "ec2_cpu_alarm" {
  alarm_name          = "${var.project_name}-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  threshold           = 80
  alarm_description   = "Dispara quando a CPU da EC2 ultrapassar 80% por 5 minutos."
  alarm_actions       = [aws_sns_topic.alerts.arn]

  dimensions = {
    InstanceId = aws_instance.api_server.id
  }
}
