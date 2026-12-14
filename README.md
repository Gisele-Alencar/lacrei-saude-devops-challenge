# Lacrei Saúde — Desafio Técnico DevOps

> Solução desenvolvida para o **Desafio Técnico de DevOps da Lacrei Saúde** (processo seletivo voluntário), simulando uma esteira completa de entrega segura, containerização e infraestrutura em nuvem.

![Python](https://img.shields.io/badge/Python-3.13-3776AB?style=for-the-badge&logo=python&logoColor=white)
![Django](https://img.shields.io/badge/Django-5-092E20?style=for-the-badge&logo=django&logoColor=white)
![Parrot OS](https://img.shields.io/badge/Parrot%20OS-WSL-55DDFF?style=for-the-badge&logo=linux&logoColor=black)
![Docker](https://img.shields.io/badge/Docker-2496ED?style=for-the-badge&logo=docker&logoColor=white)
![Terraform](https://img.shields.io/badge/Terraform-7B42BC?style=for-the-badge&logo=terraform&logoColor=white)
![AWS](https://img.shields.io/badge/AWS-232F3E?style=for-the-badge&logo=amazonwebservices&logoColor=white)
![GitHub Actions](https://img.shields.io/badge/GitHub%20Actions-2088FF?style=for-the-badge&logo=githubactions&logoColor=white)
![Ruff](https://img.shields.io/badge/Ruff-D7FF64?style=for-the-badge&logo=ruff&logoColor=black)
![Pytest](https://img.shields.io/badge/Pytest-0A9EDC?style=for-the-badge&logo=pytest&logoColor=white)

---

## 1. Resumo do Projeto e Arquitetura

Este repositório entrega uma API em **Django 5** (Python 3.13) com o endpoint `/health/` para verificação de saúde do serviço, pensada para ambientes que lidam com dados sensíveis na área da saúde (**LGPD**). Todo o fluxo foi desenhado para garantir segurança desde o código até a infraestrutura na nuvem, com entrega automatizada e monitoramento contínuo.

```mermaid
flowchart LR
    A[Código no GitHub] --> B[GitHub Actions]
    B --> C[Terraform AWS]
    C --> D[Load Balancer HTTPS/TLS]
    D --> E[EC2 + Docker sem root]
    E --> F[AWS Secrets Manager]
    E --> G[CloudWatch Logs]
    G --> H[Alertas SNS / Slack]
```

---

## 2. Estrutura das Pastas

```text
lacrei-saude-devops-challenge/
├── .github/workflows/
│   └── ci-secops.yml      # Esteira de CI/CD e segurança
├── app/
│   ├── api/               # Endpoint /health/ e testes automatizados
│   ├── core/              # Configurações Django, CORS, headers e logs
│   └── manage.py
├── infra/
│   ├── main.tf            # EC2, SG, IAM, Secrets Manager, CloudWatch e SNS
│   ├── outputs.tf         # Saídas da infraestrutura
│   ├── providers.tf       # Provider AWS
│   └── variables.tf       # Variáveis configuráveis
├── .dockerignore
├── .env.example           # Modelo de variáveis sem segredos
├── .gitignore
├── Dockerfile
├── pyproject.toml         # Regras do Ruff e Pytest
└── requirements.txt
```

---

## 3. Evidências da Execução

### 1. Container Docker em execução e Healthcheck (`200 OK`)
![Docker Run e Healthcheck](docs/01-docker-run-healthcheck.png)
*Legenda: Execução do container `lacrei-saude-api:local` no Parrot OS (WSL), com `curl -i http://localhost:8000/health/` retornando `HTTP/1.1 200 OK`, payload `{"status": "ok", "service": "lacrei-saude-api"}` e headers de segurança (`X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`, `Referrer-Policy: strict-origin-when-cross-origin`).*

### 2. Terraform Plan — Alarmes no CloudWatch
![Terraform CloudWatch Alarms](docs/02-terraform-cloudwatch-alarms.jpg)
*Legenda: Plano do Terraform detalhando a criação dos alarmes `api_error_alarm` (dispara com 3 ou mais erros `ERROR/500` em 5 minutos) e `ec2_cpu_alarm` (CPU acima de 80% por 5 minutos).*

### 3. Terraform Plan — Tópico SNS de Alertas
![Terraform SNS Topic](docs/03-terraform-sns-topic.png)
*Legenda: Plano do Terraform mostrando a criação do tópico `aws_sns_topic.alerts` (`lacrei-saude-alerts`) e da inscrição por e-mail (`aws_sns_topic_subscription.email_alerts`).*

### 4. Terraform Plan — Resumo dos Recursos e Outputs
![Terraform Plan Outputs](docs/04-terraform-plan-outputs.png)
*Legenda: Resumo final do `terraform plan` (`12 to add, 0 to change, 0 to destroy`) e os outputs configurados (`cloudwatch_log_group_name`, `security_group_id` e `sns_alerts_topic_arn`).*

### 5. Status do Container (`docker ps`) e Headers de Segurança
![Docker PS e Headers](docs/05-docker-ps-security-headers.png)
*Legenda: Confirmação do container `lacrei-api` ativo na porta `8000` servindo a aplicação via `gunicorn`.*

---

## 4. Segurança, Monitoramento e Plano de Rollback

- **Proteção de segredos:** Arquivos `.env`, `.tfstate` e `.tfplan` são bloqueados pelo `.gitignore`. O repositório traz apenas `.env.example` com valores fictícios. Na esteira, o **Gitleaks** verifica se nenhuma chave vazou no histórico do Git. Na AWS, a `DJANGO_SECRET_KEY` fica no **AWS Secrets Manager** e a EC2 usa uma **IAM Role** com permissão mínima para ler apenas esse segredo.
- **Container protegido:** O `Dockerfile` usa a imagem `python:3.13-slim` (menor superfície de ataque) e cria o usuário `appuser` sem privilégios de administrador (`root`) para rodar o `gunicorn`.
- **HTTPS/TLS, Logs e Alertas:** Em produção, o tráfego chega via **HTTPS/TLS** em um Load Balancer na porta `443` e é encaminhado para a porta `8000` da EC2 (sem porta SSH `22` aberta no Security Group). Os logs da aplicação vão direto para `stdout`/`stderr` e são enviados ao **CloudWatch Logs** (`/lacrei-saude/api-django`). Se ocorrerem 3 ou mais erros `500`/`ERROR` em 5 minutos, ou se a CPU passar de 80%, alarmes disparam notificações no **AWS SNS** (e-mail/Slack).
- **Plano de Rollback:**
  - **Imagem Docker:** Cada build gera uma tag com o hash do commit (`lacrei-saude-api:<sha>`). Se uma versão apresentar falha, basta subir novamente a tag anterior estável.
  - **Blue/Green:** Antes de virar o tráfego do Load Balancer para a nova instância, o endpoint `/health/` precisa responder `200 OK`. Se falhar, o tráfego permanece no ambiente antigo.
  - **Infraestrutura:** Alterações no Terraform são revertidas com `git revert` seguido de `terraform apply`.

---

## 5. Nosso Processo Real, Ajustes Feitos e Uso de IA

Todo o projeto foi construído e validado na prática em ambiente **Parrot OS (WSL)**:

- **Configuração inicial:** Criação da API Django 5 com o endpoint `/health/`, headers de segurança e configuração do Git via chave SSH.
- **Validação local:** Testes completos no terminal com `ruff check .`, `pytest` e execução do container Docker sem usuário `root`.
- **Ajuste no GitHub Actions:** Durante os testes da esteira `.github/workflows/ci-secops.yml`, foi corrigido um erro de indentação YAML nos passos do workflow. Além disso, os runners remotos do GitHub Actions ficaram bloqueados por uma restrição de faturamento/cota da conta gratuita (`account is locked due to a billing issue`), motivo pelo qual todas as etapas foram validadas localmente.
- **Simulação offline do Terraform:** O `terraform plan` foi validado localmente (com flags de simulação offline no `providers.tf`) para conferir a criação dos 12 recursos, incluindo alarmes do CloudWatch e tópicos SNS, sem expor credenciais nem gerar custos na AWS.
- **Uso de IA:** Utilizei o Gemini e o Antigravity como apoio para estruturar a base inicial do projeto (Django, Dockerfile, Terraform e GitHub Actions) e organizar a documentação. Todo o código gerado foi revisado e testado manualmente no meu ambiente Linux (Parrot OS), onde corrigi erros de indentação no YAML da esteira, validei a execução do container sem privilégios de root e simulei o plano do Terraform offline — garantindo que nenhuma chave ou dado sensível fosse exposto durante o processo.
